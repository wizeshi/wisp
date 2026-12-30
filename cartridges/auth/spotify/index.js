// Spotify Auth Cartridge for wisp
// Replicates Spotify Desktop's QR / Device Authorization Flow purely in JS using
// generic wisp.net (TCP, requires "tcp" permission) and wisp.crypto host primitives:
// 1. Pre-fetch a desktop protobuf Client-Token bound to a persistent 40-hex device_id.
// 2. Authorize via Desktop OAuth 2.0 Device Flow (accounts.spotify.com).
// 3. Perform a one-time throwaway AP TCP exchange to obtain a reusable StoredCredential.
// 4. Exchange (username, StoredCredential) over pure HTTPS via login5.spotify.com/v3/login
//    to obtain Login5 access tokens for all spclient / PlayPlay / lyrics / metadata calls.
//    Hourly refreshes use login5.spotify.com/v3/login directly with zero AP socket reuse.

const DESKTOP_CLIENT_ID = '65b708073fc0480ea92a077233ca87bd';
const DESKTOP_VERSION = '1.3.14.3042';
const DESKTOP_USER_AGENT = 'Spotify/131403042 Win32_x86_64/0 (PC desktop)';
const DEVICE_AUTHORIZE_URL = 'https://accounts.spotify.com/oauth2/device/authorize';
const TOKEN_URL = 'https://accounts.spotify.com/api/token';
const LOGIN5_URL = 'https://login5.spotify.com/v3/login';
const DEVICE_ID_STORAGE_KEY = 'spotify_device_id';
const DEFAULT_SCOPES = 'app-remote-control,playlist-modify,playlist-modify-private,playlist-modify-public,playlist-read,playlist-read-collaborative,playlist-read-private,streaming,transfer-auth-session,sts-content-management,ugc-image-upload,user-follow-modify,user-follow-read,user-library-modify,user-library-read,user-modify,user-modify-playback-state,user-modify-private,user-personalized,user-read-birthdate,user-read-currently-playing,user-read-email,user-read-play-history,user-read-playback-position,user-read-playback-state,user-read-private,user-read-recently-played,user-top-read';

const AP_RESOLVE_URL = 'https://apresolve.spotify.com/?type=accesspoint';
const AP_FALLBACK_HOSTS = [
  'ap.spotify.com:443',
  'ap-gew1.spotify.com:443',
  'ap-gew4.spotify.com:443'
];
const AP_DH_PRIME_HEX =
  'ffffffffffffffffc90fdaa22168c234c4c6628b80dc1cd129024e088a67cc74' +
  '020bbea63b139b22514a08798e3404ddef9519b3cd3a431b302b0a6df25f1437' +
  '4fe1356d6d51c245e485b576625e7ec6f44c42e9a63a3620ffffffffffffffff';
const AP_DESKTOP_VERSION_CODE = 131403042;
const AP_DESKTOP_VERSION_STRING = 'Spotify 1.3.14.3042';

// ---------------------------------------------------------------------------
// Protobuf & Byte Helpers
// ---------------------------------------------------------------------------
function _pbVarint(buf, value) {
  let v = Math.floor(Number(value));
  if (v < 0) v = 0;
  while (v >= 0x80) {
    buf.push((v % 0x80) | 0x80);
    v = Math.floor(v / 0x80);
  }
  buf.push(v & 0x7f);
}

function _pbFieldVarint(buf, num, value) {
  _pbVarint(buf, (num << 3) | 0);
  _pbVarint(buf, value);
}

function _pbFieldBytes(buf, num, bytes) {
  _pbVarint(buf, (num << 3) | 2);
  _pbVarint(buf, bytes.length);
  for (let i = 0; i < bytes.length; i++) buf.push(bytes[i]);
}

function _utf8EncodeBytes(str) {
  const bytes = [];
  const s = String(str || '');
  for (let i = 0; i < s.length; i++) {
    const c = s.charCodeAt(i);
    if (c < 0x80) bytes.push(c);
    else if (c < 0x800) bytes.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
    else bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
  }
  return bytes;
}

function _pbFieldString(buf, num, str) {
  _pbFieldBytes(buf, num, _utf8EncodeBytes(str));
}

function _pbParseFields(bytes) {
  const out = [];
  let pos = 0;
  function readVarint() {
    let result = 0;
    let mul = 1;
    while (pos < bytes.length) {
      const b = bytes[pos++];
      result += (b & 0x7f) * mul;
      if ((b & 0x80) === 0) break;
      mul *= 128;
    }
    return result;
  }
  while (pos < bytes.length) {
    const key = readVarint();
    const num = Math.floor(key / 8);
    const wire = key % 8;
    if (wire === 0) {
      out.push({ num: num, wire: wire, varint: readVarint() });
    } else if (wire === 1) {
      if (pos + 8 > bytes.length) break;
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 8) });
      pos += 8;
    } else if (wire === 2) {
      const len = readVarint();
      if (len < 0 || pos + len > bytes.length) break;
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + len) });
      pos += len;
    } else if (wire === 5) {
      if (pos + 4 > bytes.length) break;
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 4) });
      pos += 4;
    } else {
      break;
    }
  }
  return out;
}

function _pbFirstBytes(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 2) return fields[i].bytes;
  }
  return null;
}

function _pbFirstVarint(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 0) return fields[i].varint;
  }
  return null;
}

function _bytesToAscii(bytes) {
  let out = '';
  for (let i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
  return out;
}

function _bytesToUtf8(bytes) {
  if (!bytes || bytes.length === 0) return '';
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b1 = bytes[i++];
    if (b1 < 0x80) {
      out += String.fromCharCode(b1);
    } else if ((b1 & 0xe0) === 0xc0 && i < bytes.length) {
      const b2 = bytes[i++];
      out += String.fromCharCode(((b1 & 0x1f) << 6) | (b2 & 0x3f));
    } else if ((b1 & 0xf0) === 0xe0 && i + 1 < bytes.length) {
      const b2 = bytes[i++];
      const b3 = bytes[i++];
      out += String.fromCharCode(((b1 & 0x0f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f));
    } else {
      out += '?';
    }
  }
  return out;
}

function _base64ToBytes(b64) {
  if (!b64) return new Uint8Array(0);
  const raw = atob(String(b64));
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) {
    out[i] = raw.charCodeAt(i) & 0xff;
  }
  return out;
}

function _bytesToBase64(bytes) {
  if (!bytes || bytes.length === 0) return '';
  const parts = [];
  for (let i = 0; i < bytes.length; i += 4096) {
    const end = i + 4096 < bytes.length ? i + 4096 : bytes.length;
    parts.push(String.fromCharCode.apply(null, bytes.subarray(i, end)));
  }
  return btoa(parts.join(''));
}

function _hexToBytes(hex) {
  const clean = String(hex || '').replace(/\s+/g, '');
  const out = new Uint8Array(Math.floor(clean.length / 2));
  for (let i = 0; i < out.length; i++) {
    out[i] = parseInt(clean.substr(i * 2, 2), 16) & 0xff;
  }
  return out;
}

