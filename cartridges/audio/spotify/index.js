// Spotify Audio Cartridge for wisp
// Resolves and streams audio directly from Spotify CDN over pure HTTPS using PlayPlay v5.
// Encrypted Ogg Vorbis / FLAC streams are decrypted via the cartridge-shipped playplay.wasm
// cipher module inside AudioStreamingProxy (wisp's generic wasm-cipher runtime).

const USER_AGENT = 'Spotify/131403042 Win32_x86_64/0 (PC desktop)';
const SPCLIENT_BASE = 'https://spclient.wg.spotify.com';
const DESKTOP_CLIENT_ID = '65b708073fc0480ea92a077233ca87bd';
const DESKTOP_VERSION = '1.3.14.3042';
const DEVICE_ID_STORAGE_KEY = 'spotify_device_id';
const PLAYPLAY_VERSION = 5;
const PLAYPLAY_APP_VERSION = '131202781';
const PLAYPLAY_USER_AGENT = 'Spotify/131202781 Linux/Unknown';
const PLAYPLAY_TOKEN = [
  0x02, 0xa8, 0x39, 0x52, 0xe8, 0x28, 0x60, 0xa1,
  0x52, 0x48, 0xff, 0x77, 0xb7, 0xab, 0xa9, 0xbd
];
const SPOTIFY_BASE62 = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';

const CLIENT_TOKEN_TTL_MS = 6 * 3600 * 1000;
const REFUSAL_TTL_MS = 3600 * 1000;
const LICENSE_COOLDOWN_MS = 60 * 1000;
const FORMAT_ACCESS_STORAGE_PREFIX = 'spotify_format_access_';

let _cachedDesktopClientToken = '';
let _cachedDesktopClientTokenAt = 0;
let _bypassSessionClientToken = false;
let _licenseCooldownUntilMs = 0;

