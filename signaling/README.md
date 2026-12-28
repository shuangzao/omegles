# Signaling Omegles — full Cloudflare

Worker + Durable Object (WebSocket hibernation), tanpa VPS.

- `GET /health` — status + jumlah online
- `GET /ice` — ICE servers: STUN Cloudflare selalu; TURN Cloudflare
  Realtime bila secret `TURN_KEY_ID` + `TURN_KEY_API_TOKEN` terpasang
- `GET /ws` — WebSocket signaling/matchmaking (protokol di `match.mjs`)

## Deploy

```bash
cd signaling
npx wrangler deploy
npx wrangler secret put TURN_KEY_ID
npx wrangler secret put TURN_KEY_API_TOKEN
```

TURN key: dashboard Cloudflare → Realtime → TURN → buat key, salin
Key ID + API token-nya ke secret di atas (jangan commit).

Atau lewat GitHub Actions: workflow `Deploy signaling` (manual) butuh
repo secret `CLOUDFLARE_API_TOKEN` (izin Workers Scripts + Durable
Objects) dan `CLOUDFLARE_ACCOUNT_ID`.

App menunjuk `wss://omegles-signaling.dadanhidayt0.workers.dev/ws`
(lihat `lib/core/config.dart`).

## Test

```bash
node --test signaling/test/*.test.mjs
```
