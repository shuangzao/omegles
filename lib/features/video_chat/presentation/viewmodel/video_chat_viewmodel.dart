import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../data/repositories/signaling_repository_impl.dart';
import '../../domain/repositories/signaling_repository.dart';
import '../../domain/usecases/session_usecases.dart';
import '../../domain/entities/session.dart';

final signalingRepositoryProvider = Provider<SignalingRepository>(
  (_) => SignalingRepositoryImpl(),
);

final videoChatProvider =
    NotifierProvider<VideoChatViewModel, VideoChatState>(
  VideoChatViewModel.new,
);

/// Orkestrasi sesi: kamera/mic, WebRTC peer connection, signaling,
/// matchmaking, chat, report. State immutable (Freezed) via Riverpod.
class VideoChatViewModel extends Notifier<VideoChatState> {
  late final SignalingRepository _signaling;
  late final JoinSession _joinSession;
  late final NextPartner _nextPartner;
  late final StopSession _stopSession;
  late final SendChatMessage _sendChatMessage;
  late final ReportPartner _reportPartner;
  late final GetIceServers _getIceServers;

  final localRenderer = RTCVideoRenderer();
  final remoteRenderer = RTCVideoRenderer();

  MediaStream? _localStream;
  RTCPeerConnection? _peerConnection;
  bool _wantSession = false;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingCandidates = [];
  DateTime _lastNextAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  VideoChatState build() {
    _signaling = ref.read(signalingRepositoryProvider);
    _joinSession = JoinSession(_signaling);
    _nextPartner = NextPartner(_signaling);
    _stopSession = StopSession(_signaling);
    _sendChatMessage = SendChatMessage(_signaling);
    _reportPartner = ReportPartner(_signaling);
    _getIceServers = GetIceServers(_signaling);
    unawaited(localRenderer.initialize());
    unawaited(remoteRenderer.initialize());
    ref.onDispose(_dispose);
    return const VideoChatState();
  }

  void _dispose() {
    _wantSession = false;
    _signaling.disconnect();
    unawaited(() async {
      await _closePeerConnection();
      for (final track in _localStream?.getTracks() ?? []) {
        await track.stop();
      }
      await _localStream?.dispose();
      await localRenderer.dispose();
      await remoteRenderer.dispose();
    }());
  }

  // ------------------------------------------------------------- lifecycle

  Future<void> start() async {
    state = state.copyWith(errorMessage: null);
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
    state = state.copyWith(
      status: SessionStatus.searching,
      messages: const [],
      unreadChat: 0,
    );
    _connectAndJoin();
  }

  Future<void> next() async {
    if (!state.isBusy) return;
    final now = DateTime.now();
    if (now.difference(_lastNextAt) < const Duration(milliseconds: 700)) {
      return; // Anti dobel-skip (swipe + tap bersamaan).
    }
    _lastNextAt = now;
    await _closePeerConnection();
    state = state.copyWith(
      status: SessionStatus.searching,
      peer: null,
      messages: const [],
      unreadChat: 0,
    );
    if (_signaling.isConnected) {
      _nextPartner();
    } else {
      _connectAndJoin();
    }
  }

  Future<void> stop() async {
    _wantSession = false;
    if (_signaling.isConnected) {
      _stopSession();
    }
    await _closePeerConnection();
    state = state.copyWith(
      status: SessionStatus.idle,
      peer: null,
      messages: const [],
      unreadChat: 0,
    );
  }

  Future<void> applyFilters(Filters nextFilters) async {
    state = state.copyWith(filters: nextFilters);
    if (!state.isBusy) return;
    // Profil di server hanya bisa diganti lewat stop + join ulang.
    await _closePeerConnection();
    state = state.copyWith(
      status: SessionStatus.searching,
      peer: null,
      messages: const [],
    );
    if (_signaling.isConnected) {
      _stopSession();
      _joinSession(state.filters);
    } else {
      _connectAndJoin();
    }
  }

  void report(String reason) {
    if (_signaling.isConnected) {
      _reportPartner(reason);
    }
    state = state.copyWith(
      notice: 'Laporan terkirim. Mencari partner berikutnya.',
    );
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
    state = state.copyWith(hasLocalPreview: true);
  }

