import assert from 'node:assert/strict';
import { test } from 'node:test';

import {
  LIMITS,
  accepts,
  addClient,
  buildIceResponse,
  createState,
  fetchTurnIceServer,
  findMatch,
  handleMessage,
  removeClient,
  validateJoin,
} from '../match.mjs';

const profile = (over = {}) => ({
  country: 'ID',
  gender: 'male',
  wantCountry: 'any',
  wantGender: 'any',
  ...over,
});

function join(state, id, over = {}, options) {
  addClient(state, id);
  return handleMessage(
    state,
    id,
    {
      type: 'join',
      country: 'ID',
      gender: 'male',
      wantCountry: 'any',
      wantGender: 'any',
      ...over,
    },
    options,
  );
}

const to = (effects, id) =>
  effects.filter((e) => e.to === id).map((e) => e.message);
const types = (effects, id) => to(effects, id).map((m) => m.type);

test('validateJoin normalizes and defaults want* to any', () => {
  const ok = validateJoin({ country: ' id ', gender: 'female' });
  assert.equal(ok.ok, true);
  assert.deepEqual(ok.profile, {
    country: 'ID',
    gender: 'female',
    wantCountry: 'any',
    wantGender: 'any',
  });
  assert.equal(
    validateJoin({ country: 'ID', gender: 'couple', wantCountry: 'ANY' }).ok,
    true,
  );
});

test('validateJoin rejects bad country/gender/wants', () => {
  assert.equal(
    validateJoin({ country: 'Indonesia', gender: 'male' }).ok,
    false,
  );
  assert.equal(validateJoin({ country: 'ID', gender: 'other' }).ok, false);
  assert.equal(
    validateJoin({ country: 'ID', gender: 'male', wantCountry: 'X' }).ok,
    false,
  );
  assert.equal(
    validateJoin({ country: 'ID', gender: 'male', wantGender: 'anyone' }).ok,
    false,
  );
  assert.equal(validateJoin(null).ok, false);
});

test('accepts requires mutual country and gender acceptance', () => {
  const a = profile({
    gender: 'male',
    wantCountry: 'ID',
    wantGender: 'female',
  });
  const b = profile({
    gender: 'female',
    wantCountry: 'any',
    wantGender: 'male',
  });
  assert.equal(accepts(a, b), true);
  // b wants a Malaysian partner: no match even though a accepts b.
  assert.equal(accepts(a, { ...b, wantCountry: 'MY' }), false);
  // a wants female only.
  assert.equal(accepts(a, { ...b, gender: 'couple' }), false);
});

test('findMatch is FIFO and skips incompatible entries', () => {
  const candidate = {
    id: 'c',
    profile: profile({ wantGender: 'female' }),
    lastPeerId: null,
  };
  const waiting = [
    { id: 'w1', profile: profile({ gender: 'male' }), lastPeerId: null },
    { id: 'w2', profile: profile({ gender: 'female' }), lastPeerId: null },
    { id: 'w3', profile: profile({ gender: 'female' }), lastPeerId: null },
  ];
  assert.equal(findMatch(waiting, candidate).id, 'w2');
  assert.equal(findMatch(waiting.slice(0, 1), candidate), null);
});

test('findMatch avoids the previous peer when another choice exists', () => {
  const candidate = { id: 'c', profile: profile(), lastPeerId: 'w1' };
  const waiting = [
    { id: 'w1', profile: profile({ gender: 'female' }), lastPeerId: 'c' },
    { id: 'w2', profile: profile({ gender: 'female' }), lastPeerId: null },
  ];
  assert.equal(findMatch(waiting, candidate).id, 'w2');
  // Only the previous peer is available: rematch is allowed.
  assert.equal(findMatch(waiting.slice(0, 1), candidate).id, 'w1');
});

test('two compatible joins match; waiter initiates', () => {
  const state = createState();
  let effects = join(state, 'a', { gender: 'male', wantGender: 'female' });
  assert.deepEqual(types(effects, 'a'), ['waiting']);
  assert.equal(to(effects, 'a')[0].online, 1);

  effects = join(state, 'b', { gender: 'female', wantGender: 'male' });
  const [matchedA] = to(effects, 'a');
  const [matchedB] = to(effects, 'b');
  assert.equal(matchedA.type, 'matched');
  assert.equal(matchedA.initiator, true);
  assert.deepEqual(matchedA.peer, { country: 'ID', gender: 'female' });
  assert.equal(matchedB.initiator, false);
  assert.deepEqual(matchedB.peer, { country: 'ID', gender: 'male' });
  assert.equal(matchedA.sessionId, matchedB.sessionId);
  assert.ok(matchedA.sessionId);
});