function formatAccessAccountKey(session) {
  const raw = String((session && (session.username || session.deviceId)) || 'default')
    .trim()
    .toLowerCase();
  let hash = 2166136261;
  for (let i = 0; i < raw.length; i++) {
    hash ^= raw.charCodeAt(i);
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  return hash.toString(16).padStart(8, '0');
}

// Remembers 403-refused formats per account (1h TTL, persisted in wisp.storage)
// so Free accounts do not waste round trips asking for FLAC / 320 kbps on every track.
const _formatAccess = {
  _loadedKey: '',
  granted: {},
  refused: {},
  _storageKey: function(accountKey) {
    return FORMAT_ACCESS_STORAGE_PREFIX + accountKey;
  },
  ensureLoaded: async function(session) {
    const key = formatAccessAccountKey(session);
    if (this._loadedKey === key) return;
    this._loadedKey = key;
    this.granted = {};
    this.refused = {};
    if (!wisp.storage || typeof wisp.storage.get !== 'function') return;
    try {
      const raw = await wisp.storage.get(this._storageKey(key));
      if (!raw) return;
      const saved = typeof raw === 'string' ? JSON.parse(raw) : raw;
      if (!saved || typeof saved !== 'object') return;
      const now = Date.now();
      if (Array.isArray(saved.granted)) {
        for (let i = 0; i < saved.granted.length; i++) {
          const fmt = Number(saved.granted[i]);
          if (isFinite(fmt) && fmt >= 0 && fmt <= 32) {
            this.granted[fmt] = true;
          }
        }
      }
      if (Array.isArray(saved.refused)) {
        for (let i = 0; i < saved.refused.length; i++) {
          const entry = saved.refused[i];
          if (!Array.isArray(entry) || entry.length < 2) continue;
          const fmt = Number(entry[0]);
          const until = Number(entry[1]);
          if (isFinite(fmt) && fmt >= 0 && fmt <= 32 && isFinite(until) && until > now) {
            // Clamp in case the system clock changed since this entry was saved.
            this.refused[fmt] = Math.min(until, now + REFUSAL_TTL_MS);
          }
        }
      }
    } catch (_) {}
  },
  persist: function() {
    if (!this._loadedKey || !wisp.storage || typeof wisp.storage.set !== 'function') return;
    try {
      const now = Date.now();
      const granted = Object.keys(this.granted).map(Number).filter(function(f) {
        return isFinite(f) && f >= 0 && f <= 32;
      });
      const refused = [];
      const keys = Object.keys(this.refused);
      for (let i = 0; i < keys.length; i++) {
        const fmt = Number(keys[i]);
        const until = Number(this.refused[keys[i]]);
        if (isFinite(fmt) && fmt >= 0 && fmt <= 32 && isFinite(until) && until > now) {
          refused.push([fmt, until]);
        }
      }
      const result = wisp.storage.set(
        this._storageKey(this._loadedKey),
        JSON.stringify({ granted: granted, refused: refused })
      );
      if (result && typeof result.catch === 'function') {
        result.catch(function() {});
      }
    } catch (_) {}
  },
  isRefused: function(format) {
    const until = this.refused[format];
    return until !== undefined && Date.now() < until;
  },
  order: function(quality, files) {
    const ranks = qualityRankList(quality);
    const available = [];
    for (let i = 0; i < files.length; i++) {
      const f = files[i];
      const rank = ranks.indexOf(f.format);
      if (rank !== -1) {
        available.push({ entry: f, rank: rank, refused: this.isRefused(f.format) ? 1 : 0 });
      }
    }
    available.sort(function(a, b) {
      if (a.refused !== b.refused) return a.refused - b.refused;
      return a.rank - b.rank;
    });
    return available.map(function(x) { return x.entry; });
  },
  learn: function(grantedFormat, refusedFormats) {
    const until = Date.now() + REFUSAL_TTL_MS;
    for (let i = 0; i < refusedFormats.length; i++) {
      const fmt = refusedFormats[i];
      delete this.granted[fmt];
      this.refused[fmt] = until;
    }
    this.granted[grantedFormat] = true;
    delete this.refused[grantedFormat];
    this.persist();
  }
};

function qualityRankList(quality) {
  const q = String(quality || 'auto').toLowerCase();
  if (q === 'hires' || q === 'auto') return [22, 16, 2, 1, 0];
  if (q === 'lossless') return [16, 2, 1, 0];
  if (q === 'high') return [2, 1, 0];
  if (q === 'standard') return [1, 0];
  return [22, 16, 2, 1, 0];
}

class SpotifyAuthManager {
  constructor(serviceId = 'spotify') {
    this.serviceId = serviceId;
  }

  async getSession() {
    if (!wisp.service || typeof wisp.service.getSession !== 'function') {
      return null;
    }
    return await wisp.service.getSession(this.serviceId);
  }

  async getTokens(forceRefresh = false) {
    if (wisp.auth && typeof wisp.auth.getTokens === 'function') {
      const tokens = await wisp.auth.getTokens({ serviceId: this.serviceId, forceRefresh: forceRefresh });
      if (tokens) return tokens;
    }
    return await this.getSession();
  }
}

const authManager = new SpotifyAuthManager('spotify');

// ---------------------------------------------------------------------------
// Minimal Protobuf Encoder / Decoder (64-bit safe via floating-point arithmetic)
// ---------------------------------------------------------------------------
function pbVarint(buf, value) {
  let v = Math.floor(Number(value));
  if (v < 0) v = 0;
  while (v >= 0x80) {
    buf.push((v % 0x80) | 0x80);
    v = Math.floor(v / 0x80);
  }
  buf.push(v & 0x7f);
}

function pbFieldVarint(buf, num, value) {
  pbVarint(buf, (num << 3) | 0);
  pbVarint(buf, value);
}

function pbFieldBytes(buf, num, bytes) {
  pbVarint(buf, (num << 3) | 2);
  pbVarint(buf, bytes.length);
  for (let i = 0; i < bytes.length; i++) buf.push(bytes[i]);
}

function pbFieldString(buf, num, str) {
  const bytes = [];
  for (let i = 0; i < str.length; i++) {
    const c = str.charCodeAt(i);
    if (c < 0x80) bytes.push(c);
    else if (c < 0x800) bytes.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
    else bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
  }
  pbFieldBytes(buf, num, bytes);
}

function pbParseFields(bytes) {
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
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 8) });
      pos += 8;
    } else if (wire === 2) {
      const len = readVarint();
      if (pos + len > bytes.length) break;
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + len) });
      pos += len;
    } else if (wire === 5) {
      out.push({ num: num, wire: wire, bytes: bytes.subarray(pos, pos + 4) });
      pos += 4;
    } else {
      break;
    }
  }
  return out;
}

function pbFirstBytes(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 2) return fields[i].bytes;
  }
  return null;
}

function pbFirstVarint(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 0) return fields[i].varint;
  }
  return null;
}

function bytesToHex(bytes) {
  let hex = '';
  for (let i = 0; i < bytes.length; i++) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex;
}

function bytesToAscii(bytes) {
  let out = '';
  for (let i = 0; i < bytes.length; i++) out += String.fromCharCode(bytes[i]);
  return out;
}

function bytesToUtf8(bytes) {
  if (!bytes || bytes.length === 0) return '';
  let out = '';
  let i = 0;
  while (i < bytes.length) {
    const b0 = bytes[i++];
    if (b0 < 0x80) {
      out += String.fromCharCode(b0);
    } else if ((b0 & 0xe0) === 0xc0 && i < bytes.length) {
      const b1 = bytes[i++];
      out += String.fromCharCode(((b0 & 0x1f) << 6) | (b1 & 0x3f));
    } else if ((b0 & 0xf0) === 0xe0 && i + 1 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      out += String.fromCharCode(((b0 & 0x0f) << 12) | ((b1 & 0x3f) << 6) | (b2 & 0x3f));
    } else if ((b0 & 0xf8) === 0xf0 && i + 2 < bytes.length) {
      const b1 = bytes[i++];
      const b2 = bytes[i++];
      const b3 = bytes[i++];
      const cp = (((b0 & 0x07) << 18) | ((b1 & 0x3f) << 12) | ((b2 & 0x3f) << 6) | (b3 & 0x3f)) - 0x10000;
      out += String.fromCharCode(0xd800 + (cp >> 10), 0xdc00 + (cp & 0x3ff));
    }
  }
  return out;
}