  void toggleMic() {
    final micOn = !state.micOn;
    for (final track in _localStream?.getAudioTracks() ?? []) {
      track.enabled = micOn;
    }
    state = state.copyWith(micOn: micOn);
  }

  void toggleCamera() {
    final cameraOn = !state.cameraOn;
    for (final track in _localStream?.getVideoTracks() ?? []) {
      track.enabled = cameraOn;
    }
    state = state.copyWith(cameraOn: cameraOn);
  }

  Future<void> flipCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (_) {
      state = state.copyWith(
        notice: 'Kamera tidak bisa dibalik di perangkat ini.',
      );
    }
  }

  // ------------------------------------------------------------------ chat

  void setChatOpen(bool open) {
    state = state.copyWith(
      chatOpen: open,
      unreadChat: open ? 0 : state.unreadChat,
    );
  }

  void sendChat(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty || state.status != SessionStatus.connected) return;
    _sendChatMessage(trimmed);
    state = state.copyWith(
      messages: [
        ...state.messages,
        ChatMessage(text: trimmed, fromMe: true, at: DateTime.now()),
      ],
    );
  }

  // ------------------------------------------------------------- signaling

  void _connectAndJoin() {
    _signaling.connect(
      onMessage: _onSignalingMessage,
      onClosed: _onSignalingClosed,
    );
    _joinSession(state.filters);
  }

  void _onSignalingClosed() {
    if (!_wantSession) return;
    unawaited(_closePeerConnection());
    _setError('Koneksi ke server terputus. Tekan Start untuk coba lagi.');
  }

  void _onSignalingMessage(Map<String, dynamic> message) {
    switch (message['type']) {
      case 'waiting':
        state = state.copyWith(
          online: (message['online'] as num?)?.toInt(),
          status: _wantSession ? SessionStatus.searching : state.status,
        );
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
          state = state.copyWith(
            messages: [
              ...state.messages,
              ChatMessage(text: text, fromMe: false, at: DateTime.now()),
            ],
            unreadChat: state.chatOpen ? 0 : state.unreadChat + 1,
          );
        }
      case 'peer-left':
        unawaited(_onPeerLeft());
      case 'reported':
        break; // Sudah ditangani di report().
      case 'error':
        final text = message['message'];
        if (text is String && text.isNotEmpty) {
          state = state.copyWith(notice: text);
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
    state = state.copyWith(
      status: SessionStatus.connected,
      peer: Peer(
        countryCode: (peerInfo?['country'] as String?) ?? '',
        gender: peerGender,
      ),
      messages: const [],
      unreadChat: 0,
    );

    final iceServers = await _getIceServers();
    final pc = await createPeerConnection({
      'iceServers': iceServers,
      'sdpSemantics': 'unified-plan',
    });
    _peerConnection = pc;
    _remoteDescriptionSet = false;
    _pendingCandidates.clear();

    pc.onIceCandidate = (candidate) {
      _signaling.sendSignal({
          'kind': 'ice',
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
      });
    };
    pc.onTrack = (event) {
      if (event.streams.isNotEmpty) {
        remoteRenderer.srcObject = event.streams.first;
        // Picu rebuild agar RTCVideoView membaca stream baru.
        state = state.copyWith();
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
      _signaling.sendSignal(
        {'kind': 'sdp', 'type': offer.type, 'sdp': offer.sdp},
      );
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
          _signaling.sendSignal(
            {'kind': 'sdp', 'type': answer.type, 'sdp': answer.sdp},
          );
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
    if (_wantSession) {
      // Partner pergi = otomatis cari partner berikutnya.
      state = state.copyWith(
        status: SessionStatus.searching,
        peer: null,
        messages: const [],
        unreadChat: 0,
        notice: 'Partner pergi. Mencari partner berikutnya.',
      );
      _joinSession(state.filters);
    } else {
      state = state.copyWith(
        status: SessionStatus.idle,
        peer: null,
        messages: const [],
        unreadChat: 0,
      );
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
    _wantSession = false;
    state = state.copyWith(
      status: SessionStatus.error,
      errorMessage: message,
      peer: null,
    );
  }

  void clearNotice() {
    state = state.copyWith(notice: null);
  }
}
