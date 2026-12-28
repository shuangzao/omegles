import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../data/signaling_client.dart';
import '../domain/session.dart';

/// Orkestrasi sesi: kamera/mic, WebRTC peer connection, signaling,
/// matchmaking, chat, report. UI hanya membaca state ini.
class VideoChatController extends ChangeNotifier {
  VideoChatController({SignalingClient? signaling})
      : _signaling = signaling ?? SignalingClient();

  final SignalingClient _signaling;

  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();

  SessionStatus status = SessionStatus.idle;
  Filters filters = const Filters();
  Peer? peer;
  int? online;
  String? errorMessage;
  String? notice;
  bool micOn = true;
  bool cameraOn = true;
  bool chatOpen = false;
  int unreadChat = 0;
  final List<ChatMessage> messages = [];

  MediaStream? _localStream;
  RTCPeerConnection? _peerConnection;
  bool _wantSession = false;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingCandidates = [];
  DateTime _lastNextAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  bool get hasLocalPreview => _localStream != null;
  bool get isBusy =>
      status == SessionStatus.searching || status == SessionStatus.connected;

  Future<void> init() async {
    await localRenderer.initialize();
    await remoteRenderer.initialize();
  }

  // ------------------------------------------------------------- lifecycle

  Future<void> start() async {
    errorMessage = null;
    final granted = await _requestPermissions();
    if (!granted) {
      _setError('Izin kamera dan mikrofon dibutuhkan untuk video chat.');
      return;
    }
    try {
      await _ensureLocalStream();
    } catch (_) {
      _setError('Kamera tidak bisa dibuka. Periksa izin lalu coba lagi.');
      return;
    }
    _wantSession = true;
    status = SessionStatus.searching;
    messages.clear();
    unreadChat = 0;
    notifyListeners();
    _connectAndJoin();
  }

  Future<void> next() async {
    if (!isBusy) return;
    final now = DateTime.now();
    if (now.difference(_lastNextAt) < const Duration(milliseconds: 700)) {
      return; // Anti dobel-skip (swipe + tap bersamaan).
    }
    _lastNextAt = now;
    await _closePeerConnection();
    messages.clear();
    unreadChat = 0;
    peer = null;
    status = SessionStatus.searching;
    notifyListeners();
    if (_signaling.isConnected) {
      _signaling.send({'type': 'next'});
    } else {
      _connectAndJoin();
    }
  }

  Future<void> stop() async {
    _wantSession = false;
    if (_signaling.isConnected) {
      _signaling.send({'type': 'stop'});
    }
    await _closePeerConnection();
    peer = null;
    status = SessionStatus.idle;
    messages.clear();
    unreadChat = 0;
    notifyListeners();
  }

  Future<void> applyFilters(Filters nextFilters) async {
    filters = nextFilters;
    notifyListeners();
    if (!isBusy) return;
    // Profil di server hanya bisa diganti lewat stop + join ulang.
    await _closePeerConnection();
    peer = null;
    messages.clear();
    status = SessionStatus.searching;
    notifyListeners();
    if (_signaling.isConnected) {
      _signaling.send({'type': 'stop'});
      _signaling.send(filters.toJoinMessage());
    } else {
      _connectAndJoin();
    }
  }

  void report(String reason) {
    if (_signaling.isConnected) {
      _signaling.send({'type': 'report', 'reason': reason});
    }
    notice = 'Laporan terkirim. Mencari partner berikutnya.';
    notifyListeners();
    unawaited(next());
  }

  // ----------------------------------------------------------------- media

  Future<bool> _requestPermissions() async {
    final statuses = await [Permission.camera, Permission.microphone].request();
    return statuses.values.every((s) => s.isGranted || s.isLimited);
  }

  Future<void> _ensureLocalStream() async {
    if (_localStream != null) return;
    final stream = await navigator.mediaDevices.getUserMedia({
      'audio': true,
      'video': {
        'facingMode': 'user',
        'width': {'ideal': 640},
        'height': {'ideal': 480},
      },
    });
    _localStream = stream;
    localRenderer.srcObject = stream;
    notifyListeners();
  }

