// Cloudflare Worker entry point: HTTP endpoints + routing to the
// SignalingRoom Durable Object (single global room) which owns all
// WebSocket connections via the hibernation API.
//
// Endpoints:
//   GET /health  -> {ok, service, online, time}
//   GET /ice     -> {iceServers, turnConfigured}
//                   STUN always; TURN (Cloudflare Realtime) only when the
//                   TURN_KEY_ID and TURN_KEY_API_TOKEN secrets are set.
//   GET /ws      -> WebSocket upgrade, JSON protocol (see match.mjs)
//
// Deploy: see README.md. Secrets: `wrangler secret put TURN_KEY_ID` etc.

import {
  LIMITS,
  addClient,
  buildIceResponse,
  createState,
  fetchTurnIceServer,
  handleMessage,
  onlineCount,
  removeClient,
} from './match.mjs';

const CORS_HEADERS = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Methods': 'GET, OPTIONS',
  'Access-Control-Allow-Headers': 'Content-Type',
};

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json', ...CORS_HEADERS },
  });
}

async function handleIce(env) {
  let turnIceServer = null;
  if (env.TURN_KEY_ID && env.TURN_KEY_API_TOKEN) {
    try {
      turnIceServer = await fetchTurnIceServer({
        keyId: env.TURN_KEY_ID,
        apiToken: env.TURN_KEY_API_TOKEN,
      });
    } catch (err) {
      // Degrade to STUN-only instead of failing the request; the client
      // still works on networks that do not need TURN.
      console.error('TURN credential fetch failed:', err?.message ?? err);
      turnIceServer = null;
    }
  }
  return json(buildIceResponse(turnIceServer));
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    if (url.pathname === '/ice') {
      if (request.method !== 'GET')
        return json({ error: 'method not allowed' }, 405);
      return handleIce(env);
    }

    if (url.pathname === '/health' || url.pathname === '/ws') {
      // One global room. Shard by region/country later if a single
      // Durable Object becomes the bottleneck.
      const id = env.SIGNALING.idFromName('global');
      return env.SIGNALING.get(id).fetch(request);
    }

    return json({ error: 'not found' }, 404);
  },
};

// ---------------------------------------------------------------------------
// Durable Object
// ---------------------------------------------------------------------------
// Hibernation: sockets are accepted with state.acceptWebSocket() and all
// per-client state lives in each socket's serialized attachment, so the
// object can hibernate between messages without dropping connections.
// On every event the shared state (match.mjs) is rebuilt from attachments,
// mutated by the pure state machine, then written back.

export class SignalingRoom {
  constructor(state, env) {
    this.state = state;
    this.env = env;
    // Answer the exact keepalive frame without waking the object.
    // Clients sending any other ping shape are handled in webSocketMessage.
    try {
      this.state.setWebSocketAutoResponse(
        new WebSocketRequestResponsePair('{"type":"ping"}', '{"type":"pong"}'),
      );
    } catch {
      // Older runtimes without auto-response: manual pong still works.
    }
  }

  async fetch(request) {
    const url = new URL(request.url);

    if (url.pathname === '/health') {
      if (request.method !== 'GET')
        return json({ error: 'method not allowed' }, 405);
      const { state } = this.loadState();
      return json({
        ok: true,
        service: 'ometv-signaling',
        online: onlineCount(state),
        time: new Date().toISOString(),
      });
    }

    if (url.pathname === '/ws') {
      if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
        return json({ error: 'expected WebSocket upgrade' }, 426);
      }
      const pair = new WebSocketPair();
      const [client, server] = Object.values(pair);
      this.state.acceptWebSocket(server);
      const state = createState();
      const entry = addClient(state, crypto.randomUUID());
      server.serializeAttachment(entry);
      return new Response(null, { status: 101, webSocket: client });
    }

    return json({ error: 'not found' }, 404);
  }

  /** Rebuild shared state + id->socket map from socket attachments. */
  loadState() {
    const state = createState();
    const sockets = new Map();
    for (const ws of this.state.getWebSockets()) {
      let attachment = null;
      try {
        attachment = ws.deserializeAttachment();
      } catch {
        attachment = null;
      }
      if (attachment?.closed) continue;
      if (!attachment?.id) {
        attachment = addClient(state, crypto.randomUUID());
        try {
          ws.serializeAttachment(attachment);
        } catch {
          /* ignore */
        }
      } else {
        state.clients[attachment.id] = attachment;
      }
      sockets.set(attachment.id, ws);
    }
    return { state, sockets };
  }

  /** Persist mutated client entries back into socket attachments. */
  saveState(state, sockets) {
    for (const [id, ws] of sockets) {
      const entry = state.clients[id];
      if (entry) {
        try {
          ws.serializeAttachment(entry);
        } catch {
          // Socket already gone; its close handler will clean up the peer.
        }
      }
    }
  }

  dispatch(effects, sockets) {
    for (const effect of effects) {
      const ws = sockets.get(effect.to);
      if (!ws) continue;
      try {
        ws.send(JSON.stringify(effect.message));
      } catch {
        // Dead socket; webSocketClose will notify its peer.
      }
    }
  }

  sendError(ws, message) {
    try {
      ws.send(JSON.stringify({ type: 'error', message }));
    } catch {
      // ignore
    }
  }

  async webSocketMessage(ws, message) {
    const { state, sockets } = this.loadState();
    const id = ws.deserializeAttachment()?.id;
    if (!id || !state.clients[id]) return;

    if (typeof message !== 'string') {
      this.sendError(ws, 'binary messages are not supported');
      return;
    }
    if (new TextEncoder().encode(message).length > LIMITS.maxMessageBytes) {
      this.sendError(ws, `message exceeds ${LIMITS.maxMessageBytes} bytes`);
      const effects = removeClient(state, id);
      // Leave an idle attachment behind so webSocketClose does not
      // notify the peer a second time.
      state.clients[id] = { ...addClient(createState(), id), closed: true };
      this.saveState(state, sockets);
      this.dispatch(effects, sockets);
      try {
        ws.close(1009, 'message too big');
      } catch {
        // ignore
      }
      return;
    }

    let msg;
    try {
      msg = JSON.parse(message);
    } catch {
      this.sendError(ws, 'invalid JSON');
      return;
    }

    if (msg?.type === 'report') {
      // Reports are not persisted yet; surface them in `wrangler tail`.
      console.log(
        JSON.stringify({
          event: 'report',
          reporter: id,
          sessionId: state.clients[id].sessionId,
          peerId: state.clients[id].peerId,
          reason:
            typeof msg.reason === 'string' ? msg.reason.slice(0, 500) : null,
          at: new Date().toISOString(),
        }),
      );
    }

    const effects = handleMessage(state, id, msg);
    this.saveState(state, sockets);
    this.dispatch(effects, sockets);
  }

  async webSocketClose(ws) {
    this.handleDisconnect(ws);
  }

  async webSocketError(ws) {
    this.handleDisconnect(ws);
  }

  handleDisconnect(ws) {
    const { state, sockets } = this.loadState();
    const id = ws.deserializeAttachment()?.id;
    if (!id || !state.clients[id]) return;
    const effects = removeClient(state, id);
    // Idle stub: guards against double peer-left if both close and
    // error handlers fire for the same socket.
    state.clients[id] = { ...addClient(createState(), id), closed: true };
    this.saveState(state, sockets);
    this.dispatch(effects, sockets);
  }
}