function pbZigzag32(v) {
  const n = Number(v) >>> 0;
  return (n >>> 1) ^ -(n & 1);
}

function getClientTimeZone() {
  try {
    if (typeof wisp !== 'undefined' && wisp && wisp.locale && typeof wisp.locale.timezone === 'string') {
      const tz = wisp.locale.timezone.trim();
      if (tz.length > 0) return tz;
    }
    if (typeof Intl !== 'undefined' && typeof Intl.DateTimeFormat === 'function') {
      const tz = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (typeof tz === 'string' && tz.trim().length > 0) return tz.trim();
    }
  } catch (_) {}
  return 'UTC';
}

function getClientLanguage() {
  try {
    if (typeof wisp !== 'undefined' && wisp && wisp.locale) {
      if (typeof wisp.locale.language === 'string' && wisp.locale.language.trim().length > 0) {
        return wisp.locale.language.trim().toLowerCase();
      }
      if (typeof wisp.locale.tag === 'string' && wisp.locale.tag.trim().length > 0) {
        return wisp.locale.tag.trim().split(/[-_.]/)[0].toLowerCase();
      }
    }
    if (typeof Intl !== 'undefined' && typeof Intl.DateTimeFormat === 'function') {
      const locale = Intl.DateTimeFormat().resolvedOptions().locale;
      if (typeof locale === 'string' && locale.trim().length > 0) {
        const primary = locale.trim().split(/[-_.]/)[0].toLowerCase();
        if (primary && primary !== 'c' && primary !== 'posix') return primary;
      }
    }
  } catch (_) {}
  return 'en';
}

function gidToTrackUri(gidBytes) {
  if (!gidBytes || gidBytes.length !== 16) return null;
  // Convert 16-byte big-endian GID to 22-char base62 track ID.
  const digits = new Array(22).fill(0);
  const work = Array.from(gidBytes);
  for (let outIdx = 21; outIdx >= 0; outIdx--) {
    let rem = 0;
    for (let i = 0; i < work.length; i++) {
      const cur = rem * 256 + work[i];
      work[i] = Math.floor(cur / 62);
      rem = cur % 62;
    }
    digits[outIdx] = SPOTIFY_BASE62[rem];
  }
  return 'spotify:track:' + digits.join('');
}

// ---------------------------------------------------------------------------
// Authenticated fetch helper
// ---------------------------------------------------------------------------
async function fetchWithAuth(url, options = {}) {
  let tokens = await authManager.getTokens();
  if (!tokens || !tokens.accessToken) {
    throw new Error('NOT_AUTHENTICATED: No Spotify tokens available');
  }

  const buildHeaders = (t) => Object.assign({
    'Authorization': 'Bearer ' + t.accessToken,
    'Accept': 'application/json',
    'User-Agent': USER_AGENT,
    'App-Platform': 'Win32',
    'Spotify-App-Version': DESKTOP_VERSION
  }, options.headers || {});

  let res = await wisp.fetch(url, {
    method: options.method || 'GET',
    headers: buildHeaders(tokens),
    body: options.body || null,
    responseType: options.responseType
  });

  if (res.status === 401) {
    console.warn('[Spotify/Audio] 401 Unauthorized for ' + url + ', refreshing tokens...');
    tokens = await authManager.getTokens(true);
    if (!tokens || !tokens.accessToken) throw new Error('TOKEN_REFRESH_FAILED');
    res = await wisp.fetch(url, {
      method: options.method || 'GET',
      headers: buildHeaders(tokens),
      body: options.body || null,
      responseType: options.responseType
    });
  }

  return res;
}

// ---------------------------------------------------------------------------
// Desktop protobuf Client-Token (required for /playplay/v1/key)
// ---------------------------------------------------------------------------
function invalidateDesktopClientToken() {
  _cachedDesktopClientToken = '';
  _cachedDesktopClientTokenAt = 0;
  _bypassSessionClientToken = true;
}

function generateFallbackHex(len) {
  let out = '';
  for (let i = 0; i < len; i++) {
    out += Math.floor(Math.random() * 16).toString(16);
  }
  return out;
}

function isValidDeviceId(id) {
  return typeof id === 'string' && /^[0-9a-f]{40}$/i.test(id);
}