function _bytesToHex(bytes) {
  let out = '';
  for (let i = 0; i < bytes.length; i++) {
    out += (bytes[i] & 0xff).toString(16).padStart(2, '0');
  }
  return out;
}

function _concatBytes(arrays) {
  let total = 0;
  for (let i = 0; i < arrays.length; i++) total += arrays[i].length;
  const out = new Uint8Array(total);
  let offset = 0;
  for (let i = 0; i < arrays.length; i++) {
    out.set(arrays[i], offset);
    offset += arrays[i].length;
  }
  return out;
}

function _u16be(val) {
  const v = val >>> 0;
  return new Uint8Array([(v >>> 8) & 0xff, v & 0xff]);
}

function _u32be(val) {
  const v = val >>> 0;
  return new Uint8Array([
    (v >>> 24) & 0xff,
    (v >>> 16) & 0xff,
    (v >>> 8) & 0xff,
    v & 0xff
  ]);
}

function _readU16be(bytes, offset) {
  return ((bytes[offset] << 8) | bytes[offset + 1]) >>> 0;
}

function _readU32be(bytes, offset) {
  return (
    (bytes[offset] * 0x1000000) +
    (((bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]) >>> 0)
  );
}

function _generateFallbackHex(len) {
  let out = '';
  for (let i = 0; i < len; i++) {
    out += Math.floor(Math.random() * 16).toString(16);
  }
  return out;
}

function _isValidDeviceId(id) {
  return typeof id === 'string' && /^[0-9a-f]{40}$/i.test(id);
}

function _headerIgnoreCase(headers, name) {
  if (!headers || typeof headers !== 'object') return '';
  const target = String(name || '').toLowerCase();
  const keys = Object.keys(headers);
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === target) {
      return String(headers[keys[i]] || '');
    }
  }
  return '';
}

// ---------------------------------------------------------------------------
// Pure-JS Shannon Stream Cipher (ported from librespot shannon-0.2.0)
// ---------------------------------------------------------------------------
function _shannonRotl(w, x) {
  const u = w >>> 0;
  return ((u << x) | (u >>> (32 - x))) >>> 0;
}

function _shannonSbox1(w) {
  let u = w >>> 0;
  u = (u ^ ((_shannonRotl(u, 5) | _shannonRotl(u, 7)) >>> 0)) >>> 0;
  u = (u ^ ((_shannonRotl(u, 19) | _shannonRotl(u, 22)) >>> 0)) >>> 0;
  return u >>> 0;
}

function _shannonSbox2(w) {
  let u = w >>> 0;
  u = (u ^ ((_shannonRotl(u, 7) | _shannonRotl(u, 22)) >>> 0)) >>> 0;
  u = (u ^ ((_shannonRotl(u, 5) | _shannonRotl(u, 19)) >>> 0)) >>> 0;
  return u >>> 0;
}

class _ShannonCipher {
  constructor(key) {
    this._n = 16;
    this._initKonst = 0x6996c53a;
    this._keyp = 13;
    this._r = new Uint32Array(16);
    this._crc = new Uint32Array(16);
    this._initR = new Uint32Array(16);
    this._konst = this._initKonst;
    this._sbuf = 0;
    this._mbuf = 0;
    this._nbuf = 0;

    this._r[0] = 1;
    this._r[1] = 1;
    for (let i = 2; i < 16; i++) {
      this._r[i] = (this._r[i - 1] + this._r[i - 2]) >>> 0;
    }

    this._loadKey(key);
    this._genKonst();
    this._initR.set(this._r);
  }

  _genKonst() {
    this._konst = this._r[0] >>> 0;
  }

  _cycle() {
    let t = (this._r[12] ^ this._r[13] ^ this._konst) >>> 0;
    t = (_shannonSbox1(t) ^ _shannonRotl(this._r[0], 1)) >>> 0;
    for (let i = 1; i < 16; i++) {
      this._r[i - 1] = this._r[i];
    }
    this._r[15] = t;
    t = _shannonSbox2((this._r[2] ^ this._r[15]) >>> 0);
    this._r[0] = (this._r[0] ^ t) >>> 0;
    this._sbuf = (t ^ this._r[8] ^ this._r[12]) >>> 0;
  }

  _diffuse() {
    for (let i = 0; i < 16; i++) {
      this._cycle();
    }
  }

  _loadKey(key) {
    let offset = 0;
    while (offset + 4 <= key.length) {
      const word = (
        key[offset] |
        (key[offset + 1] << 8) |
        (key[offset + 2] << 16) |
        (key[offset + 3] << 24)
      ) >>> 0;
      this._r[this._keyp] = (this._r[this._keyp] ^ word) >>> 0;
      this._cycle();
      offset += 4;
    }
    if (offset < key.length) {
      let word = 0;
      for (let i = 0; offset + i < key.length; i++) {
        word = (word | (key[offset + i] << (i * 8))) >>> 0;
      }
      this._r[this._keyp] = (this._r[this._keyp] ^ word) >>> 0;
      this._cycle();
    }
    this._r[this._keyp] = (this._r[this._keyp] ^ key.length) >>> 0;
    this._cycle();
    this._crc.set(this._r);
    this._diffuse();
    for (let i = 0; i < 16; i++) {
      this._r[i] = (this._r[i] ^ this._crc[i]) >>> 0;
    }
  }

  nonce(nonceBytes) {
    this._r.set(this._initR);
    this._konst = this._initKonst;
    this._loadKey(nonceBytes);
    this._genKonst();
    this._nbuf = 0;
  }

  nonceU32(n) {
    this.nonce(_u32be(n));
  }

  _crcFunc(val) {
    const t = (this._crc[0] ^ this._crc[2] ^ this._crc[15] ^ val) >>> 0;
    for (let j = 1; j < 16; j++) {
      this._crc[j - 1] = this._crc[j];
    }
    this._crc[15] = t;
  }

  _macFunc(val) {
    const u = val >>> 0;
    this._crcFunc(u);
    this._r[this._keyp] = (this._r[this._keyp] ^ u) >>> 0;
  }

  _process(buf, fullWord, partial) {
    let offset = 0;
    if (this._nbuf !== 0) {
      while (this._nbuf > 0) {
        if (offset < buf.length) {
          partial(offset);
          offset++;
          this._nbuf -= 8;
        } else {
          return;
        }
        this._macFunc(this._mbuf);
      }
    }

    const remaining = buf.length - offset;
    const len = remaining & ~0x3;
    const endWords = offset + len;
    while (offset < endWords) {
      this._cycle();
      fullWord(offset);
      offset += 4;
    }

    if (offset < buf.length) {
      this._cycle();
      this._mbuf = 0;
      this._nbuf = 32;
      while (offset < buf.length) {
        partial(offset);
        offset++;
        this._nbuf -= 8;
      }
    }
  }

