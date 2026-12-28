// Spotify Scrobbling Cartridge for wisp
// Modeled on Davidonchik/rustify (crates/rustify/src/connect/event_sender.rs).
// Reports completed plays to:
//   1. gabo-receiver-service/v3/events/ (RawCoreStreamSegment + RawCoreStream)
//   2. presence2/publish/user/{username} (live listening activity / friend presence)
//   3. herodotus/.../CreateResumePointRevision (spotify:list:play-history:v1)

const GABO_URL = 'https://spclient.wg.spotify.com/gabo-receiver-service/v3/events/';
const PRESENCE_BASE = 'https://spclient.wg.spotify.com/presence2/publish/user/';
const RESUME_URL =
  'https://spclient.wg.spotify.com/herodotus/spotify.resumption.v1.ResumePointRevisionService/CreateResumePointRevision';
const ME_URL = 'https://api.spotify.com/v1/me';

const DESKTOP_VERSION = '1.3.14.3042';
const DESKTOP_USER_AGENT = 'Spotify/131403042 Win32_x86_64/0 (PC desktop)';
const SDK_VERSION =
  '0.9.4-rl-essopt-loginsend-onlinesend-bcdsend-heartbeat300.0s/30.0s-modern-payload125kB-batch100';

const CLIENT_ID_BYTES = new Uint8Array([
  0x65, 0xb7, 0x08, 0x07, 0x3f, 0xc0, 0x48, 0x0e,
  0xa9, 0x2a, 0x07, 0x72, 0x33, 0xca, 0x87, 0xbd,
]);
const APP_ID_BYTES = new Uint8Array([
  0x4c, 0x26, 0x9c, 0xe7, 0xad, 0xd4, 0x77, 0x76,
  0xa4, 0x1a, 0xf1, 0x4c, 0xf6, 0x8d, 0x9c, 0xac,
]);
// 1.0f64.to_bits() in little-endian IEEE 754 (0x3ff0000000000000)
const FLOAT64_ONE_LE = [0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xf0, 0x3f];
// Exact IEEE-754 safe integer (< Number.MAX_SAFE_INTEGER = 9007199254740991)
const TIMESTAMP_NS_CONST = 6007200000000000;

const STORAGE_INSTALL_KEY = 'spotify_scrobble_install_id';
const STORAGE_SEQ_KEY = 'spotify_scrobble_sequence';
const STORAGE_USERNAME_KEY = 'spotify_scrobble_username';
const SPOTIFY_DJ_PLAYLIST_ID = '37i9dQZF1EYkqdzj48dyYq';

// ---------------------------------------------------------------------------
// Byte & Safe-Integer Protobuf Helpers (compatible with flutter_js QuickJS)
// ---------------------------------------------------------------------------

function _utf8Bytes(str) {
  const s = String(str || '');
  const out = [];
  for (let i = 0; i < s.length; i++) {
    let code = s.charCodeAt(i);
    if (code < 0x80) {
      out.push(code);
    } else if (code < 0x800) {
      out.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
    } else if (code >= 0xd800 && code <= 0xdbff && i + 1 < s.length) {
      const next = s.charCodeAt(++i);
      code = 0x10000 + (((code & 0x3ff) << 10) | (next & 0x3ff));
      out.push(
        0xf0 | (code >> 18),
        0x80 | ((code >> 12) & 0x3f),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    } else {
      out.push(
        0xe0 | (code >> 12),
        0x80 | ((code >> 6) & 0x3f),
        0x80 | (code & 0x3f)
      );
    }
  }
  return out;
}

function _hexToBytes(hex) {
  const clean = String(hex || '').trim().toLowerCase();
  if (clean.length % 2 !== 0) return null;
  const out = new Uint8Array(clean.length / 2);
  for (let i = 0; i < out.length; i++) {
    const b = parseInt(clean.slice(i * 2, i * 2 + 2), 16);
    if (Number.isNaN(b)) return null;
    out[i] = b;
  }
  return out;
}

function _bytesToHex(bytes) {
  const arr = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes);
  let s = '';
  for (let i = 0; i < arr.length; i++) {
    s += (arr[i] & 0xff).toString(16).padStart(2, '0');
  }
  return s;
}

