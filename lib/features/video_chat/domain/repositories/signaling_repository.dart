import '../entities/session.dart';

/// Kontrak signaling/matchmaking (domain). Implementasi di data layer.
abstract interface class SignalingRepository {
  bool get isConnected;

  void connect({
    required void Function(Map<String, dynamic> message) onMessage,
    required void Function() onClosed,
  });

  void join(Filters filters);
  void next();
  void stop();
  void sendChat(String text);
  void report(String reason);
  void sendSignal(Map<String, dynamic> data);
  void disconnect();

  /// ICE servers STUN/TURN Cloudflare dari Worker `/ice`.
  Future<List<Map<String, dynamic>>> fetchIceServers();
}