  encrypt(buf) {
    this._process(
      buf,
      (offset) => {
        let word = (
          buf[offset] |
          (buf[offset + 1] << 8) |
          (buf[offset + 2] << 16) |
          (buf[offset + 3] << 24)
        ) >>> 0;
        this._macFunc(word);
        word = (word ^ this._sbuf) >>> 0;
        buf[offset] = word & 0xff;
        buf[offset + 1] = (word >>> 8) & 0xff;
        buf[offset + 2] = (word >>> 16) & 0xff;
        buf[offset + 3] = (word >>> 24) & 0xff;
      },
      (offset) => {
        const b = buf[offset] & 0xff;
        this._mbuf = (this._mbuf ^ (b << (32 - this._nbuf))) >>> 0;
        buf[offset] = (b ^ ((this._sbuf >>> (32 - this._nbuf)) & 0xff)) & 0xff;
      }
    );
  }

  decrypt(buf) {
    this._process(
      buf,
      (offset) => {
        let word = (
          buf[offset] |
          (buf[offset + 1] << 8) |
          (buf[offset + 2] << 16) |
          (buf[offset + 3] << 24)
        ) >>> 0;
        word = (word ^ this._sbuf) >>> 0;
        this._macFunc(word);
        buf[offset] = word & 0xff;
        buf[offset + 1] = (word >>> 8) & 0xff;
        buf[offset + 2] = (word >>> 16) & 0xff;
        buf[offset + 3] = (word >>> 24) & 0xff;
      },
      (offset) => {
        const b = ((buf[offset] & 0xff) ^ ((this._sbuf >>> (32 - this._nbuf)) & 0xff)) & 0xff;
        this._mbuf = (this._mbuf ^ (b << (32 - this._nbuf))) >>> 0;
        buf[offset] = b;
      }
    );
  }

  finish(macSize) {
    if (this._nbuf !== 0) {
      this._macFunc(this._mbuf);
    }
    this._cycle();
    this._r[this._keyp] = (this._r[this._keyp] ^ ((this._initKonst ^ (this._nbuf << 3)) >>> 0)) >>> 0;
    this._nbuf = 0;

    for (let i = 0; i < 16; i++) {
      this._r[i] = (this._r[i] ^ this._crc[i]) >>> 0;
    }
    this._diffuse();

    const mac = new Uint8Array(macSize);
    let offset = 0;
    while (offset + 4 <= macSize) {
      this._cycle();
      const s = this._sbuf >>> 0;
      mac[offset] = s & 0xff;
      mac[offset + 1] = (s >>> 8) & 0xff;
      mac[offset + 2] = (s >>> 16) & 0xff;
      mac[offset + 3] = (s >>> 24) & 0xff;
      offset += 4;
    }
    if (offset < macSize) {
      this._cycle();
      const s = this._sbuf >>> 0;
      for (let i = 0; offset + i < macSize; i++) {
        mac[offset + i] = (s >>> (8 * i)) & 0xff;
      }
    }
    return mac;
  }
}

// ---------------------------------------------------------------------------
// Spotify Access Point Protobuf Helpers (One-Time Credential Exchange)
// ---------------------------------------------------------------------------
function _apParseHostPort(raw) {
  const trimmed = String(raw || '').trim();
  const colonIdx = trimmed.lastIndexOf(':');
  if (colonIdx <= 0 || colonIdx >= trimmed.length - 1) return null;
  const host = trimmed.substring(0, colonIdx).trim();
  const port = Number(trimmed.substring(colonIdx + 1).trim());
  if (!host || !isFinite(port) || port < 1 || port > 65535) return null;
  return { host: host, port: Math.floor(port) };
}

function _apEncodeClientHello(gcBytes, clientNonceBytes) {
  const buildInfo = [];
  _pbFieldVarint(buildInfo, 0x0a, 0); // PRODUCT_CLIENT
  _pbFieldVarint(buildInfo, 0x14, 0); // PRODUCT_FLAG_NONE
  _pbFieldVarint(buildInfo, 0x1e, 0x27); // PLATFORM_WIN32_X86_64
  _pbFieldVarint(buildInfo, 0x28, AP_DESKTOP_VERSION_CODE);

  const dh = [];
  _pbFieldBytes(dh, 0x0a, gcBytes);
  _pbFieldVarint(dh, 0x14, 1); // server_keys_known = 1

  const cryptoHello = [];
  _pbFieldBytes(cryptoHello, 0x0a, dh);

  const out = [];
  _pbFieldBytes(out, 0x0a, buildInfo);
  _pbFieldVarint(out, 0x1e, 0); // CRYPTO_SUITE_SHANNON
  _pbFieldBytes(out, 0x32, cryptoHello);
  _pbFieldBytes(out, 0x3c, clientNonceBytes);
  _pbFieldBytes(out, 0x46, [0x1e]);
  return new Uint8Array(out);
}

function _apEncodeClientResponse(challengeBytes) {
  const dh = [];
  _pbFieldBytes(dh, 0x0a, challengeBytes);

  const cryptoResp = [];
  _pbFieldBytes(cryptoResp, 0x0a, dh);

  const out = [];
  _pbFieldBytes(out, 0x0a, cryptoResp);
  _pbFieldBytes(out, 0x14, []); // pow_response
  _pbFieldBytes(out, 0x1e, []); // crypto_response
  return new Uint8Array(out);
}

function _apEncodeLoginPacket({ accessToken, deviceId, username = '' }) {
  const creds = [];
  if (username) {
    _pbFieldString(creds, 0x0a, username);
  }
  _pbFieldVarint(creds, 0x14, 3); // AUTHENTICATION_SPOTIFY_TOKEN
  _pbFieldBytes(creds, 0x1e, _utf8EncodeBytes(accessToken));

  const sys = [];
  _pbFieldVarint(sys, 0x0a, 2); // cpu_family = X86_64
  _pbFieldVarint(sys, 0x3c, 1); // os = Windows
  _pbFieldString(sys, 0x5a, AP_DESKTOP_VERSION_STRING);
  _pbFieldString(sys, 0x64, deviceId);

  const out = [];
  _pbFieldBytes(out, 0x0a, creds);
  _pbFieldBytes(out, 0x32, sys);
  _pbFieldString(out, 0x46, AP_DESKTOP_VERSION_STRING);
  return new Uint8Array(out);
}

function _apExtractGs(responsePayload) {
  for (let i = 0; i <= responsePayload.length - 98; i++) {
    if (responsePayload[i] === 0x52 && responsePayload[i + 1] === 0x60) {
      return responsePayload.subarray(i + 2, i + 98);
    }
  }
  throw new Error('AP_MISSING_DH_PUBLIC_KEY');
}

function _apParseWelcome(data) {
  const fields = _pbParseFields(data);
  const usernameBytes = _pbFirstBytes(fields, 0x0a);
  const credsType = _pbFirstVarint(fields, 0x1e);
  const credsBytes = _pbFirstBytes(fields, 0x28);
  return {
    canonicalUsername: usernameBytes ? _bytesToUtf8(usernameBytes) : '',
    credentialsType: credsType !== null ? credsType : 1,
    reusableCredentials: credsBytes || new Uint8Array(0)
  };
}