async function resolvePersistentDeviceId(session) {
  const sessionId = session && session.deviceId ? String(session.deviceId).toLowerCase() : '';
  if (isValidDeviceId(sessionId)) {
    return sessionId;
  }
  if (wisp.storage && typeof wisp.storage.get === 'function') {
    try {
      const stored = String(await wisp.storage.get(DEVICE_ID_STORAGE_KEY) || '').toLowerCase();
      if (isValidDeviceId(stored)) return stored;
    } catch (_) {}
  }
  let generated = '';
  if (wisp.crypto && typeof wisp.crypto.randomHex === 'function') {
    try {
      generated = String(await wisp.crypto.randomHex(40) || '').toLowerCase();
    } catch (_) {}
  }
  if (!isValidDeviceId(generated)) {
    generated = generateFallbackHex(40);
  }
  if (wisp.storage && typeof wisp.storage.set === 'function') {
    try {
      await wisp.storage.set(DEVICE_ID_STORAGE_KEY, generated);
    } catch (_) {}
  }
  return generated;
}

async function getDesktopClientToken(session, forceRefresh = false) {
  if (!forceRefresh && _cachedDesktopClientToken && (Date.now() - _cachedDesktopClientTokenAt) < CLIENT_TOKEN_TTL_MS) {
    return _cachedDesktopClientToken;
  }
  if (!forceRefresh && !_bypassSessionClientToken && session && session.desktopClientToken) {
    _cachedDesktopClientToken = session.desktopClientToken;
    _cachedDesktopClientTokenAt = Date.now();
    return _cachedDesktopClientToken;
  }

  const deviceId = await resolvePersistentDeviceId(session);

  const win = [];
  pbFieldVarint(win, 1, 10);
  pbFieldVarint(win, 3, 22631);
  pbFieldVarint(win, 4, 2);
  pbFieldVarint(win, 6, 9);
  pbFieldVarint(win, 7, 34404);
  pbFieldVarint(win, 8, 34404);
  pbFieldVarint(win, 10, 1);

  const inner = [];
  pbFieldBytes(inner, 4, win);

  const conn = [];
  pbFieldBytes(conn, 1, inner);
  pbFieldString(conn, 2, deviceId);

  const clientData = [];
  pbFieldString(clientData, 1, DESKTOP_VERSION);
  pbFieldString(clientData, 2, DESKTOP_CLIENT_ID);
  pbFieldBytes(clientData, 3, conn);

  const req = [];
  pbFieldVarint(req, 1, 1);
  pbFieldBytes(req, 2, clientData);

  const res = await wisp.fetch('https://clienttoken.spotify.com/v1/clienttoken', {
    method: 'POST',
    headers: {
      'Authorization': 'Bearer ' + session.accessToken,
      'Content-Type': 'application/x-protobuf',
      'Accept': 'application/x-protobuf',
      'User-Agent': USER_AGENT
    },
    body: new Uint8Array(req),
    responseType: 'bytes'
  });

  if (res.status !== 200 || typeof res.bytes !== 'function') {
    throw new Error('Desktop Client-Token request failed with status ' + res.status);
  }
  const respBytes = await res.bytes();
  const granted = pbFirstBytes(pbParseFields(respBytes), 2);
  if (!granted) throw new Error('clienttoken response missing granted field');
  const tokenBytes = pbFirstBytes(pbParseFields(granted), 1);
  if (!tokenBytes || tokenBytes.length === 0) throw new Error('clienttoken response missing token');
  const token = bytesToAscii(tokenBytes);
  _cachedDesktopClientToken = token;
  _cachedDesktopClientTokenAt = Date.now();
  return token;
}

// ---------------------------------------------------------------------------
// Search (Free & Premium)
// ---------------------------------------------------------------------------
async function searchAudio(query) {
  try {
    const session = await authManager.getTokens();
    if (!session || !session.accessToken) {
      console.log('[Spotify/Audio] User is not logged in to Spotify. Skipping Spotify audio cartridge.');
      return [];
    }

    const qualityLabel = session.isPremium ? 'Lossless / 320 kbps' : '160 kbps (Standard)';

    // Direct match optimization when metadata already originates from Spotify
    if (query.metadataSource === 'spotify' && query.trackId) {
      const isEpisode = String(query.mediaType || '').toLowerCase() === 'episode' ||
        String(query.trackId).startsWith('spotify:episode:');
      const rawId = String(query.trackId).trim();
      const mediaId = isEpisode
        ? (rawId.startsWith('spotify:episode:') ? rawId : ('spotify:episode:' + (rawId.includes(':') ? rawId.split(':').pop() : rawId)))
        : rawId;
      return [{
        mediaId: mediaId,
        cartridgeId: 'spotify',
        title: query.title || '',
        artist: query.artist || (Array.isArray(query.artists) ? query.artists.join(', ') : ''),
        album: query.album || null,
        duration: query.durationSecs || 0,
        thumbnailUrl: null,
        qualityLabel: isEpisode ? (session.isPremium ? '160–320 kbps (Podcast)' : '96 kbps Ogg (Podcast)') : qualityLabel,
        score: 1.0
      }];
    }

    let searchTerm = '';
    if (query.isrc && query.isrc.trim().length > 0) {
      searchTerm = 'isrc:' + query.isrc.trim();
    } else {
      const artistNames = Array.isArray(query.artists) ? query.artists.join(' ') : (query.artist || '');
      searchTerm = (query.title + ' ' + artistNames).trim();
    }

    const searchUrl = 'https://api.spotify.com/v1/search?q=' + encodeURIComponent(searchTerm) + '&type=track&limit=5';
    const res = await fetchWithAuth(searchUrl);
    if (res.status !== 200) {
      console.warn('[Spotify/Audio] Search failed with status: ' + res.status);
      return [];
    }

    const data = await res.json();
    const items = (data && data.tracks && Array.isArray(data.tracks.items)) ? data.tracks.items : [];

    return items.map(function(item, index) {
      const artists = (item.artists || []).map(function(a) { return a.name; }).join(', ');
      const album = item.album ? item.album.name : null;
      const thumb = item.album && item.album.images && item.album.images.length > 0 ? item.album.images[0].url : null;
      const durationSecs = item.duration_ms ? Math.round(item.duration_ms / 1000) : 0;

      return {
        mediaId: String(item.id),
        cartridgeId: 'spotify',
        title: item.name || '',
        artist: artists,
        album: album,
        duration: durationSecs,
        thumbnailUrl: thumb,
        qualityLabel: qualityLabel,
        score: index === 0 ? 0.95 : Math.max(0.1, 0.85 - index * 0.1)
      };
    });
  } catch (err) {
    console.warn('[Spotify/Audio] searchAudio error: ' + err);
    return [];
  }
}

