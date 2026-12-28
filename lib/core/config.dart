/// Endpoint signaling/matchmaking.
///
/// Server Node di VPS Dadan (protokol identik dengan Cloudflare Worker +
/// Durable Object di repo lama `ometv-lynx/signaling/`). Setelah Worker
/// ter-deploy ke akun Cloudflare Dadan, ganti ke `wss://.../ws` dan
/// `https://.../ice`, lalu matikan cleartext di AndroidManifest.
abstract final class AppConfig {
  static const signalingUrl = 'ws://109.123.235.168:30043/omeclone-ws';
  static const iceUrl = 'http://109.123.235.168:30043/omeclone-ice';
  static const fallbackStun = 'stun:stun.cloudflare.com:3478';
}