function _apParseLoginFailed(data) {
  const fields = _pbParseFields(data);
  const code = _pbFirstVarint(fields, 10);
  const descBytes = _pbFirstBytes(fields, 20);
  return {
    errorCode: code !== null ? code : -1,
    description: descBytes ? _bytesToUtf8(descBytes) : ''
  };
}

class SpotifyAuthCartridge {
  constructor(serviceId = 'spotify') {
    this.serviceId = serviceId;
  }

  async getSession() {
    if (!wisp.service || typeof wisp.service.getSession !== 'function') {
      return null;
    }
    return await wisp.service.getSession(this.serviceId);
  }

  async isAuthenticated() {
    const session = await this.getSession();
    if (!session) return false;
    if (session.authMode === 'login5' && session.storedCredentialBase64 && session.username) {
      return true;
    }
    if (session.refreshToken) return true;
    return !!(session.authMode === 'device_oauth' && session.accessToken && Date.now() < (session.expiresAtMs || 0));
  }

  async getAccessToken() {
    const tokens = await this.getTokens();
    return tokens ? tokens.accessToken : null;
  }

  async _getOrCreateDeviceId(existingSession = null) {
    let stored = '';
    if (wisp.storage && typeof wisp.storage.get === 'function') {
      try {
        stored = (await wisp.storage.get(DEVICE_ID_STORAGE_KEY)) || '';
      } catch (e) {
        console.warn('[Spotify/Auth] Failed to read persisted device_id: ' + e);
      }
    }

    const sessionId = existingSession && existingSession.deviceId ? String(existingSession.deviceId).toLowerCase() : '';
    if (_isValidDeviceId(sessionId)) {
      if (!_isValidDeviceId(stored) && wisp.storage && typeof wisp.storage.set === 'function') {
        try {
          await wisp.storage.set(DEVICE_ID_STORAGE_KEY, sessionId);
        } catch (e) {
          console.warn('[Spotify/Auth] Failed to persist session device_id: ' + e);
        }
      }
      return sessionId;
    }

    if (_isValidDeviceId(stored)) {
      return stored.toLowerCase();
    }

    let generated = '';
    if (wisp.crypto && typeof wisp.crypto.randomHex === 'function') {
      try {
        generated = String(await wisp.crypto.randomHex(40) || '').toLowerCase();
      } catch (e) {
        console.warn('[Spotify/Auth] randomHex failed for device_id: ' + e);
      }
    }
    if (!_isValidDeviceId(generated)) {
      generated = _generateFallbackHex(40);
    }

    if (wisp.storage && typeof wisp.storage.set === 'function') {
      try {
        await wisp.storage.set(DEVICE_ID_STORAGE_KEY, generated);
      } catch (e) {
        console.warn('[Spotify/Auth] Failed to save generated device_id: ' + e);
      }
    }
    return generated;
  }

  async _resolveApEndpoints() {
    const resolved = [];
    try {
      const res = await wisp.fetch(AP_RESOLVE_URL, { method: 'GET' });
      if (res.status === 200) {
        const json = await res.json();
        const list = json && json.accesspoint;
        if (Array.isArray(list)) {
          for (let i = 0; i < list.length; i++) {
            const parsed = _apParseHostPort(list[i]);
            if (parsed) resolved.push(parsed);
          }
        }
      }
    } catch (e) {
      console.warn('[Spotify/Auth] apresolve failed, using fallback AP hosts: ' + e);
    }
    if (resolved.length > 0) return resolved;

    const fallbacks = [];
    for (let i = 0; i < AP_FALLBACK_HOSTS.length; i++) {
      const parsed = _apParseHostPort(AP_FALLBACK_HOSTS[i]);
      if (parsed) fallbacks.push(parsed);
    }
    return fallbacks;
  }

