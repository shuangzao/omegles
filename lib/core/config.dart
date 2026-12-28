/// Endpoint signaling/matchmaking — full Cloudflare, tanpa VPS.
///
/// Worker `omegles-signaling` (folder `signaling/`) di akun Cloudflare
/// Dadan: WebSocket signaling + Durable Object matchmaking, dan `/ice`
/// untuk STUN/TURN Cloudflare Realtime.
abstract final class AppConfig {
  static const signalingUrl =
      'wss://omegles-signaling.dadanhidayt0.workers.dev/ws';
  static const iceUrl =
      'https://omegles-signaling.dadanhidayt0.workers.dev/ice';
  static const fallbackStun = 'stun:stun.cloudflare.com:3478';
}
