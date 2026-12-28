// Shared signaling core: pure matchmaking + protocol state machine.
//
// Used by both transports so the protocol is identical everywhere:
//   - worker.js  (Cloudflare Worker + Durable Object, WebSocket hibernation)
//   - server.mjs (Node.js stdlib fallback for a VPS)
//
// This module has no transport or platform dependencies. State is a plain
// JSON-serializable object, which is what lets the Durable Object rebuild it
// from WebSocket attachments after hibernation.
//
// Protocol (JSON text frames):
//   client -> server
//     {type:'join', country:'ID', gender:'male|female|couple',
//      wantCountry:'ID|any', wantGender:'male|female|couple|any'}
//     {type:'signal', data:any}        WebRTC offer/answer/ICE, relayed as-is
//     {type:'chat', text:string}       max 500 chars
//     {type:'next'}                    leave peer, re-enter the queue
//     {type:'stop'}                    leave peer and the queue (idle)
//     {type:'report', reason?:string}
//     {type:'ping'}
//   server -> client
//     {type:'waiting', online:number}
//     {type:'matched', sessionId, initiator:boolean, peer:{country, gender}}
//     {type:'signal', data:any}
//     {type:'chat', text, at:number}   at = epoch milliseconds
//     {type:'peer-left'}               peer left; you are idle, send join again
//     {type:'reported'}
//     {type:'pong'}
//     {type:'error', message:string}

export const LIMITS = Object.freeze({
  maxMessageBytes: 64 * 1024,
  maxChatChars: 500,
  maxReportReasonChars: 500,
  // Simple fixed-window rate limits, per connection.
  rateLimit: 120, // any messages per window (ICE candidates burst)
  rateWindowMs: 10_000,
  chatRateLimit: 20, // chat messages per window
  chatRateWindowMs: 10_000,
});

export const GENDERS = Object.freeze(['male', 'female', 'couple']);

const COUNTRY_RE = /^[A-Z]{2}$/;

// ---------------------------------------------------------------------------
// Validation / matching (pure)
// ---------------------------------------------------------------------------

/**
 * Validate and normalize a join message.
 * @returns {{ok:true, profile:{country,gender,wantCountry,wantGender}}
 *          | {ok:false, message:string}}
 */
export function validateJoin(msg) {
  const country =
    typeof msg?.country === 'string' ? msg.country.trim().toUpperCase() : '';
  if (!COUNTRY_RE.test(country)) {
    return { ok: false, message: 'country must be a 2-letter code, e.g. "ID"' };
  }
  const gender = msg?.gender;
  if (!GENDERS.includes(gender)) {
    return {
      ok: false,
      message: `gender must be one of: ${GENDERS.join(', ')}`,
    };
  }
  let wantCountry =
    typeof msg?.wantCountry === 'string' ? msg.wantCountry.trim() : 'any';
  if (wantCountry.toLowerCase() === 'any') {
    wantCountry = 'any';
  } else {
    wantCountry = wantCountry.toUpperCase();
    if (!COUNTRY_RE.test(wantCountry)) {
      return {
        ok: false,
        message: 'wantCountry must be a 2-letter code or "any"',
      };
    }
  }
  const wantGender = msg?.wantGender ?? 'any';
  if (wantGender !== 'any' && !GENDERS.includes(wantGender)) {
    return {
      ok: false,
      message: `wantGender must be one of: ${GENDERS.join(', ')}, any`,
    };
  }
  return { ok: true, profile: { country, gender, wantCountry, wantGender } };
}

/** True when profiles a and b each accept the other's country and gender. */
export function accepts(a, b) {
  return (
    (a.wantCountry === 'any' || a.wantCountry === b.country) &&
    (a.wantGender === 'any' || a.wantGender === b.gender) &&
    (b.wantCountry === 'any' || b.wantCountry === a.country) &&
    (b.wantGender === 'any' || b.wantGender === a.gender)
  );
}

/**
 * Pick a match for `candidate` from `waiting` (FIFO order).
 * Entries are {id, profile, lastPeerId}. A compatible entry that is not the
 * candidate's previous peer (in either direction) is preferred; the previous
 * peer is only re-matched when there is no other compatible choice.
 * @returns the chosen waiting entry, or null.
 */
export function findMatch(waiting, candidate) {
  let fallback = null;
  for (const entry of waiting) {
    if (entry.id === candidate.id || !entry.profile) continue;
    if (!accepts(candidate.profile, entry.profile)) continue;
    const isLastPeer =
      entry.id === candidate.lastPeerId || entry.lastPeerId === candidate.id;
    if (!isLastPeer) return entry;
    if (!fallback) fallback = entry;
  }
  return fallback;
}