  async _exchangeApCredentialViaTcp({ accessToken, deviceId, username = '' }) {
    if (!wisp.net || typeof wisp.net.connect !== 'function') {
      throw new Error('WISP_NET_UNAVAILABLE');
    }
    if (!wisp.crypto ||
        typeof wisp.crypto.modPow !== 'function' ||
        typeof wisp.crypto.hmacSha1Bytes !== 'function') {
      throw new Error('WISP_CRYPTO_UNAVAILABLE');
    }

    const endpoints = await this._resolveApEndpoints();
    const maxAttempts = Math.min(3, endpoints.length);
    console.log('[Spotify/Auth] Starting one-time AP exchange via JS/TCP (endpoints=' +
      endpoints.length + ', maxAttempts=' + maxAttempts + ')');

    let lastErr = null;
    for (let attempt = 0; attempt < maxAttempts; attempt++) {
      const ep = endpoints[attempt];
      let socketId = -1;
      try {
        socketId = await wisp.net.connect({
          host: ep.host,
          port: ep.port,
          timeoutMs: 6000
        });

        const privHex = (typeof wisp.crypto.randomHex === 'function')
          ? await wisp.crypto.randomHex(190)
          : _generateFallbackHex(190);
        const gcHex = await wisp.crypto.modPow('2', privHex, AP_DH_PRIME_HEX, 96);
        const gcBytes = _hexToBytes(gcHex);

        const nonceHex = (typeof wisp.crypto.randomHex === 'function')
          ? await wisp.crypto.randomHex(32)
          : _generateFallbackHex(32);
        const nonceBytes = _hexToBytes(nonceHex);

        const helloPayload = _apEncodeClientHello(gcBytes, nonceBytes);
        const sentBytes = _concatBytes([
          _u16be(0x0004),
          _u32be(6 + helloPayload.length),
          helloPayload
        ]);
        await wisp.net.write(socketId, sentBytes, { timeoutMs: 5000 });

        const respHeader = await wisp.net.readExact(socketId, 4, { timeoutMs: 8000 });
        const respSize = _readU32be(respHeader, 0);
        if (respSize < 4 || respSize > 65536) {
          throw new Error('AP_INVALID_RESPONSE_SIZE_' + respSize);
        }
        const respPayload = await wisp.net.readExact(socketId, respSize - 4, { timeoutMs: 8000 });
        const gsBytes = _apExtractGs(respPayload);

        const sharedHex = await wisp.crypto.modPow(
          _bytesToHex(gsBytes),
          privHex,
          AP_DH_PRIME_HEX,
          96
        );
        const sharedBytes = _hexToBytes(sharedHex);
        const handshakePackets = _concatBytes([sentBytes, respHeader, respPayload]);

        const keyParts = [];
        for (let i = 1; i <= 5; i++) {
          const blockInput = _concatBytes([handshakePackets, new Uint8Array([i])]);
          const digest = await wisp.crypto.hmacSha1Bytes(sharedBytes, blockInput);
          keyParts.push(digest);
        }
        const allKeys = _concatBytes(keyParts);
        const challenge = await wisp.crypto.hmacSha1Bytes(allKeys.subarray(0, 20), handshakePackets);
        const sendKey = allKeys.subarray(20, 52);
        const recvKey = allKeys.subarray(52, 84);

        const crPayload = _apEncodeClientResponse(challenge);
        const crPacket = _concatBytes([_u32be(4 + crPayload.length), crPayload]);
        await wisp.net.write(socketId, crPacket, { timeoutMs: 5000 });

        const sendCipher = new _ShannonCipher(sendKey);
        const recvCipher = new _ShannonCipher(recvKey);
        let sendNonce = 0;
        let recvNonce = 0;

        const sendEncrypted = async (cmd, payload) => {
          const raw = new Uint8Array(3 + payload.length);
          raw[0] = cmd & 0xff;
          raw[1] = (payload.length >>> 8) & 0xff;
          raw[2] = payload.length & 0xff;
          raw.set(payload, 3);
          sendCipher.nonceU32(sendNonce++);
          sendCipher.encrypt(raw);
          const mac = sendCipher.finish(4);
          await wisp.net.write(socketId, _concatBytes([raw, mac]), { timeoutMs: 5000 });
        };

        const loginPacket = _apEncodeLoginPacket({
          accessToken: accessToken,
          deviceId: deviceId,
          username: username
        });
        await sendEncrypted(0xab, loginPacket);

        for (let pktIdx = 0; pktIdx < 16; pktIdx++) {
          const encHeader = await wisp.net.readExact(socketId, 3, { timeoutMs: 8000 });
          const headerBuf = new Uint8Array(encHeader);
          recvCipher.nonceU32(recvNonce++);
          recvCipher.decrypt(headerBuf);
          const cmd = headerBuf[0];
          const payloadSize = _readU16be(headerBuf, 1);

          const bodyAndMac = await wisp.net.readExact(socketId, payloadSize + 4, { timeoutMs: 8000 });
          const payload = new Uint8Array(bodyAndMac.subarray(0, payloadSize));
          const mac = bodyAndMac.subarray(payloadSize, payloadSize + 4);
          recvCipher.decrypt(payload);
          const expectedMac = recvCipher.finish(4);

          let macOk = true;
          for (let m = 0; m < 4; m++) {
            if (expectedMac[m] !== mac[m]) {
              macOk = false;
              break;
            }
          }
          if (!macOk) {
            console.warn('[Spotify/Auth] AP packet MAC mismatch for cmd=0x' + cmd.toString(16));
          }

          if (cmd === 0x04) {
            await sendEncrypted(0x49, new Uint8Array([0, 0, 0, 0]));
          } else if (cmd === 0xac) {
            const welcome = _apParseWelcome(payload);
            if (!welcome.canonicalUsername || welcome.reusableCredentials.length === 0) {
              throw new Error('AP_WELCOME_INCOMPLETE');
            }
            console.log('[Spotify/Auth] One-time AP exchange succeeded (host=' +
              ep.host + ':' + ep.port +
              ', credType=' + welcome.credentialsType +
              ', credBytes=' + welcome.reusableCredentials.length + ')');
            return {
              username: welcome.canonicalUsername,
              storedCredentialBase64: _bytesToBase64(welcome.reusableCredentials),
              credentialsType: welcome.credentialsType
            };
          } else if (cmd === 0xad) {
            const failed = _apParseLoginFailed(payload);
            const detail = failed.description
              ? 'code=' + failed.errorCode + ', desc=' + failed.description
              : 'code=' + failed.errorCode;
            throw new Error('AP_LOGIN_FAILED (' + detail + ')');
          }
        }
        throw new Error('AP_WELCOME_NOT_RECEIVED');
      } catch (e) {
        lastErr = e;
        console.warn('[Spotify/Auth] AP exchange attempt ' + (attempt + 1) + '/' + maxAttempts +
          ' failed (host=' + ep.host + ':' + ep.port + '): ' + e);
      } finally {
        if (socketId !== -1) {
          try {
            await wisp.net.close(socketId);
          } catch (_) {}
        }
      }
    }

    throw lastErr || new Error('AP_EXCHANGE_FAILED');
  }

  async _fetchDesktopClientToken(deviceId, accessToken = '') {
    try {
      const win = [];
      _pbFieldVarint(win, 1, 10);
      _pbFieldVarint(win, 3, 22631);
      _pbFieldVarint(win, 4, 2);
      _pbFieldVarint(win, 6, 9);
      _pbFieldVarint(win, 7, 34404);
      _pbFieldVarint(win, 8, 34404);
      _pbFieldVarint(win, 10, 1);
      const inner = [];
      _pbFieldBytes(inner, 4, win);
      const conn = [];
      _pbFieldBytes(conn, 1, inner);
      _pbFieldString(conn, 2, deviceId);
      const clientData = [];
      _pbFieldString(clientData, 1, DESKTOP_VERSION);
      _pbFieldString(clientData, 2, DESKTOP_CLIENT_ID);
      _pbFieldBytes(clientData, 3, conn);
      const ctReq = [];
      _pbFieldVarint(ctReq, 1, 1);
      _pbFieldBytes(ctReq, 2, clientData);

      const headers = {
        'Content-Type': 'application/x-protobuf',
        'Accept': 'application/x-protobuf',
        'User-Agent': DESKTOP_USER_AGENT
      };
      if (accessToken) {
        headers['Authorization'] = 'Bearer ' + accessToken;
      }

      const res = await wisp.fetch('https://clienttoken.spotify.com/v1/clienttoken', {
        method: 'POST',
        headers: headers,
        body: new Uint8Array(ctReq),
        responseType: 'bytes'
      });
      if (res.status === 200 && typeof res.bytes === 'function') {
        const respBytes = await res.bytes();
        const granted = _pbFirstBytes(_pbParseFields(respBytes), 2);
        if (granted) {
          const tokBytes = _pbFirstBytes(_pbParseFields(granted), 1);
          if (tokBytes) return _bytesToAscii(tokBytes);
        }
      } else {
        console.warn('[Spotify/Auth] Desktop clienttoken request returned HTTP ' + res.status);
      }
    } catch (e) {
      console.warn('[Spotify/Auth] Desktop protobuf client token warning: ' + e);
    }
    return '';
  }