function _pbVarint(out, value) {
  let v = Math.floor(Number(value) || 0);
  if (!Number.isFinite(v) || v < 0) v = 0;
  while (v >= 0x80) {
    out.push((v % 0x80) | 0x80);
    v = Math.floor(v / 0x80);
  }
  out.push(v & 0x7f);
}

function _pbKey(out, field, wire) {
  _pbVarint(out, field * 8 + wire);
}

function _pbVarintField(out, field, value) {
  _pbKey(out, field, 0);
  _pbVarint(out, value);
}

function _pbBytesField(out, field, bytes) {
  const len = bytes.length;
  _pbKey(out, field, 2);
  _pbVarint(out, len);
  for (let i = 0; i < len; i++) {
    out.push(bytes[i] & 0xff);
  }
}

function _pbStrField(out, field, str) {
  _pbBytesField(out, field, _utf8Bytes(str));
}

function _pbFixed64Field(out, field, leBytes8) {
  _pbKey(out, field, 1);
  for (let i = 0; i < 8; i++) {
    out.push(leBytes8[i] & 0xff);
  }
}

function _pbCtx(out, name, data) {
  const f = [];
  _pbStrField(f, 1, name);
  _pbBytesField(f, 2, data);
  _pbBytesField(out, 3, f);
}