// ---------------------------------------------------------------------------
// Track Relinking & Extended Metadata Helpers
// ---------------------------------------------------------------------------
async function resolveTrackUri(trackUri) {
  if (!trackUri || !trackUri.startsWith('spotify:track:')) return trackUri;
  try {
    const url = SPCLIENT_BASE + '/track-playback/v1/media/' + encodeURIComponent(trackUri) + '?manifestFileFormat=file_ids_mp3';
    const res = await fetchWithAuth(url);
    if (res.status !== 200) return trackUri;
    const data = await res.json();
    const media = data && data.media;
    if (!media || typeof media !== 'object') return trackUri;

    const videos = {};
    const keys = Object.keys(media);
    for (let i = 0; i < keys.length; i++) {
      const entry = media[keys[i]];
      if (entry && typeof entry.video_version_uri === 'string' && entry.video_version_uri) {
        videos[entry.video_version_uri] = true;
      }
    }

    let audio = null;
    let fallback = null;
    for (let i = 0; i < keys.length; i++) {
      const key = keys[i];
      const entry = media[key];
      if (!entry || typeof entry !== 'object') continue;
      const item = entry.item || entry;
      const kind = (item.track_type || '').toString();
      if (kind === 'VIDEO') continue;
      const metaUri = (item.metadata && item.metadata.uri) ? String(item.metadata.uri) : '';
      const resolved = metaUri || key;
      if (videos[key] || videos[resolved]) continue;
      if (kind === 'AUDIO') {
        if (resolved === trackUri) return trackUri;
        if (!audio) audio = resolved;
      } else if (!fallback || resolved === trackUri) {
        fallback = resolved;
      }
    }
    return audio || fallback || trackUri;
  } catch (e) {
    console.warn('[Spotify/Audio] track-playback relink warning: ' + e);
    return trackUri;
  }
}

async function fetchExtendedMetadata(trackUri, kind) {
  const query = [];
  pbFieldVarint(query, 1, kind);
  const ent = [];
  pbFieldString(ent, 1, trackUri);
  pbFieldBytes(ent, 2, query);
  const body = [];
  pbFieldBytes(body, 2, ent);

  const res = await fetchWithAuth(SPCLIENT_BASE + '/extended-metadata/v0/extended-metadata', {
    method: 'POST',
    headers: {
      'Content-Type': 'application/protobuf',
      'Accept': 'application/protobuf',
      'App-Platform': 'Win32'
    },
    body: new Uint8Array(body),
    responseType: 'bytes'
  });

  if (res.status !== 200 || typeof res.bytes !== 'function') {
    throw new Error('extended-metadata (kind=' + kind + ') failed with status ' + res.status);
  }
  const raw = await res.bytes();
  // Unwrap: outer.2 -> ext.3 -> payload.3 -> Any.2
  const path = [2, 3, 3, 2];
  let value = raw;
  for (let i = 0; i < path.length; i++) {
    value = pbFirstBytes(pbParseFields(value), path[i]);
    if (!value) throw new Error('extended-metadata missing field ' + path[i]);
  }
  return value;
}

async function fetchAudioFilesKind5(trackUri) {
  const value = await fetchExtendedMetadata(trackUri, 5);
  const fields = pbParseFields(value);
  const out = [];
  for (let i = 0; i < fields.length; i++) {
    const f = fields[i];
    if (f.num !== 1 || f.wire !== 2) continue;
    const afBytes = pbFirstBytes(pbParseFields(f.bytes), 1);
    if (!afBytes) continue;
    const af = pbParseFields(afBytes);
    const idBytes = pbFirstBytes(af, 1);
    if (!idBytes) continue;
    const format = pbFirstVarint(af, 2);
    out.push({
      file_id: bytesToHex(idBytes),
      format: format === null ? 0 : format
    });
  }
  return out;
}