  async _login5WithStoredCredential(username, storedCredentialBase64, deviceId, clientToken) {
    const clientInfo = [];
    _pbFieldString(clientInfo, 1, DESKTOP_CLIENT_ID);
    _pbFieldString(clientInfo, 2, deviceId);

    const storedCred = [];
    _pbFieldString(storedCred, 1, username);
    _pbFieldBytes(storedCred, 2, _base64ToBytes(storedCredentialBase64));

    const req = [];
    _pbFieldBytes(req, 1, clientInfo);
    _pbFieldBytes(req, 100, storedCred);

    const headers = {
      'Content-Type': 'application/x-protobuf',
      'Accept': 'application/x-protobuf',
      'User-Agent': DESKTOP_USER_AGENT,
      'X-Client-Id': DESKTOP_CLIENT_ID,
      'X-Retry-Count': '0',
      'Origin': 'https://login5.spotify.com',
      'Pragma': 'no-cache',
      'Cache-Control': 'no-cache, no-store, max-age=0',
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    };
    if (clientToken) {
      headers['Client-Token'] = clientToken;
    }

    const res = await wisp.fetch(LOGIN5_URL, {
      method: 'POST',
      headers: headers,
      body: new Uint8Array(req),
      responseType: 'bytes'
    });

    let respBytes = new Uint8Array(0);
    if (typeof res.bytes === 'function') {
      try {
        respBytes = await res.bytes();
      } catch (_) {}
    }
    const fields = respBytes.length > 0 ? _pbParseFields(respBytes) : [];
    const errCode = _pbFirstVarint(fields, 2);

    if (res.status !== 200) {
      throw new Error('LOGIN5_HTTP_' + res.status + (errCode !== null ? '_ERR_' + errCode : ''));
    }
    if (errCode !== null && errCode !== 0) {
      throw new Error('LOGIN5_ERROR_' + errCode);
    }
    if (_pbFirstBytes(fields, 3)) {
      throw new Error('LOGIN5_CHALLENGE_REQUIRED');
    }

    const okBytes = _pbFirstBytes(fields, 1);
    if (!okBytes || okBytes.length === 0) {
      throw new Error('LOGIN5_MISSING_OK');
    }

    const okFields = _pbParseFields(okBytes);
    const respUsernameBytes = _pbFirstBytes(okFields, 1);
    const accessTokenBytes = _pbFirstBytes(okFields, 2);
    const nextCredBytes = _pbFirstBytes(okFields, 3);
    const expiresIn = _pbFirstVarint(okFields, 4);

    if (!accessTokenBytes || accessTokenBytes.length === 0) {
      throw new Error('LOGIN5_MISSING_ACCESS_TOKEN');
    }

    return {
      username: (respUsernameBytes && respUsernameBytes.length > 0) ? _bytesToAscii(respUsernameBytes) : username,
      accessToken: _bytesToAscii(accessTokenBytes),
      storedCredentialBase64: (nextCredBytes && nextCredBytes.length > 0)
        ? _bytesToBase64(nextCredBytes)
        : storedCredentialBase64,
      expiresIn: (expiresIn && expiresIn > 0) ? expiresIn : 3600
    };
  }

  async _exchangeApAndLogin5({ oauthAccessToken, deviceId, clientToken, usernameHint = '' }) {
    const apRes = await this._exchangeApCredentialViaTcp({
      accessToken: oauthAccessToken,
      deviceId: deviceId,
      username: usernameHint || ''
    });

    let effectiveClientToken = clientToken || '';
    if (!effectiveClientToken) {
      effectiveClientToken = await this._fetchDesktopClientToken(deviceId);
    }

    const login5Res = await this._login5WithStoredCredential(
      apRes.username,
      apRes.storedCredentialBase64,
      deviceId,
      effectiveClientToken
    );

    return {
      username: login5Res.username,
      accessToken: login5Res.accessToken,
      storedCredentialBase64: login5Res.storedCredentialBase64,
      credentialsType: Number(apRes.credentialsType || 1),
      expiresIn: login5Res.expiresIn,
      clientToken: effectiveClientToken
    };
  }

  async _fetchAccountProduct(accessToken, clientToken) {
    try {
      const url = 'https://api-partner.spotify.com/pathfinder/v2/query';
      const headers = {
        'Authorization': 'Bearer ' + accessToken,
        'Client-Token': clientToken || '',
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        'User-Agent': DESKTOP_USER_AGENT,
        'App-Platform': 'Win32',
        'Spotify-App-Version': DESKTOP_VERSION
      };
      const payload = {
        operationName: 'accountAttributes',
        variables: {},
        extensions: {
          persistedQuery: {
            version: 1,
            sha256Hash: '41cb03e50f4db7f661057895c23cbec5248dcc5dd3d5cde2ed4bc809ccc2d2e3'
          }
        }
      };
      const res = await wisp.fetch(url, {
        method: 'POST',
        headers: headers,
        body: JSON.stringify(payload)
      });
      if (res.status === 200) {
        const data = await res.json();
        const product = data && data.data && data.data.me && data.data.me.account && data.data.me.account.product;
        return product || 'FREE';
      }
    } catch (e) {
      console.warn('[Spotify/Auth] Failed to fetch account product attributes: ' + e);
    }
    return 'FREE';
  }

  async _saveLogin5Session(login5Result, { deviceId, refreshToken = '', dpopInfo = null, existingProduct = null }) {
    const clientToken = login5Result.clientToken || '';
    const product = existingProduct || await this._fetchAccountProduct(login5Result.accessToken, clientToken);
    const isPremium = String(product).toUpperCase() === 'PREMIUM';
    const lifetimeMs = Math.max(60, Number(login5Result.expiresIn || 3600)) * 1000;

    const newSession = {
      authMode: 'login5',
      accessToken: login5Result.accessToken,
      username: login5Result.username,
      storedCredentialBase64: login5Result.storedCredentialBase64,
      credentialsType: Number(login5Result.credentialsType || 1),
      deviceId: deviceId,
      refreshToken: refreshToken || '',
      clientToken: clientToken,
      desktopClientToken: clientToken,
      expiresAtMs: Date.now() + lifetimeMs,
      clientId: DESKTOP_CLIENT_ID,
      product: product,
      isPremium: isPremium,
      tokenType: 'Bearer'
    };
    if (dpopInfo && dpopInfo.dpopPrivateKeyHex && dpopInfo.dpopPublicKey) {
      newSession.dpopPrivateKeyHex = dpopInfo.dpopPrivateKeyHex;
      newSession.dpopPublicKey = dpopInfo.dpopPublicKey;
      newSession.dpopNonce = dpopInfo.dpopNonce || '';
    }

    await wisp.service.setSession(this.serviceId, newSession);
    console.log('[Spotify/Auth] Login5 session saved (expires in: ' +
      Math.round(lifetimeMs / 1000) + 's, product: ' + product +
      ', isPremium: ' + isPremium + ')');
    return newSession;
  }

  async _saveDeviceOAuthFallbackSession(accessToken, refreshToken, expiresInSecs, deviceId, clientToken, dpopInfo = null) {
    const effectiveClientToken = clientToken || await this._fetchDesktopClientToken(deviceId, accessToken);
    const product = await this._fetchAccountProduct(accessToken, effectiveClientToken);
    const isPremium = String(product).toUpperCase() === 'PREMIUM';
    const lifetimeMs = Math.max(60, Number(expiresInSecs || 3600)) * 1000;

    const newSession = {
      authMode: 'device_oauth',
      accessToken: accessToken,
      refreshToken: refreshToken || '',
      deviceId: deviceId,
      clientToken: effectiveClientToken,
      desktopClientToken: effectiveClientToken,
      expiresAtMs: Date.now() + lifetimeMs,
      clientId: DESKTOP_CLIENT_ID,
      product: product,
      isPremium: isPremium,
      tokenType: (dpopInfo && dpopInfo.tokenType) ? dpopInfo.tokenType : 'Bearer'
    };
    if (dpopInfo && dpopInfo.dpopPrivateKeyHex && dpopInfo.dpopPublicKey) {
      newSession.dpopPrivateKeyHex = dpopInfo.dpopPrivateKeyHex;
      newSession.dpopPublicKey = dpopInfo.dpopPublicKey;
      newSession.dpopNonce = dpopInfo.dpopNonce || '';
    }

    await wisp.service.setSession(this.serviceId, newSession);
    console.log('[Spotify/Auth] Fallback Desktop OAuth session saved (expires in: ' +
      Math.round(lifetimeMs / 1000) + 's, product: ' + product +
      ', isPremium: ' + isPremium +
      ', tokenType: ' + newSession.tokenType +
      ', dpop: ' + Boolean(newSession.dpopPrivateKeyHex) + ')');
    return newSession;
  }