test('incompatible joins keep waiting with online count', () => {
  const state = createState();
  join(state, 'a', { wantCountry: 'MY' });
  const effects = join(state, 'b', { country: 'ID' });
  assert.deepEqual(types(effects, 'b'), ['waiting']);
  assert.equal(to(effects, 'b')[0].online, 2);
  assert.equal(state.clients.a.peerId, null);
  assert.equal(state.clients.b.peerId, null);
});

test('signal and chat relay only to the peer', () => {
  const state = createState();
  join(state, 'a');
  join(state, 'b', { gender: 'female' });

  let effects = handleMessage(state, 'a', {
    type: 'signal',
    data: { sdp: 'offer' },
  });
  assert.deepEqual(effects, [
    { to: 'b', message: { type: 'signal', data: { sdp: 'offer' } } },
  ]);

  effects = handleMessage(
    state,
    'b',
    { type: 'chat', text: 'halo' },
    { now: 12345 },
  );
  assert.deepEqual(effects, [
    { to: 'a', message: { type: 'chat', text: 'halo', at: 12345 } },
  ]);
});

test('chat limits: empty and >500 chars rejected, unmatched rejected', () => {
  const state = createState();
  join(state, 'a');
  let effects = handleMessage(state, 'a', { type: 'chat', text: 'hi' });
  assert.equal(to(effects, 'a')[0].type, 'error');

  join(state, 'b', { gender: 'female' });
  effects = handleMessage(state, 'a', { type: 'chat', text: 'x'.repeat(501) });
  assert.match(to(effects, 'a')[0].message, /500/);
  effects = handleMessage(state, 'a', { type: 'chat', text: '   ' });
  assert.equal(to(effects, 'a')[0].type, 'error');
  effects = handleMessage(state, 'a', { type: 'chat', text: 'x'.repeat(500) });
  assert.equal(to(effects, 'b')[0].type, 'chat');
});

test('next: peer gets peer-left and goes idle, sender requeues', () => {
  const state = createState();
  join(state, 'a');
  join(state, 'b', { gender: 'female' });

  const effects = handleMessage(state, 'a', { type: 'next' });
  assert.deepEqual(types(effects, 'b'), ['peer-left']);
  assert.deepEqual(types(effects, 'a'), ['waiting']);
  assert.equal(state.clients.b.profile, null);
  assert.equal(state.clients.a.profile.country, 'ID');
  assert.equal(state.clients.a.lastPeerId, 'b');
});

test('rejoin avoids rematching the same peer when someone else waits', () => {
  const state = createState();
  join(state, 'a', { gender: 'male', wantGender: 'female' });
  join(state, 'b', { gender: 'female', wantGender: 'male' }); // a<->b
  join(state, 'c', { gender: 'female', wantGender: 'male' }); // c waiting

  // b presses next: b requeues (c wants a male, so no b<->c match),
  // a gets peer-left and goes idle.
  handleMessage(state, 'b', { type: 'next' });
  assert.equal(state.clients.b.peerId, null);
  assert.equal(state.clients.a.profile, null);

  // a rejoins: both b (previous peer) and c are waiting; a must get c.
  const effects = join(state, 'a', { gender: 'male', wantGender: 'female' });
  assert.equal(state.clients.a.peerId, 'c');
  assert.equal(to(effects, 'a')[0].type, 'matched');
  assert.equal(state.clients.b.peerId, null);
});

test('stop: peer-left, sender idle, waiting counts refresh', () => {
  const state = createState();
  join(state, 'a');
  join(state, 'b', { gender: 'female' });
  join(state, 'c', { gender: 'female' });

  const effects = handleMessage(state, 'a', { type: 'stop' });
  assert.deepEqual(types(effects, 'b'), ['peer-left']);
  assert.equal(state.clients.a.profile, null);
  assert.equal(state.clients.b.profile, null);
  const waitingC = to(effects, 'c').at(-1);
  assert.deepEqual(waitingC, { type: 'waiting', online: 1 });
});