function normalizeTrackName(value) {
  return String(value || '').trim().toLowerCase().replace(/\s+/g, ' ');
}

function parseTrackMetadataKind10(value) {
  const fields = pbParseFields(value);
  let name = '';
  const artists = {};
  let artistCount = 0;
  let durationMs = 0;
  let isrc = '';
  const alternativeUris = [];
  let canonicalUri = '';

  for (let i = 0; i < fields.length; i++) {
    const f = fields[i];
    if (f.num === 2 && f.wire === 2) {
      name = bytesToUtf8(f.bytes);
    } else if (f.num === 4 && f.wire === 2) {
      const artistNameBytes = pbFirstBytes(pbParseFields(f.bytes), 2);
      const artistName = normalizeTrackName(bytesToUtf8(artistNameBytes));
      if (artistName) {
        if (!artists[artistName]) {
          artists[artistName] = true;
          artistCount++;
        }
      }
    } else if (f.num === 7 && f.wire === 0) {
      durationMs = pbZigzag32(f.varint);
    } else if (f.num === 10 && f.wire === 2 && !isrc) {
      const ext = pbParseFields(f.bytes);
      const typeBytes = pbFirstBytes(ext, 1);
      if (typeBytes && bytesToUtf8(typeBytes).toLowerCase() === 'isrc') {
        const idBytes = pbFirstBytes(ext, 2);
        if (idBytes) isrc = bytesToUtf8(idBytes);
      }
    } else if (f.num === 13 && f.wire === 2) {
      const gid = pbFirstBytes(pbParseFields(f.bytes), 1);
      const uri = gidToTrackUri(gid);
      if (uri && alternativeUris.indexOf(uri) === -1) {
        alternativeUris.push(uri);
      }
    } else if (f.num === 36 && f.wire === 2) {
      canonicalUri = bytesToUtf8(f.bytes);
    }
  }

  return {
    name: name,
    artists: artists,
    artistCount: artistCount,
    durationMs: durationMs,
    isrc: isrc,
    alternativeUris: alternativeUris,
    canonicalUri: canonicalUri
  };
}

function sameRecording(source, target) {
  if (!source || !target) return false;
  if (target.artistCount === 0) return false;
  const targetArtistNames = Object.keys(target.artists);
  for (let i = 0; i < targetArtistNames.length; i++) {
    if (!source.artists[targetArtistNames[i]]) return false;
  }
  if (Math.abs(source.durationMs - target.durationMs) > 2000) return false;
  if (source.isrc && target.isrc) {
    return source.isrc === target.isrc;
  }
  const sourceName = normalizeTrackName(source.name);
  if (!sourceName) return false;
  return sourceName === normalizeTrackName(target.name);
}

async function fetchTrackMetadataKind10(trackUri) {
  try {
    const value = await fetchExtendedMetadata(trackUri, 10);
    return parseTrackMetadataKind10(value);
  } catch (e) {
    console.warn('[Spotify/Audio] track metadata kind 10 lookup failed: ' + e);
    return null;
  }
}

// ---------------------------------------------------------------------------
// PlayPlay v5 License & CDN Resolution
// ---------------------------------------------------------------------------
function parseRetryAfterMs(headers) {
  if (!headers || typeof headers !== 'object') return null;
  const keys = Object.keys(headers);
  let raw = '';
  for (let i = 0; i < keys.length; i++) {
    if (keys[i].toLowerCase() === 'retry-after') {
      raw = String(headers[keys[i]] || '').trim();
      break;
    }
  }
  if (!raw) return null;
  const asSeconds = Number(raw);
  let ms = NaN;
  if (isFinite(asSeconds) && raw.match(/^\d+(\.\d+)?$/)) {
    ms = Math.ceil(asSeconds * 1000);
  } else {
    const parsedDate = Date.parse(raw);
    if (!isNaN(parsedDate)) {
      ms = parsedDate - Date.now();
    }
  }
  if (!isFinite(ms)) return null;
  return Math.max(1000, Math.min(3600 * 1000, ms));
}