function _concatBytes(parts) {
  let total = 0;
  for (let i = 0; i < parts.length; i++) total += parts[i].length;
  const out = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < parts.length; i++) {
    const p = parts[i];
    for (let j = 0; j < p.length; j++) {
      out[offset++] = p[j] & 0xff;
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// URI & Payload Builders (matching Rustify's event_sender.rs)
// ---------------------------------------------------------------------------

function _normalizeTrackUri(payload) {
  if (!payload) return '';
  const rawUri = String(payload.uri || '').trim();
  if (_isReportableUri(rawUri)) return rawUri;
  const id = String(payload.trackId || '').trim();
  if (_isReportableUri(id)) return id;
  if (String(payload.source || '').toLowerCase() === 'spotify' && id) {
    return 'spotify:track:' + id;
  }
  return '';
}

function _isReportableUri(uri) {
  return uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:');
}

function _normalizeContextUri(payload, trackUri) {
  if (!payload) return trackUri;
  const raw = String(payload.contextUri || '').trim();
  if (raw.startsWith('spotify:') && !raw.startsWith('spotify:local')) {
    return raw;
  }
  const ctxSource = String(payload.contextSource || '').trim().toLowerCase();
  if (ctxSource && ctxSource !== 'spotify') {
    return trackUri;
  }
  const ctxId = String(payload.contextId || '').trim();
  const ctxType = String(payload.contextType || '').trim().toLowerCase();
  if (ctxId.startsWith('spotify:') && !ctxId.startsWith('spotify:local')) {
    return ctxId;
  }
  switch (ctxType) {
    case 'liked_songs':
      return 'spotify:collection';
    case 'playlist':
      return ctxId ? 'spotify:playlist:' + ctxId : trackUri;
    case 'album':
      return ctxId ? 'spotify:album:' + ctxId : trackUri;
    case 'artist':
      return ctxId ? 'spotify:artist:' + ctxId : trackUri;
    case 'dj':
      return 'spotify:playlist:' + (ctxId || SPOTIFY_DJ_PLAYLIST_ID);
    default:
      return trackUri;
  }
}

function _appDesktop() {
  const v = [];
  _pbStrField(v, 1, DESKTOP_VERSION);
  _pbVarintField(v, 2, 0);
  _pbBytesField(v, 3, APP_ID_BYTES);
  return v;
}

function _deviceDesktop(deviceName) {
  const v = [];
  _pbStrField(v, 1, 'windows');
  _pbStrField(v, 2, deviceName || 'PC');
  _pbStrField(v, 3, 'PC');
  _pbStrField(v, 4, '');
  _pbStrField(v, 5, '');
  return v;
}

function _eventBody(name, data, endMs, installBytes, sequenceId, sequence, deviceName) {
  const env = [];
  _pbStrField(env, 2, name);
  _pbCtx(env, 'message', data);

  const client = [];
  _pbBytesField(client, 1, CLIENT_ID_BYTES);
  _pbCtx(env, 'context_client_id', client);

  const inst = [];
  _pbBytesField(inst, 1, installBytes);
  _pbCtx(env, 'context_installation_id', inst);

  _pbCtx(env, 'context_application_desktop', _appDesktop());
  _pbCtx(env, 'context_device_desktop', _deviceDesktop(deviceName));

  const clock = [];
  _pbVarintField(clock, 1, 312);
  _pbVarintField(clock, 2, 470130752);
  _pbCtx(env, 'context_monotonic_clock', clock);

  const sdk = [];
  _pbStrField(sdk, 1, SDK_VERSION);
  _pbStrField(sdk, 2, 'cpp');
  _pbCtx(env, 'context_sdk', sdk);

  _pbCtx(env, 'context_client_context_id', []);

  const time = [];
  _pbVarintField(time, 1, endMs);
  _pbCtx(env, 'context_time', time);

  _pbBytesField(env, 4, sequenceId);
  _pbVarintField(env, 5, sequence);
  return env;
}

function _coreData(r, deviceId, playbackId, streamId, traceId) {
  const dur = Math.max(1, Math.floor(Number(r.durationMs) || 1));
  const start = Math.max(0, Math.floor(Number(r.startMs) || 0));
  const end = Math.max(start, Math.floor(Number(r.endMs) || start));
  const d = [];
  _pbBytesField(d, 1, playbackId);
  _pbVarintField(d, 2, 0);
  _pbVarintField(d, 3, dur);
  _pbVarintField(d, 4, dur);
  _pbStrField(d, 5, 'fwdbtn');
  _pbStrField(d, 6, 'fwdbtn');
  _pbFixed64Field(d, 7, FLOAT64_ONE_LE);
  _pbVarintField(d, 8, start);
  _pbVarintField(d, 9, end);
  _pbVarintField(d, 10, 0);
  _pbVarintField(d, 11, 0);
  _pbVarintField(d, 12, 0);
  _pbStrField(d, 13, 'audio');
  _pbVarintField(d, 14, TIMESTAMP_NS_CONST);
  _pbStrField(d, 15, r.trackUri);
  _pbVarintField(d, 16, 470107845);
  _pbVarintField(d, 17, 470130752);
  _pbVarintField(d, 18, 1);
  _pbStrField(d, 19, 'context');
  _pbStrField(d, 20, 'boombox');
  _pbStrField(d, 21, '');
  _pbBytesField(d, 22, streamId);
  _pbStrField(d, 23, '');
  _pbStrField(d, 24, '');
  _pbStrField(d, 25, r.contextUri);
  _pbVarintField(d, 26, start);
  _pbVarintField(d, 27, end);
  _pbVarintField(d, 28, 0);
  _pbVarintField(d, 30, 0);
  _pbStrField(d, 31, 'unknown');
  _pbVarintField(d, 33, dur);
  _pbVarintField(d, 34, dur);
  _pbVarintField(d, 36, 0);
  _pbBytesField(d, 38, traceId);
  _pbStrField(d, 39, 'list-player');
  _pbStrField(d, 40, r.contextUri);
  _pbStrField(d, 43, 'speaker');
  _pbStrField(d, 44, 'unknown');
  const zeroFields = [45, 46, 47, 48, 50, 51, 54];
  for (let i = 0; i < zeroFields.length; i++) {
    _pbVarintField(d, zeroFields[i], 0);
  }
  _pbStrField(d, 56, 'Vorbis 160 kbps');
  _pbStrField(d, 58, 'none');
  _pbStrField(d, 59, 'app_integration');
  _pbStrField(d, 62, 'partner_api_client');
  _pbStrField(d, 63, 'partner_api_client');
  _pbStrField(d, 64, '5KxtNaVMeuins1PBBJ1Xmo');
  _pbStrField(d, 65, 'ssp~06632f296dfe70e75f1dc056df71039fa71f');
  _pbStrField(d, 66, '');
  _pbStrField(d, 67, '');
  _pbVarintField(d, 70, 1);
  _pbVarintField(d, 71, 0);
  _pbVarintField(d, 72, 1);
  _pbVarintField(d, 73, start);
  const zeroFields2 = [74, 76, 77, 78];
  for (let i = 0; i < zeroFields2.length; i++) {
    _pbVarintField(d, zeroFields2[i], 0);
  }
  _pbStrField(d, 79, 'spotify');
  _pbStrField(d, 80, 'PC desktop');
  _pbStrField(d, 81, 'computer');
  _pbStrField(d, 82, '');
  _pbStrField(d, 84, 'local');
  _pbStrField(d, 87, 'fwdbtn');
  _pbStrField(d, 88, deviceId);
  return d;
}

function _streamData(r, deviceId, playbackId, streamId, traceId) {
  const dur = Math.max(1, Math.floor(Number(r.durationMs) || 1));
  const start = Math.max(0, Math.floor(Number(r.startMs) || 0));
  const end = Math.max(start, Math.floor(Number(r.endMs) || start));
  const d = [];
  _pbBytesField(d, 1, playbackId);
  _pbStrField(d, 2, '');
  _pbStrField(d, 3, '');
  _pbStrField(d, 4, '');
  _pbStrField(d, 5, 'audio');
  _pbStrField(d, 9, 'partner_api_client');
  _pbStrField(d, 10, 'fwdbtn');
  _pbStrField(d, 11, 'partner_api_client');
  _pbStrField(d, 12, 'fwdbtn');
  _pbVarintField(d, 13, start);
  _pbVarintField(d, 14, dur);
  _pbVarintField(d, 15, dur);
  const zeroFields = [16, 17, 19, 20];
  for (let i = 0; i < zeroFields.length; i++) {
    _pbVarintField(d, zeroFields[i], 0);
  }
  _pbVarintField(d, 21, r.shuffle ? 1 : 0);
  _pbStrField(d, 22, 'Vorbis 160 kbps');
  _pbStrField(d, 23, r.contextUri);
  _pbStrField(d, 24, r.trackUri);
  _pbStrField(d, 25, '');
  _pbVarintField(d, 26, 0);
  _pbVarintField(d, 27, 0);
  _pbStrField(d, 28, 'context');
  _pbStrField(d, 29, 'app_integration');
  _pbStrField(d, 32, 'none');
  _pbStrField(d, 34, '');
  _pbStrField(d, 35, '');
  _pbVarintField(d, 37, TIMESTAMP_NS_CONST);
  _pbStrField(d, 38, 'full');
  _pbVarintField(d, 39, 1);
  _pbVarintField(d, 40, 0);
  _pbVarintField(d, 42, 0);
  _pbVarintField(d, 43, 0);
  _pbStrField(d, 44, 'local');
  _pbStrField(d, 45, 'boombox');
  _pbVarintField(d, 46, 0);
  _pbStrField(d, 47, '');
  _pbStrField(d, 48, 'ssp~06632f296dfe70e75f1dc056df71039fa71f');
  _pbStrField(d, 49, '');
  _pbStrField(d, 52, '');
  _pbBytesField(d, 53, streamId);
  _pbVarintField(d, 54, 0);
  _pbVarintField(d, 55, 1);
  _pbVarintField(d, 56, end);
  _pbVarintField(d, 57, 0);
  _pbStrField(d, 59, '5KxtNaVMeuins1PBBJ1Xmo');
  _pbStrField(d, 61, '');
  _pbStrField(d, 64, '');
  _pbVarintField(d, 67, 0);
  _pbStrField(d, 69, 'boombox');
  _pbBytesField(d, 70, traceId);
  _pbStrField(d, 71, 'list-player');
  _pbStrField(d, 75, 'speaker');
  _pbStrField(d, 76, 'unknown');
  _pbStrField(d, 77, r.contextUri);
  _pbStrField(d, 78, 'spotify');
  _pbStrField(d, 79, 'PC desktop');
  _pbStrField(d, 80, 'computer');
  _pbStrField(d, 82, deviceId);
  return d;
}

function buildPresenceBody(trackUri, contextUri, contextIndex) {
  const track = [];
  _pbStrField(track, 1, trackUri);
  _pbStrField(track, 2, contextUri);
  _pbVarintField(track, 5, Math.max(0, Math.floor(Number(contextIndex) || 0)));
  const state = [];
  _pbBytesField(state, 6, track);
  return new Uint8Array(state);
}

function buildResumeBody(trackUri, endMs) {
  const end = Math.max(0, Math.floor(Number(endMs) || 0));
  const snapshot = [];
  _pbStrField(snapshot, 6, trackUri);
  const revision = [];
  _pbBytesField(revision, 2, snapshot);
  const created = [];
  _pbVarintField(created, 1, Math.floor(end / 1000));
  _pbVarintField(created, 2, (end % 1000) * 1000000);
  _pbBytesField(revision, 3, created);
  const body = [];
  _pbStrField(body, 2, 'spotify:list:play-history:v1');
  _pbBytesField(body, 4, revision);
  return new Uint8Array(body);
}

function buildGaboBatchBody(params) {
  const body = [];
  const seg = _eventBody(
    'RawCoreStreamSegment',
    _coreData(params.report, params.deviceId, params.playbackId, params.streamId, params.traceId),
    params.report.endMs,
    params.installBytes,
    params.sequenceId,
    params.seq1,
    params.deviceName
  );
  _pbBytesField(body, 1, seg);
  const stream = _eventBody(
    'RawCoreStream',
    _streamData(params.report, params.deviceId, params.playbackId, params.streamId, params.traceId),
    params.report.endMs,
    params.installBytes,
    params.sequenceId,
    params.seq2,
    params.deviceName
  );
  _pbBytesField(body, 1, stream);
  return new Uint8Array(body);
}

// ---------------------------------------------------------------------------
// Auth & Persistent State Helpers
// ---------------------------------------------------------------------------

async function _getInstallBytes() {
  try {
    const saved = await wisp.storage.get(STORAGE_INSTALL_KEY);
    if (saved) {
      const parsed = _hexToBytes(saved);
      if (parsed && parsed.length === 16) return parsed;
    }
  } catch (_) {}
  const hex = await wisp.crypto.randomHex(32);
  const bytes = _hexToBytes(hex);
  const finalBytes = bytes && bytes.length === 16 ? bytes : new Uint8Array(16);
  try {
    await wisp.storage.set(STORAGE_INSTALL_KEY, _bytesToHex(finalBytes));
  } catch (_) {}
  return finalBytes;
}

async function _nextSequencePair() {
  let seq = 1;
  try {
    const raw = await wisp.storage.get(STORAGE_SEQ_KEY);
    const parsed = parseInt(String(raw || '0'), 10);
    if (Number.isFinite(parsed) && parsed > 0) seq = parsed;
  } catch (_) {}
  const seq1 = Math.max(1, seq);
  const seq2 = seq1 + 1;
  const next = seq2 + 1;
  try {
    await wisp.storage.set(STORAGE_SEQ_KEY, String(next));
  } catch (_) {}
  return [seq1, seq2];
}

async function _randomBytes16() {
  const hex = await wisp.crypto.randomHex(32);
  const b = _hexToBytes(hex);
  return b && b.length === 16 ? b : new Uint8Array(16);
}

async function _resolveUsername(tokens) {
  if (tokens && tokens.username && String(tokens.username).trim()) {
    return String(tokens.username).trim();
  }
  try {
    const cached = await wisp.storage.get(STORAGE_USERNAME_KEY);
    if (cached && String(cached).trim()) return String(cached).trim();
  } catch (_) {}
  if (!tokens || !tokens.accessToken) return '';
  try {
    const res = await wisp.fetch(ME_URL, {
      method: 'GET',
      headers: {
        Authorization: 'Bearer ' + tokens.accessToken,
        Accept: 'application/json',
      },
      label: 'Spotify /v1/me',
    });
    if (res && res.status >= 200 && res.status < 300) {
      const data = await res.json();
      const id = data && data.id ? String(data.id).trim() : '';
      if (id) {
        try {
          await wisp.storage.set(STORAGE_USERNAME_KEY, id);
        } catch (_) {}
        return id;
      }
    }
  } catch (_) {}
  return '';
}

function _spotifyHeaders(token, acceptProto) {
  const h = {
    Authorization: 'Bearer ' + token,
    'Content-Type': 'application/x-protobuf',
    'App-Platform': 'Win32',
    'User-Agent': DESKTOP_USER_AGENT,
  };
  if (acceptProto) h.Accept = 'application/x-protobuf';
  return h;
}

function _isRetryableStatus(status) {
  return status === 0 || status === 429 || (status >= 500 && status <= 599);
}

async function _sendWithAuthRetry(sendFn, initialTokens) {
  let res = await sendFn(initialTokens.accessToken);
  if (res && res.status === 401) {
    const refreshed = await wisp.auth.getTokens({
      serviceId: 'spotify',
      forceRefresh: true,
    });
    if (refreshed && refreshed.accessToken) {
      res = await sendFn(refreshed.accessToken);
    }
  }
  return res;
}

// ---------------------------------------------------------------------------
// Public Cartridge API
// ---------------------------------------------------------------------------

async function isConfigured() {
  const tokens = await wisp.auth.getTokens({ serviceId: 'spotify' });
  return Boolean(tokens && tokens.accessToken);
}

async function updateNowPlaying(payload) {
  const trackUri = _normalizeTrackUri(payload);
  if (!trackUri) {
    return { ok: true };
  }
  const tokens = await wisp.auth.getTokens({ serviceId: 'spotify' });
  if (!tokens || !tokens.accessToken) {
    return { ok: false, retryable: false, status: 401, error: 'Not authenticated' };
  }
  const username = await _resolveUsername(tokens);
  if (!username) {
    return { ok: false, retryable: false, error: 'Missing Spotify username' };
  }
  const contextUri = _normalizeContextUri(payload, trackUri);
  const body = buildPresenceBody(trackUri, contextUri, payload.contextIndex || 0);
  try {
    const res = await _sendWithAuthRetry(
      (accessToken) =>
        wisp.fetch(PRESENCE_BASE + encodeURIComponent(username), {
          method: 'PUT',
          headers: _spotifyHeaders(accessToken, false),
          body,
          label: 'Spotify Presence2',
        }),
      tokens
    );
    const status = (res && res.status) || 0;
    if (status >= 200 && status < 300) {
      return { ok: true, status };
    }
    return {
      ok: false,
      retryable: _isRetryableStatus(status),
      status,
      error: 'Presence HTTP ' + status,
    };
  } catch (e) {
    return { ok: false, retryable: true, error: String(e) };
  }
}

async function scrobble(payload) {
  const trackUri = _normalizeTrackUri(payload);
  if (!trackUri) {
    return { ok: false, retryable: false, error: 'Unsupported non-Spotify URI' };
  }
  const tokens = await wisp.auth.getTokens({ serviceId: 'spotify' });
  if (!tokens || !tokens.accessToken) {
    return { ok: false, retryable: false, status: 401, error: 'Not authenticated' };
  }
  const username = await _resolveUsername(tokens);
  if (!username) {
    return { ok: false, retryable: false, error: 'Missing Spotify username' };
  }

  const contextUri = _normalizeContextUri(payload, trackUri);
  const listenedMs = Math.max(1, Math.floor(Number(payload.listenedMs) || 1));
  const endMs = Math.max(
    listenedMs,
    Math.floor(Number(payload.endedAtMs) || Date.now())
  );
  const startMs = Math.max(0, endMs - listenedMs);

  const installBytes = await _getInstallBytes();
  const [seq1, seq2] = await _nextSequencePair();
  const seqInput = _concatBytes([installBytes, new Uint8Array([0x5f]), _utf8Bytes(username)]);
  const sequenceId = await wisp.crypto.sha1Bytes(seqInput);
  const playbackId = await _randomBytes16();
  const streamId = await _randomBytes16();
  const traceId = await _randomBytes16();
  const deviceId = String(tokens.deviceId || 'wisp-desktop');

  const gaboBody = buildGaboBatchBody({
    report: {
      trackUri,
      contextUri,
      contextIndex: Math.max(0, Math.floor(Number(payload.contextIndex) || 0)),
      shuffle: Boolean(payload.shuffle),
      startMs,
      endMs,
      durationMs: listenedMs,
    },
    deviceId,
    deviceName: 'PC',
    playbackId,
    streamId,
    traceId,
    installBytes,
    sequenceId,
    seq1,
    seq2,
  });
  const presenceBody = buildPresenceBody(trackUri, contextUri, payload.contextIndex || 0);
  const resumeBody = buildResumeBody(trackUri, endMs);

  const safePost = async (fn, label) => {
    try {
      const r = await _sendWithAuthRetry(fn, tokens);
      const status = (r && r.status) || 0;
      return { ok: status >= 200 && status < 300, status, error: status >= 200 && status < 300 ? null : label + ' HTTP ' + status };
    } catch (e) {
      return { ok: false, status: 0, error: label + ': ' + String(e) };
    }
  };

  const [history, social, revision] = await Promise.all([
    safePost(
      (accessToken) =>
        wisp.fetch(GABO_URL, {
          method: 'POST',
          headers: _spotifyHeaders(accessToken, true),
          body: gaboBody,
          label: 'Spotify Gabo Events',
        }),
      'History'
    ),
    safePost(
      (accessToken) =>
        wisp.fetch(PRESENCE_BASE + encodeURIComponent(username), {
          method: 'PUT',
          headers: _spotifyHeaders(accessToken, false),
          body: presenceBody,
          label: 'Spotify Presence2',
        }),
      'Presence'
    ),
    safePost(
      (accessToken) =>
        wisp.fetch(RESUME_URL, {
          method: 'POST',
          headers: _spotifyHeaders(accessToken, true),
          body: resumeBody,
          label: 'Spotify Play History Revision',
        }),
      'Resume'
    ),
  ]);

  if (history.ok && revision.ok) {
    return { ok: true, status: 200 };
  }

  const failing = !history.ok ? history : revision;
  const errors = [];
  if (!history.ok) errors.push(history.error);
  if (!revision.ok) errors.push(revision.error);
  if (!social.ok) errors.push(social.error);

  return {
    ok: false,
    retryable: _isRetryableStatus(history.status) || _isRetryableStatus(revision.status),
    status: failing.status || undefined,
    error: errors.join('; '),
  };
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    isConfigured,
    updateNowPlaying,
    scrobble,
  };
}