test('disconnect notifies peer and removes the client', () => {
  const state = createState();
  join(state, 'a');
  join(state, 'b', { gender: 'female' });
  const effects = removeClient(state, 'a');
  assert.deepEqual(types(effects, 'b'), ['peer-left']);
  assert.equal(state.clients.a, undefined);
  assert.equal(state.clients.b.profile, null);
  assert.deepEqual(removeClient(state, 'a'), []);
});

test('ping, report, unknown type, malformed message', () => {
  const state = createState();
  addClient(state, 'a');
  assert.deepEqual(types(handleMessage(state, 'a', { type: 'ping' }), 'a'), [
    'pong',
  ]);
  assert.deepEqual(
    types(handleMessage(state, 'a', { type: 'report', reason: 'spam' }), 'a'),
    ['reported'],
  );
  assert.equal(
    handleMessage(state, 'a', { type: 'nope' })[0].message.type,
    'error',
  );
  assert.equal(handleMessage(state, 'a', 'hello')[0].message.type, 'error');
  assert.equal(handleMessage(state, 'a', null)[0].message.type, 'error');
});

test('join while matched is an error; next before join is an error', () => {
  const state = createState();
  addClient(state, 'x');
  assert.equal(
    handleMessage(state, 'x', { type: 'next' })[0].message.type,
    'error',
  );
  join(state, 'a');
  join(state, 'b', { gender: 'female' });
  const effects = join(state, 'a');
  assert.equal(to(effects, 'a')[0].type, 'error');
  assert.equal(state.clients.a.peerId, 'b');
});

test('rate limit: excess messages dropped with a single error per window', () => {
  const state = createState();
  addClient(state, 'a');
  let errors = 0;
  let pongs = 0;
  for (let i = 0; i < LIMITS.rateLimit + 30; i += 1) {
    const [effect] = handleMessage(
      state,
      'a',
      { type: 'ping' },
      { now: 1_000 },
    );
    if (effect?.message.type === 'error') errors += 1;
    if (effect?.message.type === 'pong') pongs += 1;
  }
  assert.equal(pongs, LIMITS.rateLimit);
  assert.equal(errors, 1);
  // Next window: allowed again.
  const [effect] = handleMessage(
    state,
    'a',
    { type: 'ping' },
    { now: 1_000 + LIMITS.rateWindowMs },
  );
  assert.equal(effect.message.type, 'pong');
});

test('buildIceResponse: STUN only vs STUN+TURN', () => {
  assert.deepEqual(buildIceResponse(null), {
    iceServers: [{ urls: 'stun:stun.cloudflare.com:3478' }],
    turnConfigured: false,
  });
  const withTurn = buildIceResponse({
    urls: ['turn:turn.cloudflare.com:3478?transport=udp'],
    username: 'u',
    credential: 'c',
  });
  assert.equal(withTurn.turnConfigured, true);
  assert.equal(withTurn.iceServers.length, 2);
});

test('fetchTurnIceServer posts ttl 3600 and strips STUN urls', async () => {
  let seen;
  const fetchImpl = async (url, init) => {
    seen = { url, init };
    return {
      ok: true,
      json: async () => ({
        iceServers: {
          urls: [
            'stun:stun.cloudflare.com:3478',
            'turn:turn.cloudflare.com:3478?transport=udp',
            'turns:turn.cloudflare.com:5349?transport=tcp',
          ],
          username: 'user',
          credential: 'secret',
        },
      }),
    };
  };
  const entry = await fetchTurnIceServer({
    keyId: 'key123',
    apiToken: 'tok',
    fetchImpl,
  });
  assert.equal(
    seen.url,
    'https://rtc.live.cloudflare.com/v1/turn/keys/key123/credentials/generate-ice-servers',
  );
  assert.equal(seen.init.headers.Authorization, 'Bearer tok');
  assert.deepEqual(JSON.parse(seen.init.body), { ttl: 3600 });
  assert.deepEqual(entry, {
    urls: [
      'turn:turn.cloudflare.com:3478?transport=udp',
      'turns:turn.cloudflare.com:5349?transport=tcp',
    ],
    username: 'user',
    credential: 'secret',
  });
  // Unconfigured: null without any request.
  assert.equal(await fetchTurnIceServer({ fetchImpl }), null);
});
