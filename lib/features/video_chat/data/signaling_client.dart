import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../../../core/config.dart';

/// Klien WebSocket signaling + ambil ICE servers.
/// Semua pesan JSON teks sesuai protokol server (lihat domain/session.dart).
class SignalingClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;

  bool get isConnected => _channel != null;

  void connect({
    required void Function(Map<String, dynamic> message) onMessage,
    required void Function() onClosed,
  }) {
    disconnect();
    final channel = WebSocketChannel.connect(Uri.parse(AppConfig.signalingUrl));
    _channel = channel;
    _subscription = channel.stream.listen(
      (raw) {
        if (raw is! String) return;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map<String, dynamic>) onMessage(decoded);
        } catch (_) {
          // Frame rusak diabaikan, bukan crash.
        }
      },
      onError: (_) => onClosed(),
      onDone: onClosed,
      cancelOnError: true,
    );
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      send({'type': 'ping'});
    });
  }

  void send(Map<String, dynamic> message) {
    _channel?.sink.add(jsonEncode(message));
  }

  void disconnect() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _channel?.sink.close();
    _channel = null;
  }

  /// ICE servers dari server (STUN Cloudflare + TURN bila terkonfigurasi).
  /// Gagal ambil = fallback STUN saja, bukan error fatal.
  static Future<List<Map<String, dynamic>>> fetchIceServers() async {
    try {
      final response = await http
          .get(Uri.parse(AppConfig.iceUrl))
          .timeout(const Duration(seconds: 8));
      if (response.statusCode == 200) {
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        final servers = body['iceServers'];
        if (servers is List && servers.isNotEmpty) {
          return servers
              .whereType<Map<String, dynamic>>()
              .map((s) => Map<String, dynamic>.from(s))
              .toList();
        }
      }
    } catch (_) {
      // Jatuh ke fallback di bawah.
    }
    return [
      {'urls': AppConfig.fallbackStun},
    ];
  }
}