// ---------------------------------------------------------------------------
// Session state machine
// ---------------------------------------------------------------------------
// state = { clients: { [id]: client } }
// client = { id, profile|null, peerId|null, sessionId|null, lastPeerId|null,
//            rateStart, rateCount, rateErrorSent,
//            chatRateStart, chatRateCount }
// A client is "waiting" when profile is set and peerId is null, "matched"
// when peerId is set, and "idle" when profile is null.
//
// handleMessage/removeClient mutate state and return effects:
//   [{ to: clientId, message: {...} }, ...]
// The transport is responsible for delivering effects to real sockets.

export function createState() {
  return { clients: {} };
}

export function addClient(state, id) {
  if (!state.clients[id]) {
    state.clients[id] = {
      id,
      profile: null,
      peerId: null,
      sessionId: null,
      lastPeerId: null,
      rateStart: 0,
      rateCount: 0,
      rateErrorSent: false,
      chatRateStart: 0,
      chatRateCount: 0,
    };
  }
  return state.clients[id];
}

/** Number of joined clients (waiting + matched). */
export function onlineCount(state) {
  let n = 0;
  for (const client of Object.values(state.clients)) {
    if (client.profile) n += 1;
  }
  return n;
}

function errorEffect(to, message) {
  return { to, message: { type: 'error', message } };
}

function waitingEffects(state) {
  const online = onlineCount(state);
  const effects = [];
  for (const client of Object.values(state.clients)) {
    if (client.profile && !client.peerId) {
      effects.push({ to: client.id, message: { type: 'waiting', online } });
    }
  }
  return effects;
}

/**
 * Detach `client` from its peer (if any). The peer is notified with
 * peer-left and becomes idle (it must send join again to re-enter).
 * The client's own profile is left untouched; callers decide its next state.
 */
function detachPeer(state, client, effects) {
  const peer = client.peerId ? state.clients[client.peerId] : null;
  client.peerId = null;
  client.sessionId = null;
  if (peer) {
    peer.peerId = null;
    peer.sessionId = null;
    peer.profile = null;
    effects.push({ to: peer.id, message: { type: 'peer-left' } });
  }
}

/** Try to match a waiting client; append matched/waiting effects. */
function tryMatch(state, client, effects, idGen) {
  const waiting = Object.values(state.clients).filter(
    (c) => c.id !== client.id && c.profile && !c.peerId,
  );
  const entry = findMatch(waiting, client);
  if (!entry) {
    effects.push(...waitingEffects(state));
    return;
  }
  const peer = state.clients[entry.id];
  const sessionId = idGen();
  client.peerId = peer.id;
  client.sessionId = sessionId;
  client.lastPeerId = peer.id;
  peer.peerId = client.id;
  peer.sessionId = sessionId;
  peer.lastPeerId = client.id;
  // The client that was already waiting initiates the WebRTC offer.
  effects.push({
    to: peer.id,
    message: {
      type: 'matched',
      sessionId,
      initiator: true,
      peer: { country: client.profile.country, gender: client.profile.gender },
    },
  });
  effects.push({
    to: client.id,
    message: {
      type: 'matched',
      sessionId,
      initiator: false,
      peer: { country: peer.profile.country, gender: peer.profile.gender },
    },
  });
  // Remaining waiting clients get a fresh online count.
  effects.push(...waitingEffects(state));
}

function checkRate(client, now) {
  if (now - client.rateStart >= LIMITS.rateWindowMs) {
    client.rateStart = now;
    client.rateCount = 0;
    client.rateErrorSent = false;
  }
  client.rateCount += 1;
  return client.rateCount <= LIMITS.rateLimit;
}

function checkChatRate(client, now) {
  if (now - client.chatRateStart >= LIMITS.chatRateWindowMs) {
    client.chatRateStart = now;
    client.chatRateCount = 0;
  }
  client.chatRateCount += 1;
  return client.chatRateCount <= LIMITS.chatRateLimit;
}

/**
 * Apply one parsed client message. `msg` may be anything JSON.parse produced;
 * invalid shapes get an error effect. Message-size limiting (64KB) is the
 * transport's job, before parsing.
 */