  void toggleMic() {
    micOn = !micOn;
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = micOn;
    }
    notifyListeners();
  }

  void toggleCamera() {
    cameraOn = !cameraOn;
    for (final track in _localStream?.getVideoTracks() ?? []) {
      track.enabled = cameraOn;
    }
    notifyListeners();
  }

  Future<void> flipCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (_) {
      notice = 'Kamera tidak bisa dibalik di perangkat ini.';
      notifyListeners();
    }
  }

  // ------------------------------------------------------------------ chat

  void setChatOpen(bool open) {
    chatOpen = open;
    if (open) unreadChat = 0;
    notifyListeners();
  }

  void sendChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || status != SessionStatus.connected) return;
    _signaling.send({'type': 'chat', 'text': trimmed});
    messages.add(ChatMessage(text: trimmed, fromMe: true, at: DateTime.now()));
    notifyListeners();
  }

  // ------------------------------------------------------------- signaling

  void _connectAndJoin() {
    _signaling.connect(
      onMessage: _onSignalingMessage,
      onClosed: _onSignalingClosed,
    );
    _signaling.send(filters.toJoinMessage());
  }

  void _onSignalingClosed() {
    if (_disposed || !_wantSession) return;
    unawaited(_closePeerConnection());
    peer = null;
    _setError('Koneksi ke server terputus. Tekan Start untuk coba lagi.');
  }

  void _onSignalingMessage(Map<String, dynamic> message) {
    switch (message['type']) {
      case 'waiting':
        online = (message['online'] as num?)?.toInt();
        if (_wantSession) status = SessionStatus.searching;
        notifyListeners();
      case 'matched':
        unawaited(_onMatched(message));
      case 'signal':
        final data = message['data'];
        if (data is Map<String, dynamic>) {
          unawaited(_onSignal(data));
        }
      case 'chat':
        final text = message['text'];
        if (text is String && text.isNotEmpty) {
          messages.add(
            ChatMessage(text: text, fromMe: false, at: DateTime.now()),
          );
          if (!chatOpen) unreadChat += 1;
          notifyListeners();
        }
      case 'peer-left':
        unawaited(_onPeerLeft());
      case 'reported':
        break; // Sudah ditangani di report().
      case 'error':
        final text = message['message'];
        if (text is String && text.isNotEmpty) {
          notice = text;
          notifyListeners();
        }
      case 'pong':
        break;
    }
  }

  Future<void> _onMatched(Map<String, dynamic> message) async {
    final peerInfo = message['peer'] as Map<String, dynamic>?;
    SelfGender? peerGender;
    for (final gender in SelfGender.values) {
      if (gender.name == peerInfo?['gender']) peerGender = gender;
    }
    peer = Peer(
      countryCode: (peerInfo?['country'] as String?) ?? '',
      gender: peerGender,
    );
    status = SessionStatus.connected;
    messages.clear();
    unreadChat = 0;
    notifyListeners();

    final iceServers = await SignalingClient.fetchIceServers();
    final pc = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _peerConnection = pc;
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();

    pc.onIceCandidate = (candidate) {
      _signaling.send({
        'type': 'signal',
        'data': {
          'kind': 'ice',
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      });
    };
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
        notifyListeners();
      }
    };

    final local = _localStream;
    if (local != null) {
      for (final track in local.getTracks()) {
        await pc.addTrack(track, local);
      }
    }

    if (message['initiator'] == true) {
      final offer = await pc.createOffer();
      await pc.setLocalDescription(offer);
      _signaling.send({
        'type': 'signal',
        'data': {'kind': 'sdp', 'type': offer.type, 'sdp': offer.sdp},
      });
    }
  }

  Future<void> _onSignal(Map<String, dynamic> data) async {
    final pc = _peerConnection;
    if (pc == null) return;
    switch (data['kind']) {
      case 'sdp':
        final type = data['type'] as String?;
        final sdp = data['sdp'] as String?;
        if (type == null || sdp == null) return;
        await pc.setRemoteDescription(RTCSessionDescription(sdp, type));
        _remoteDescriptionSet = true;
        for (final candidate in _pendingCandidates) {
          await pc.addCandidate(candidate);
        }
        _pendingCandidates.clear();
        if (type == 'offer') {
          final answer = await pc.createAnswer();
          await pc.setLocalDescription(answer);
          _signaling.send({
            'type': 'signal',
            'data': {'kind': 'sdp', 'type': answer.type, 'sdp': answer.sdp},
          });
        }
      case 'ice':
        final candidate = RTCIceCandidate(
          data['candidate'] as String?,
          data['sdpMid'] as String?,
          (data['sdpMLineIndex'] as num?)?.toInt(),
        );
        if (_remoteDescriptionSet) {
          await pc.addCandidate(candidate);
        } else {
          _pendingCandidates.add(candidate);
        }
    }
  }

  Future<void> _onPeerLeft() async {
    await _closePeerConnection();
    peer = null;
    messages.clear();
    unreadChat = 0;
    if (_wantSession) {
      // Partner pergi = otomatis cari partner berikutnya.
      status = SessionStatus.searching;
      notice = 'Partner pergi. Mencari partner berikutnya.';
      notifyListeners();
      _signaling.send(filters.toJoinMessage());
    } else {
      status = SessionStatus.idle;
      notifyListeners();
    }
  }

  Future<void> _closePeerConnection() async {
    remoteRenderer.srcObject = null;
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();
    final pc = _peerConnection;
    _peerConnection = null;
    await pc?.close();
  }

  void _setError(String message) {
    status = SessionStatus.error;
    errorMessage = message;
    _wantSession = false;
    notifyListeners();
  }

  void clearNotice() {
    notice = null;
  }

  @override
  void dispose() {
    _disposed = true;
    _wantSession = false;
    _signaling.disconnect();
    unawaited(_closePeerConnection());
    for (final track in _localStream?.getTracks() ?? []) {
      unawaited(track.stop());
    }
    unawaited(() async {
      await _localStream?.dispose();
    }());
    unawaited(localRenderer.dispose());
    unawaited(remoteRenderer.dispose());
    super.dispose();
  }
}