  async _refreshOAuthToken(current, clientToken) {
    const refreshToken = current && current.refreshToken;
    if (!refreshToken) {
      console.warn('[Spotify/Auth] NOT_AUTHENTICATED: OAuth refresh token missing.');
      return null;
    }

    console.log('[Spotify/Auth] Refreshing Spotify Desktop OAuth token...');
    const body = 'grant_type=refresh_token' +
      '&refresh_token=' + encodeURIComponent(refreshToken) +
      '&client_id=' + encodeURIComponent(DESKTOP_CLIENT_ID);

    const useDpop = !!(current.dpopPrivateKeyHex &&
      current.dpopPublicKey &&
      wisp.crypto &&
      typeof wisp.crypto.createDpopProof === 'function');
    let dpopNonce = current.dpopNonce || '';

    const sendRefresh = async () => {
      const headers = {
        'Content-Type': 'application/x-www-form-urlencoded',
        'User-Agent': DESKTOP_USER_AGENT,
        'X-Client-Id': DESKTOP_CLIENT_ID
      };
      if (clientToken) {
        headers['Client-Token'] = clientToken;
      }
      if (useDpop) {
        headers['DPoP'] = await wisp.crypto.createDpopProof({
          privateKeyHex: current.dpopPrivateKeyHex,
          publicKey: current.dpopPublicKey,
          method: 'POST',
          url: TOKEN_URL,
          nonce: dpopNonce || null
        });
      }
      return await wisp.fetch(TOKEN_URL, {
        method: 'POST',
        headers: headers,
        body: body
      });
    };

    let res = await sendRefresh();
    let headerNonce = _headerIgnoreCase(res.headers, 'dpop-nonce');
    if (headerNonce) dpopNonce = headerNonce;

    let data = null;
    try {
      data = await res.json();
    } catch (_) {}

    for (let attempt = 0; attempt < 2; attempt++) {
      if (!useDpop ||
          (res.status !== 400 && res.status !== 401) ||
          !data ||
          data.error !== 'use_dpop_nonce' ||
          !dpopNonce) {
        break;
      }
      console.log('[Spotify/Auth] Retrying DPoP token refresh with server dpop-nonce (HTTP ' +
        res.status + ', attempt ' + (attempt + 1) + ')...');
      res = await sendRefresh();
      headerNonce = _headerIgnoreCase(res.headers, 'dpop-nonce');
      if (headerNonce) dpopNonce = headerNonce;
      try {
        data = await res.json();
      } catch (_) {
        data = null;
      }
    }

    if (res.status !== 200) {
      const errCode = (data && data.error) ? String(data.error) : 'unknown';
      const errDesc = (data && data.error_description) ? String(data.error_description) : '';
      console.error('[Spotify/Auth] OAuth token refresh failed: HTTP ' + res.status +
        ' (' + errCode + (errDesc ? ': ' + errDesc : '') + ')');
      return null;
    }

    if (!data || !data.access_token) {
      console.error('[Spotify/Auth] OAuth refresh response missing access_token');
      return null;
    }

    if (useDpop) {
      console.log('[Spotify/Auth] DPoP token refresh succeeded (tokenType=' +
        (data.token_type || 'Bearer') + ', hasNonce=' + Boolean(dpopNonce) + ')');
    }

    const dpopInfo = useDpop
      ? {
          dpopPrivateKeyHex: current.dpopPrivateKeyHex,
          dpopPublicKey: current.dpopPublicKey,
          dpopNonce: dpopNonce,
          tokenType: data.token_type || current.tokenType || 'Bearer'
        }
      : { tokenType: data.token_type || current.tokenType || 'Bearer' };

    return {
      accessToken: data.access_token,
      refreshToken: data.refresh_token || refreshToken,
      expiresIn: data.expires_in || 3600,
      username: data.username || '',
      dpopInfo: dpopInfo
    };
  }

