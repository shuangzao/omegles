# Omegles — video chat acak gaya OmeTV (Flutter)

Rewrite dari versi Lynx (ikon blank di HP). Sekarang **Flutter** murni:
UI dirender Flutter, ikon semua **Lucide** (`lucide_icons_flutter`),
tanpa emoji. Package Android: `web.id.tofulabs.omegles`.

## Stack

- **UI/logic**: Flutter + Dart, clean architecture
  (`domain` murni, `data` signaling, `application` controller, `presentation`)
- **WebRTC**: `flutter_webrtc` (kamera/mic asli, offer/answer/ICE)
- **Signaling/matchmaking**: server Node di VPS Dadan
  (`ws://109.123.235.168:30043/omeclone-ws`), protokol identik dengan
  Cloudflare Worker + Durable Object di repo lama `ometv-lynx/signaling/`
- **ICE**: STUN Cloudflare; TURN bila secret dipasang di signaling
- **APK universal**: `armeabi-v7a` (32-bit, Infinix SMART 9) + `arm64-v8a`,
  dibangun GitHub Actions

## Fitur

- Split screen partner atas / kamu bawah, Start–Next–Stop, swipe/tap = Next
- Filter negara + gender (saya/cari) bottom sheet, matchmaking saling-menerima
- Mic, kamera, flip kamera, chat teks + badge unread, report partner
- Partner pergi = otomatis cari partner berikutnya
- Jumlah online, status mencari/terhubung/error jujur

## Perintah

```bash
flutter pub get
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm,android-arm64
```

## Batasan jujur

- Signaling masih HTTP/WS polos di VPS (cleartext diizinkan di manifest).
  Setelah Worker Cloudflare ter-deploy, ganti endpoint di
  `lib/core/config.dart` ke `wss://`/`https://` dan matikan cleartext.
- TURN belum aktif — sebagian NAT ketat bisa gagal tersambung.
- Report baru dicatat log signaling, belum ada moderasi/blokir persisten,
  belum ada login/verifikasi umur. Jangan rilis publik sebelum itu ada.
- iOS belum ada.