export function handleMessage(state, id, msg, options = {}) {
  const now = options.now ?? Date.now();
  const idGen = options.idGen ?? (() => globalThis.crypto.randomUUID());
  const client = addClient(state, id);
  const effects = [];

  if (!checkRate(client, now)) {
    if (!client.rateErrorSent) {
      client.rateErrorSent = true;
      effects.push(errorEffect(id, 'rate limited, slow down'));
    }
    return effects;
  }

  if (!msg || typeof msg !== 'object' || typeof msg.type !== 'string') {
    effects.push(errorEffect(id, 'message must be a JSON object with a type'));
    return effects;
  }

  switch (msg.type) {
    case 'ping': {
      effects.push({ to: id, message: { type: 'pong' } });
      break;
    }

    case 'join': {
      if (client.peerId) {
        effects.push(
          errorEffect(id, 'already matched; send next or stop first'),
        );
        break;
      }
      const result = validateJoin(msg);
      if (!result.ok) {
        effects.push(errorEffect(id, result.message));
        break;
      }
      client.profile = result.profile;
      tryMatch(state, client, effects, idGen);
      break;
    }

    case 'signal': {
      if (!('data' in msg)) {
        effects.push(errorEffect(id, 'signal requires a data field'));
        break;
      }
      const peer = client.peerId ? state.clients[client.peerId] : null;
      if (!peer) {
        client.peerId = null;
        client.sessionId = null;
        effects.push(errorEffect(id, 'not matched'));
        break;
      }
      effects.push({
        to: peer.id,
        message: { type: 'signal', data: msg.data },
      });
      break;
    }

    case 'chat': {
      if (typeof msg.text !== 'string' || msg.text.trim().length === 0) {
        effects.push(errorEffect(id, 'chat text must be a non-empty string'));
        break;
      }
      if (msg.text.length > LIMITS.maxChatChars) {
        effects.push(
          errorEffect(
            id,
            `chat text exceeds ${LIMITS.maxChatChars} characters`,
          ),
        );
        break;
      }
      if (!checkChatRate(client, now)) {
        effects.push(errorEffect(id, 'chat rate limited, slow down'));
        break;
      }
      const peer = client.peerId ? state.clients[client.peerId] : null;
      if (!peer) {
        client.peerId = null;
        client.sessionId = null;
        effects.push(errorEffect(id, 'not matched'));
        break;
      }
      effects.push({
        to: peer.id,
        message: { type: 'chat', text: msg.text, at: now },
      });
      break;
    }

    case 'next': {
      if (!client.profile) {
        effects.push(errorEffect(id, 'not joined; send join first'));
        break;
      }
      detachPeer(state, client, effects);
      tryMatch(state, client, effects, idGen);
      break;
    }

    case 'stop': {
      detachPeer(state, client, effects);
      client.profile = null;
      effects.push(...waitingEffects(state));
      break;
    }

    case 'report': {
      if (
        msg.reason !== undefined &&
        (typeof msg.reason !== 'string' ||
          msg.reason.length > LIMITS.maxReportReasonChars)
      ) {
        effects.push(
          errorEffect(
            id,
            `reason must be a string of at most ${LIMITS.maxReportReasonChars} characters`,
          ),
        );
        break;
      }
      // No persistence in this layer; transports may log the report.
      effects.push({ to: id, message: { type: 'reported' } });
      break;
    }

    default: {
      effects.push(errorEffect(id, `unknown message type: ${msg.type}`));
    }
  }

  return effects;
}

/** Remove a disconnected client; notify its peer and refresh waiting counts. */
export function removeClient(state, id) {
  const client = state.clients[id];
  if (!client) return [];
  const effects = [];
  detachPeer(state, client, effects);
  delete state.clients[id];
  effects.push(...waitingEffects(state));
  return effects;
}

// ---------------------------------------------------------------------------
// ICE servers (shared by GET /ice on both transports)
// ---------------------------------------------------------------------------

export const STUN_URL = 'stun:stun.cloudflare.com:3478';
export const TURN_TTL_SECONDS = 3600;

/**
 * Fetch short-lived TURN credentials from Cloudflare Realtime.
 * Returns a single RTCIceServer entry {urls, username, credential},
 * or null when TURN is not configured / the request fails.
 */
export async function fetchTurnIceServer({ keyId, apiToken, fetchImpl } = {}) {
  if (!keyId || !apiToken) return null;
  const doFetch = fetchImpl ?? globalThis.fetch;
  const url =
    `https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(keyId)}` +
    '/credentials/generate-ice-servers';
  const res = await doFetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${apiToken}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify({ ttl: TURN_TTL_SECONDS }),
  });
  if (!res.ok) {
    throw new Error(
      `Cloudflare TURN credential request failed: HTTP ${res.status}`,
    );
  }
  const body = await res.json();
  // Cloudflare returns {iceServers: {urls: [...], username, credential}};
  // tolerate an array shape too.
  const entries = Array.isArray(body?.iceServers)
    ? body.iceServers
    : body?.iceServers
      ? [body.iceServers]
      : [];
  for (const entry of entries) {
    if (!entry || typeof entry !== 'object') continue;
    const urls = (Array.isArray(entry.urls) ? entry.urls : [entry.urls]).filter(
      (u) =>
        typeof u === 'string' &&
        (u.startsWith('turn:') || u.startsWith('turns:')),
    );
    if (urls.length === 0) continue;
    return { urls, username: entry.username, credential: entry.credential };
  }
  return null;
}

/** Shape of the GET /ice response body. */
export function buildIceResponse(turnIceServer) {
  const iceServers = [{ urls: STUN_URL }];
  if (turnIceServer) iceServers.push(turnIceServer);
  return { iceServers, turnConfigured: Boolean(turnIceServer) };
}