async function requestPlayPlayLicense(fileIdHex, accessToken, desktopClientToken) {
  const nowSec = Math.floor(Date.now() / 1000);
  const body = [];
  pbFieldVarint(body, 1, PLAYPLAY_VERSION);
  pbFieldBytes(body, 2, PLAYPLAY_TOKEN);
  pbFieldVarint(body, 4, 1); // INTERACTIVE
  pbFieldVarint(body, 5, 1); // AUDIO_TRACK
  pbFieldVarint(body, 6, nowSec);

  const res = await wisp.fetch(SPCLIENT_BASE + '/playplay/v1/key/' + fileIdHex, {
    method: 'POST',
    headers: {
      'Authorization': 'Bearer ' + accessToken,
      'Client-Token': desktopClientToken,
      'App-Platform': 'Linux',
      'Spotify-App-Version': PLAYPLAY_APP_VERSION,
      'User-Agent': PLAYPLAY_USER_AGENT,
      'X-Client-Id': DESKTOP_CLIENT_ID,
      'Time-Zone': getClientTimeZone(),
      'Accept-Language': getClientLanguage(),
      'Sec-Fetch-Site': 'same-origin',
      'Sec-Fetch-Mode': 'no-cors',
      'Sec-Fetch-Dest': 'empty',
      'Priority': 'u=4, i',
      'Content-Type': 'application/x-www-form-urlencoded',
      'Origin': SPCLIENT_BASE
    },
    body: new Uint8Array(body),
    responseType: 'bytes'
  });

  if (res.status !== 200) {
    if (res.status === 429) {
      console.warn(JSON.stringify(res.headers));
      const retryAfterMs = parseRetryAfterMs(res.headers);
      let bodyText = '';
      if (typeof res.text === 'function') {
        try {
          bodyText = String(await res.text() || '').slice(0, 200);
        } catch (_) {}
      }
      console.warn(
        '[Spotify/Audio] PlayPlay HTTP 429 (retry-after=' +
          (retryAfterMs !== null ? Math.ceil(retryAfterMs / 1000) + 's' : 'none') +
          ', body=' + JSON.stringify(bodyText) + ')'
      );
      const err = new Error(
        'PlayPlay license rate-limited (HTTP 429); retry in ' +
          Math.max(1, Math.ceil((retryAfterMs !== null ? retryAfterMs : LICENSE_COOLDOWN_MS) / 1000)) +
          's'
      );
      err.status = 429;
      err.retryAfterMs = retryAfterMs;
      throw err;
    }
    const err = new Error('PlayPlay license request failed with HTTP ' + res.status);
    err.status = res.status;
    throw err;
  }
  const bytes = await res.bytes();
  if (!bytes || bytes.length !== 24) {
    const err = new Error('PlayPlay license expected 24 bytes, got ' + (bytes ? bytes.length : 0));
    err.status = 500;
    throw err;
  }
  return bytesToHex(bytes);
}

async function resolveStorageUrls(format, fileIdHex) {
  const url = SPCLIENT_BASE + '/storage-resolve/v2/files/audio/interactive/' +
    format + '/' + fileIdHex + '?version=10000000&product=9&platform=39&alt=json';
  const res = await fetchWithAuth(url);
  if (res.status !== 200) {
    throw new Error('storage-resolve/v2 failed with HTTP ' + res.status);
  }
  const data = await res.json();
  const urls = (data && Array.isArray(data.cdnurl)) ? data.cdnurl.filter(function(u) { return typeof u === 'string' && u.length > 0; }) : [];
  if (urls.length === 0) {
    throw new Error('storage-resolve/v2 returned no cdnurl entries');
  }
  return urls;
}

async function resolveRelease(trackUri, preferredQuality, sessionRef) {
  if (Date.now() < _licenseCooldownUntilMs) {
    const secs = Math.max(1, Math.ceil((_licenseCooldownUntilMs - Date.now()) / 1000));
    const err = new Error('PlayPlay license rate-limited; retry in ' + secs + 's');
    err.status = 429;
    throw err;
  }

  await _formatAccess.ensureLoaded(sessionRef.current);
  const files = await fetchAudioFilesKind5(trackUri);
  const candidates = _formatAccess.order(preferredQuality, files);
  if (candidates.length === 0) {
    throw new Error('No supported Spotify audio format available for quality: ' + preferredQuality);
  }

  let retriedClientToken = false;
  let forceFreshClientToken = false;
  let retriedAuth = false;
  let refused = [];

  while (true) {
    let lastErr = null;
    let allForbidden = true;
    let retryToken = false;

    for (let i = 0; i < candidates.length; i++) {
      const candidate = candidates[i];
      let clientToken;
      try {
        clientToken = await getDesktopClientToken(sessionRef.current, forceFreshClientToken);
        forceFreshClientToken = false;
      } catch (e) {
        allForbidden = false;
        lastErr = e;
        break;
      }

      try {
        const licenseHex = await requestPlayPlayLicense(
          candidate.file_id,
          sessionRef.current.accessToken,
          clientToken
        );
        _formatAccess.learn(candidate.format, refused);
        return { chosen: candidate, licenseHex: licenseHex };
      } catch (e) {
        const status = e && e.status ? e.status : 0;
        if (status === 429) {
          invalidateDesktopClientToken();
          if (!retriedClientToken) {
            console.warn('[Spotify/Audio] Retrying PlayPlay license once with a freshly minted Client-Token...');
            retriedClientToken = true;
            forceFreshClientToken = true;
            retryToken = true;
            lastErr = e;
            break;
          }
          const cooldownMs = (e && e.retryAfterMs) ? e.retryAfterMs : LICENSE_COOLDOWN_MS;
          _licenseCooldownUntilMs = Date.now() + cooldownMs;
          throw e;
        }
        if (status === 403) {
          refused.push(candidate.format);
          lastErr = e;
          continue;
        }
        if (status === 401 && !retriedClientToken) {
          invalidateDesktopClientToken();
          retriedClientToken = true;
          forceFreshClientToken = true;
          retryToken = true;
          lastErr = e;
          break;
        }
        allForbidden = false;
        lastErr = e;
        break;
      }
    }

    if (retryToken) continue;

    if (allForbidden && !retriedAuth) {
      const refreshed = await authManager.getTokens(true);
      if (refreshed && refreshed.accessToken) {
        sessionRef.current = refreshed;
        retriedAuth = true;
        refused = [];
        continue;
      }
    }

    throw lastErr || new Error('No playable Spotify format found');
  }
}