  async getTokens(forceRefresh = false) {
    const session = await this.getSession();
    const now = Date.now();
    const canUpgradeToLogin5 = Boolean(
      session &&
      session.authMode === 'device_oauth' &&
      !session.storedCredentialBase64 &&
      session.refreshToken &&
      wisp.net &&
      typeof wisp.net.connect === 'function'
    );

    if (!forceRefresh &&
        !canUpgradeToLogin5 &&
        session &&
        (session.authMode === 'login5' || session.authMode === 'device_oauth') &&
        session.accessToken &&
        now < ((session.expiresAtMs || 0) - 60000)) {
      return session;
    }

    if (!wisp.service || typeof wisp.service.withRefreshLock !== 'function') {
      return null;
    }

    return await wisp.service.withRefreshLock(this.serviceId, async () => {
      const current = await this.getSession();
      if (!current) {
        console.warn('[Spotify/Auth] NOT_AUTHENTICATED: No Spotify session found.');
        return null;
      }

      if (!forceRefresh &&
          current.authMode === 'login5' &&
          current.accessToken &&
          Date.now() < ((current.expiresAtMs || 0) - 60000)) {
        return current;
      }

      const deviceId = await this._getOrCreateDeviceId(current);
      let clientToken = current.desktopClientToken || current.clientToken || '';
      const reusedClientToken = Boolean(clientToken && !forceRefresh);
      if (!clientToken || forceRefresh) {
        clientToken = await this._fetchDesktopClientToken(deviceId);
      }

      const backupDpopInfo = (current.dpopPrivateKeyHex && current.dpopPublicKey)
        ? {
            dpopPrivateKeyHex: current.dpopPrivateKeyHex,
            dpopPublicKey: current.dpopPublicKey,
            dpopNonce: current.dpopNonce || ''
          }
        : null;

      // 1. Primary path: pure-HTTPS Login5 refresh using StoredCredential (zero AP TCP calls)
      if (current.storedCredentialBase64 && current.username) {
        try {
          console.log('[Spotify/Auth] Refreshing Spotify token via Login5...');
          const login5Res = await this._login5WithStoredCredential(
            current.username,
            current.storedCredentialBase64,
            deviceId,
            clientToken
          );
          return await this._saveLogin5Session(
            {
              username: login5Res.username,
              accessToken: login5Res.accessToken,
              storedCredentialBase64: login5Res.storedCredentialBase64,
              credentialsType: current.credentialsType || 1,
              expiresIn: login5Res.expiresIn,
              clientToken: clientToken
            },
            {
              deviceId: deviceId,
              refreshToken: current.refreshToken || '',
              dpopInfo: backupDpopInfo,
              existingProduct: current.product || null
            }
          );
        } catch (e) {
          console.warn('[Spotify/Auth] Login5 refresh failed: ' + e);
          if (reusedClientToken) {
            try {
              const freshClientToken = await this._fetchDesktopClientToken(deviceId);
              if (freshClientToken) {
                clientToken = freshClientToken;
                const retryRes = await this._login5WithStoredCredential(
                  current.username,
                  current.storedCredentialBase64,
                  deviceId,
                  clientToken
                );
                return await this._saveLogin5Session(
                  {
                    username: retryRes.username,
                    accessToken: retryRes.accessToken,
                    storedCredentialBase64: retryRes.storedCredentialBase64,
                    credentialsType: current.credentialsType || 1,
                    expiresIn: retryRes.expiresIn,
                    clientToken: clientToken
                  },
                  {
                    deviceId: deviceId,
                    refreshToken: current.refreshToken || '',
                    dpopInfo: backupDpopInfo,
                    existingProduct: current.product || null
                  }
                );
              }
            } catch (retryErr) {
              console.warn('[Spotify/Auth] Login5 retry with fresh Client-Token failed: ' + retryErr);
            }
          }
          if (!current.refreshToken) {
            return null;
          }
        }
      }

      // 2. Auto-upgrade (existing device_oauth session) or recovery path via OAuth refresh -> one-time AP exchange -> Login5
      if (!current.refreshToken) {
        console.warn('[Spotify/Auth] NOT_AUTHENTICATED: Neither StoredCredential nor refresh token available.');
        return null;
      }

      const refreshedOAuth = await this._refreshOAuthToken(current, clientToken);
      if (!refreshedOAuth) {
        return null;
      }

      try {
        console.log('[Spotify/Auth] Upgrading session via one-time AP exchange + Login5...');
        const upgraded = await this._exchangeApAndLogin5({
          oauthAccessToken: refreshedOAuth.accessToken,
          deviceId: deviceId,
          clientToken: clientToken,
          usernameHint: refreshedOAuth.username || current.username || ''
        });
        return await this._saveLogin5Session(upgraded, {
          deviceId: deviceId,
          refreshToken: refreshedOAuth.refreshToken,
          dpopInfo: refreshedOAuth.dpopInfo
        });
      } catch (e) {
        console.warn('[Spotify/Auth] One-time AP/Login5 upgrade failed, keeping OAuth session: ' + e);
        return await this._saveDeviceOAuthFallbackSession(
          refreshedOAuth.accessToken,
          refreshedOAuth.refreshToken,
          refreshedOAuth.expiresIn,
          deviceId,
          clientToken,
          refreshedOAuth.dpopInfo
        );
      }
    });
  }

  async isPremium() {
    const session = await this.getSession();
    if (!session) return false;
    if (session.isPremium !== undefined) return !!session.isPremium;
    if ((session.storedCredentialBase64 && session.username) || session.refreshToken) {
      const tokens = await this.getTokens(false);
      return !!(tokens && tokens.isPremium);
    }
    return false;
  }

  async login() {
    if (!wisp.auth || typeof wisp.auth.openDeviceLogin !== 'function') {
      console.warn('[Spotify/Auth] wisp.auth.openDeviceLogin not available');
      return null;
    }

    const deviceId = await this._getOrCreateDeviceId();
    const clientToken = await this._fetchDesktopClientToken(deviceId);

    const authHeaders = {
      'Content-Type': 'application/x-www-form-urlencoded',
      'User-Agent': DESKTOP_USER_AGENT,
      'X-Client-Id': DESKTOP_CLIENT_ID,
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    };
    if (clientToken) {
      authHeaders['Client-Token'] = clientToken;
    }

    const authRes = await wisp.fetch(DEVICE_AUTHORIZE_URL, {
      method: 'POST',
      headers: authHeaders,
      body: 'client_id=' + encodeURIComponent(DESKTOP_CLIENT_ID) +
        '&scope=' + encodeURIComponent(DEFAULT_SCOPES)
    });

    if (authRes.status !== 200) {
      console.error('[Spotify/Auth] Device authorization request failed: HTTP ' + authRes.status);
      return null;
    }

    const device = await authRes.json();
    if (!device || !device.device_code || !device.user_code) {
      console.error('[Spotify/Auth] Device authorization response missing required fields');
      return null;
    }

    // Match Spotify Desktop's device-flow token polling (plain Bearer + Client-Token, no DPoP).
    const dialogRes = await wisp.auth.openDeviceLogin({
      title: 'Log in to Spotify',
      description: 'Open Spotify in your browser and confirm the code below to link your account.',
      userCode: String(device.user_code),
      verificationUri: String(device.verification_uri || 'https://spotify.com/pair'),
      verificationUriComplete: device.verification_uri_complete ? String(device.verification_uri_complete) : null,
      tokenUrl: TOKEN_URL,
      deviceCode: String(device.device_code),
      clientId: DESKTOP_CLIENT_ID,
      intervalSecs: Number(device.interval || 5),
      expiresInSecs: Number(device.expires_in || 300),
      userAgent: DESKTOP_USER_AGENT,
      clientToken: clientToken || null
    });

    if (!dialogRes || dialogRes.cancelled || !dialogRes.result || !dialogRes.result.accessToken) {
      console.log('[Spotify/Auth] Device login cancelled or incomplete');
      return null;
    }

    const tok = dialogRes.result;
    console.log('[Spotify/Auth] Device login completed (tokenType=' + (tok.tokenType || 'Bearer') + ')');

    try {
      const login5Result = await this._exchangeApAndLogin5({
        oauthAccessToken: tok.accessToken,
        deviceId: deviceId,
        clientToken: clientToken,
        usernameHint: tok.username || ''
      });
      return await this._saveLogin5Session(login5Result, {
        deviceId: deviceId,
        refreshToken: tok.refreshToken || ''
      });
    } catch (e) {
      console.warn('[Spotify/Auth] One-time AP/Login5 exchange failed after login, falling back to OAuth session: ' + e);
      return await this._saveDeviceOAuthFallbackSession(
        tok.accessToken,
        tok.refreshToken || '',
        tok.expiresIn || 3600,
        deviceId,
        clientToken,
        { tokenType: tok.tokenType || 'Bearer' }
      );
    }
  }

  async logout() {
    if (wisp.service && typeof wisp.service.clearSession === 'function') {
      await wisp.service.clearSession(this.serviceId);
    }
    console.log('[Spotify/Auth] Logged out and session cleared');
    return true;
  }
}

const authInstance = new SpotifyAuthCartridge('spotify');

const AuthExport = {
  login: () => authInstance.login(),
  logout: () => authInstance.logout(),
  getSession: () => authInstance.getSession(),
  isAuthenticated: () => authInstance.isAuthenticated(),
  isPremium: () => authInstance.isPremium(),
  getTokens: (forceRefresh) => authInstance.getTokens(forceRefresh)
};

if (typeof module !== 'undefined' && module.exports) {
  module.exports = AuthExport;
}
