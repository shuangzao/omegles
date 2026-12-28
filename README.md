# Omegles — video chat acak gaya OmeTV (Flutter)

Rewrite dari versi Lynx (ikon blank di HP). Sekarang **Flutter** murni:
UI dirender Flutter, ikon semua **Lucide** (`lucide_icons_flutter`),
tanpa emoji. Package Android: `web.id.tofulabs.omegles`.

## Stack

- **UI/logic**: Flutter + Dart, **MVVM + Clean Architecture**
  - `presentation/view` + `presentation/viewmodel` (Riverpod Notifier)
  - `domain/entities` (Freezed), `domain/repositories`, `domain/usecases`
  - `data/datasources` (WebSocket + Dio), `data/repositories` (impl)
- **Ekosistem**: Riverpod (state), go_router (routing), Dio (HTTP `/ice`),
  Freezed (model immutable + codegen), flutter_webrtc
- **WebRTC**: `flutter_webrtc` (kamera/mic asli, offer/answer/ICE)
- **Signaling/matchmaking**: full Cloudflare, tanpa VPS — Worker +
  Durable Object di `signaling/`
  (`wss://omegles-signaling.dadanhidayt0.workers.dev/ws`)
- **ICE**: STUN Cloudflare selalu; TURN Cloudflare Realtime bila secret
  `TURN_KEY_ID` + `TURN_KEY_API_TOKEN` dipasang di Worker (lihat
  `signaling/README.md`)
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
dart run build_runner build --delete-conflicting-outputs
flutter analyze
flutter test
flutter build apk --release --target-platform android-arm,android-arm64
```

## Batasan jujur

- Worker signaling harus ter-deploy dulu ke akun Cloudflare Dadan
  (`signaling/README.md`); sebelum itu app belum bisa matchmaking.
- TURN aktif setelah TURN key Cloudflare Realtime dipasang sebagai
  secret Worker; sebelum itu STUN saja, NAT ketat bisa gagal.
- Report baru dicatat log signaling, belum ada moderasi/blokir persisten,
  belum ada login/verifikasi umur. Jangan rilis publik sebelum itu ada.
- iOS belum ada.