async function getStreamUrl(mediaId, options = {}) {
  try {
    const session = await authManager.getTokens();
    if (!session || !session.accessToken) {
      throw new Error('NOT_AUTHENTICATED: Spotify session required for playback');
    }

    const rawId = String(mediaId || '').trim();
    const isEpisode = rawId.startsWith('spotify:episode:') ||
      String(options.mediaType || '').toLowerCase() === 'episode';
    const requestedUri = rawId.startsWith('spotify:')
      ? rawId
      : (isEpisode ? ('spotify:episode:' + rawId) : ('spotify:track:' + rawId));
    const preferredQuality = options.preferredQuality || 'auto';
    const sessionRef = { current: session };

    // 1. Track relinking (prefer AUDIO over paired music VIDEO versions; skip for episodes)
    const primaryUri = isEpisode ? requestedUri : await resolveTrackUri(requestedUri);

    // 2. Acquire PlayPlay v5 license (with canonical relisted-ID + alternative-release fallback on 403 for tracks)
    let resolved;
    try {
      resolved = await resolveRelease(primaryUri, preferredQuality, sessionRef);
    } catch (primaryErr) {
      if (isEpisode) {
        const msg = String(primaryErr && primaryErr.message || primaryErr || '');
        if (msg.indexOf('No supported Spotify audio format') !== -1 || msg.indexOf('missing field') !== -1) {
          throw new Error('Video-only episodes are not yet supported for audio playback.');
        }
        throw primaryErr;
      }
      if (!primaryErr || primaryErr.status !== 403) throw primaryErr;
      const sourceMeta = await fetchTrackMetadataKind10(primaryUri);
      const fallbackUris = [];
      if (sourceMeta) {
        const canonicalUri = sourceMeta.canonicalUri;
        if (canonicalUri && canonicalUri.startsWith('spotify:track:') && canonicalUri !== primaryUri) {
          const targetMeta = await fetchTrackMetadataKind10(canonicalUri);
          if (targetMeta && sameRecording(sourceMeta, targetMeta)) {
            fallbackUris.push(canonicalUri);
          }
        }
        for (let i = 0; i < sourceMeta.alternativeUris.length; i++) {
          const altUri = sourceMeta.alternativeUris[i];
          if (altUri && altUri !== primaryUri && fallbackUris.indexOf(altUri) === -1) {
            fallbackUris.push(altUri);
          }
        }
      }
      let altResult = null;
      for (let i = 0; i < fallbackUris.length; i++) {
        try {
          altResult = await resolveRelease(fallbackUris[i], preferredQuality, sessionRef);
          break;
        } catch (altErr) {
          if (altErr && altErr.status === 429) throw altErr;
        }
      }
      if (!altResult) throw primaryErr;
      resolved = altResult;
    }

    const chosen = resolved.chosen;
    const cdnUrls = await resolveStorageUrls(chosen.format, chosen.file_id);

    const isFlac = chosen.format === 16 || chosen.format === 22;
    const container = isFlac ? 'flac' : 'ogg';
    const bitDepth = chosen.format === 22 ? 24 : (chosen.format === 16 ? 16 : null);
    const bitrate = chosen.format === 2 ? 320 : (chosen.format === 1 ? 160 : (chosen.format === 0 ? 96 : null));

    const result = {
      url: cdnUrls[0],
      format: container,
      sampleRate: 44100,
      headers: {
        'User-Agent': USER_AGENT
      },
      customData: {
        cipher: {
          algorithm: 'wasm-cipher',
          wasmModule: 'playplay.wasm',
          configHex: resolved.licenseHex,
          format: container,
          skipBytes: isFlac ? 0 : 167,
          validateAudioMagic: true,
          fallbackUrls: cdnUrls.slice(1)
        }
      }
    };
    if (bitrate !== null) result.bitrate = bitrate;
    if (bitDepth !== null) result.bitDepth = bitDepth;
    return result;
  } catch (err) {
    console.error('[Spotify/Audio] getStreamUrl error: ' + err);
    throw err;
  }
}

const SpotifyAudioCartridge = { searchAudio, getStreamUrl };
if (typeof module !== 'undefined' && module.exports) module.exports = SpotifyAudioCartridge;
