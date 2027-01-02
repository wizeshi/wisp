// Spotify Metadata Cartridge for wisp
// Powered by Service Realm Vault (wisp.service) for independent authentication & token caching.
// Provides catalog search, tracks, albums, artists, playlists, user library, canvas, and mutations.

const SPOTIFY_BASE62 = '0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ';
const USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.8127.108 Spotify/1.3.14.3042 Safari/537.36';
const APP_VERSION = '1.3.14.3042';
const SPOTIFY_DJ_PLAYLIST_ID = '37i9dQZF1EYkqdzj48dyYq';

// ---------------------------------------------------------------------------
// Localization Helpers (powered by host wisp.locale, matching rustify)
// ---------------------------------------------------------------------------
const MARKET_TO_LOCALE = {
  AR: 'es-AR',
  AU: 'en-AU',
  AT: 'de-AT',
  BE: 'nl-BE',
  BR: 'pt-BR',
  CA: 'en-CA',
  CH: 'de-CH',
  DE: 'de-DE',
  DK: 'da-DK',
  ES: 'es-ES',
  FI: 'fi-FI',
  FR: 'fr-FR',
  GB: 'en-GB',
  IE: 'en-IE',
  IN: 'en-IN',
  IT: 'it-IT',
  JP: 'ja-JP',
  KR: 'ko-KR',
  MX: 'es-MX',
  NL: 'nl-NL',
  NO: 'nb-NO',
  PL: 'pl-PL',
  PT: 'pt-PT',
  SE: 'sv-SE',
  US: 'en-US'
};

function getLocaleInfo() {
  return (typeof wisp !== 'undefined' && wisp && wisp.locale) ? wisp.locale : {};
}

function getAcceptLanguage(explicitLang) {
  const primaryTag = (raw) =>
    typeof raw === 'string' ? raw.split(/[,;]/)[0].trim() : '';
  const explicit = primaryTag(explicitLang);
  if (explicit) return explicit;
  const market = getEffectiveMarket();
  if (market && MARKET_TO_LOCALE[market]) {
    return MARKET_TO_LOCALE[market];
  }
  const loc = getLocaleInfo();
  const tag = primaryTag(loc.tag);
  if (tag) return tag;
  const al = primaryTag(loc.acceptLanguage);
  if (al) return al;
  return 'en-US';
}

function getSpotifyLocale(explicitLang) {
  const full = getAcceptLanguage(explicitLang);
  const first = full.split(/[,;]/)[0].trim();
  if (!first) return '';
  const code = first.split('-')[0].toLowerCase();
  return (code === 'pt' || code === 'zh') ? first : code;
}

function getClientTimeZone(explicitTz) {
  if (typeof explicitTz === 'string' && explicitTz.trim().length > 0) {
    return explicitTz.trim();
  }
  const hostTz = getLocaleInfo().timezone;
  if (typeof hostTz === 'string' && hostTz.trim().length > 0) {
    return hostTz.trim();
  }
  try {
    if (typeof Intl !== 'undefined' && Intl.DateTimeFormat) {
      const resolved = Intl.DateTimeFormat().resolvedOptions().timeZone;
      if (typeof resolved === 'string' && resolved.trim().length > 0) {
        return resolved.trim();
      }
    }
  } catch (_) {}
  return 'UTC';
}

function getEffectiveMarket(explicitMarket) {
  const m = String(explicitMarket || getLocaleInfo().market || '').trim().toUpperCase();
  return /^[A-Z]{2}$/.test(m) ? m : '';
}

function isSpotifyDjUri(uriOrId) {
  if (!uriOrId) return false;
  const s = String(uriOrId);
  return s === SPOTIFY_DJ_PLAYLIST_ID ||
    s === 'spotify:playlist:' + SPOTIFY_DJ_PLAYLIST_ID ||
    s.includes(SPOTIFY_DJ_PLAYLIST_ID);
}

// ---------------------------------------------------------------------------
// Base62 <-> Hex GID conversion
// ---------------------------------------------------------------------------
function spotifyIdToHexGid(id) {
  if (!id) return '';
  const clean = id.includes(':') ? id.split(':').pop() : id;
  if (clean.length !== 22) return clean;

  const bytes = [0];
  for (let i = 0; i < clean.length; i++) {
    const idx = SPOTIFY_BASE62.indexOf(clean[i]);
    if (idx === -1) return clean;
    let carry = idx;
    for (let j = 0; j < bytes.length; j++) {
      const val = bytes[j] * 62 + carry;
      bytes[j] = val & 0xff;
      carry = val >> 8;
    }
    while (carry > 0) {
      bytes.push(carry & 0xff);
      carry >>= 8;
    }
  }
  let hex = '';
  for (let i = bytes.length - 1; i >= 0; i--) {
    hex += bytes[i].toString(16).padStart(2, '0');
  }
  return hex.padStart(32, '0');
}

function hexGidToSpotifyId(hex) {
  if (!hex || hex.length !== 32) return hex || '';

  const bytes = [];
  for (let i = 0; i < hex.length; i += 2) {
    bytes.push(parseInt(hex.substr(i, 2), 16));
  }
  const chars = [];
  let current = bytes;
  while (current.length > 0 && !(current.length === 1 && current[0] === 0)) {
    const next = [];
    let remainder = 0;
    for (let i = 0; i < current.length; i++) {
      const acc = remainder * 256 + current[i];
      const div = Math.floor(acc / 62);
      remainder = acc % 62;
      if (next.length > 0 || div > 0) {
        next.push(div);
      }
    }
    chars.push(SPOTIFY_BASE62[remainder]);
    current = next;
  }
  return chars.reverse().join('').padStart(22, '0');
}

function generateUuid() {
  if (typeof crypto !== 'undefined' && typeof crypto.randomUUID === 'function') {
    return crypto.randomUUID();
  }
  return 'xxxxxxxx-xxxx-4xxx-yxxx-xxxxxxxxxxxx'.replace(/[xy]/g, function(c) {
    const r = Math.random() * 16 | 0;
    const v = c === 'x' ? r : (r & 0x3 | 0x8);
    return v.toString(16);
  });
}

// ---------------------------------------------------------------------------
// Authentication & Session Vault Manager (delegates to auth/spotify cartridge)
// ---------------------------------------------------------------------------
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

  async getAccessToken() {
    const tokens = await this.getTokens();
    return tokens ? tokens.accessToken : null;
  }

  async getTokens(forceRefresh = false) {
    if (wisp.auth && typeof wisp.auth.getTokens === 'function') {
      const tokens = await wisp.auth.getTokens({ serviceId: this.serviceId, forceRefresh: forceRefresh });
      if (tokens) return tokens;
    }
    return await this.getSession();
  }

  async login() {
    if (wisp.auth && typeof wisp.auth.login === 'function') {
      return await wisp.auth.login(this.serviceId);
    }
    return null;
  }

  async logout() {
    if (wisp.auth && typeof wisp.auth.logout === 'function') {
      return await wisp.auth.logout(this.serviceId);
    }
    if (wisp.service && typeof wisp.service.clearSession === 'function') {
      await wisp.service.clearSession(this.serviceId);
    }
  }
}

const authManager = new SpotifyAuthManager('spotify');

// ---------------------------------------------------------------------------
// Network Helpers with 401 Token Refresh Retries
// ---------------------------------------------------------------------------
async function queryGraphQL(operationName, sha256Hash, variables = {}) {
  let tokens = await authManager.getTokens();
  if (!tokens || !tokens.accessToken) {
    throw new Error('NOT_AUTHENTICATED: No Spotify tokens available');
  }

  const url = 'https://api-partner.spotify.com/pathfinder/v2/query';
  const buildHeaders = (t) => ({
    'Authorization': 'Bearer ' + t.accessToken,
    'Client-Token': t.clientToken || '',
    'Content-Type': 'application/json;charset=UTF-8',
    'Accept': 'application/json',
    'User-Agent': USER_AGENT,
    'Origin': 'https://xpui.app.spotify.com',
    'Referer': 'https://xpui.app.spotify.com/',
    'App-Platform': 'Win32_x86_64',
    'Spotify-App-Version': APP_VERSION,
    'Accept-Language': getAcceptLanguage()
  });

  const payload = {
    operationName: operationName,
    variables: variables,
    extensions: {
      persistedQuery: {
        version: 1,
        sha256Hash: sha256Hash
      }
    }
  };

  let res = await wisp.fetch(url, {
    method: 'POST',
    headers: buildHeaders(tokens),
    body: JSON.stringify(payload),
    label: operationName
  });

  if (res.status === 401) {
    console.warn('[Spotify/Metadata] 401 Unauthorized for ' + operationName + ', refreshing tokens...');
    tokens = await authManager.getTokens(true);
    if (!tokens || !tokens.accessToken) {
      throw new Error('TOKEN_REFRESH_FAILED');
    }
    res = await wisp.fetch(url, {
      method: 'POST',
      headers: buildHeaders(tokens),
      body: JSON.stringify(payload),
      label: operationName
    });
  }

  if (res.status !== 200) {
    const errText = await res.text();
    throw new Error('GraphQL ' + operationName + ' failed with status ' + res.status + ': ' + errText);
  }

  const json = await res.json();
  if (json && json.errors && json.errors.length > 0) {
    throw new Error('GraphQL ' + operationName + ' error: ' + (json.errors[0].message || JSON.stringify(json.errors[0])));
  }
  return json;
}

async function fetchSpClient(endpoint, options = {}) {
  let tokens = await authManager.getTokens();
  if (!tokens || !tokens.accessToken) {
    throw new Error('NOT_AUTHENTICATED: No Spotify tokens available');
  }

  const url = endpoint.startsWith('http') ? endpoint : ('https://spclient.wg.spotify.com' + endpoint);
  const buildHeaders = (t) => Object.assign({
    'Authorization': 'Bearer ' + t.accessToken,
    'Client-Token': t.clientToken || '',
    'Accept': 'application/json',
    'User-Agent': USER_AGENT,
    'Origin': 'https://xpui.app.spotify.com',
    'Referer': 'https://xpui.app.spotify.com/',
    'App-Platform': 'Win32_x86_64',
    'Spotify-App-Version': APP_VERSION,
    'Accept-Language': getAcceptLanguage()
  }, options.headers || {});

  let res = await wisp.fetch(url, {
    method: options.method || 'GET',
    headers: buildHeaders(tokens),
    body: options.body || null
  });

  if (res.status === 401) {
    console.warn('[Spotify/Metadata] 401 Unauthorized for ' + url + ', refreshing tokens...');
    tokens = await authManager.getTokens(true);
    if (!tokens || !tokens.accessToken) {
      throw new Error('TOKEN_REFRESH_FAILED');
    }
    res = await wisp.fetch(url, {
      method: options.method || 'GET',
      headers: buildHeaders(tokens),
      body: options.body || null
    });
  }

  return res;
}

async function fetchWebApi(endpoint, options = {}) {
  let tokens = await authManager.getTokens();
  if (!tokens || !tokens.accessToken) {
    throw new Error('NOT_AUTHENTICATED: No Spotify tokens available');
  }

  const url = endpoint.startsWith('http') ? endpoint : ('https://api.spotify.com/v1/' + endpoint.replace(/^\//, ''));
  const buildHeaders = (t) => Object.assign({
    'Authorization': 'Bearer ' + t.accessToken,
    'Accept': 'application/json',
    'Content-Type': 'application/json',
    'Accept-Language': getAcceptLanguage()
  }, options.headers || {});

  let res = await wisp.fetch(url, {
    method: options.method || 'GET',
    headers: buildHeaders(tokens),
    body: options.body || null
  });

  if (res.status === 401) {
    tokens = await authManager.getTokens(true);
    if (!tokens || !tokens.accessToken) throw new Error('TOKEN_REFRESH_FAILED');
    res = await wisp.fetch(url, {
      method: options.method || 'GET',
      headers: buildHeaders(tokens),
      body: options.body || null
    });
  }

  return res;
}

// ---------------------------------------------------------------------------
// Normalization & Extraction Helpers
// ---------------------------------------------------------------------------
function extractImageUrl(obj) {
  if (!obj) return '';
  if (typeof obj === 'string') {
    if (obj.startsWith('http')) return obj;
    if (obj.startsWith('spotify:mosaic:')) {
      const parts = obj.split(':');
      const hash = parts[2] || parts[parts.length - 1];
      return hash ? ('https://i.scdn.co/image/' + hash) : '';
    }
    if (obj.startsWith('spotify:')) {
      const parts = obj.split(':');
      return 'https://i.scdn.co/image/' + parts[parts.length - 1];
    }
    return 'https://i.scdn.co/image/' + obj;
  }
  if (obj.url) return obj.url;
  // Handle Spotify's { image: { data: { sources } } } wrapper (visualIdentityTrait images)
  if (obj.image && obj.image.data) {
    const r = extractImageUrl(obj.image.data);
    if (r) return r;
  }
  if (obj.image && obj.image.sources) {
    const r = extractImageUrl(obj.image.sources);
    if (r) return r;
  }
  // Handle Spotify's visualIdentityTrait { squareCoverImage, sixteenByNineCoverImage }
  const visualCover = obj.squareCoverImage || obj.sixteenByNineCoverImage;
  if (visualCover) {
    const r = extractImageUrl(visualCover);
    if (r) return r;
  }
  // Handle avatarImage wrapper (e.g. artist visuals.avatarImage in albums)
  if (obj.avatarImage) {
    const r = extractImageUrl(obj.avatarImage);
    if (r) return r;
  }
  // Handle visuals wrapper (e.g. artist.visuals)
  if (obj.visuals) {
    const r = extractImageUrl(obj.visuals);
    if (r) return r;
  }
  const sources = obj.sources || 
                  obj.images || 
                  (obj.avatarImage && (obj.avatarImage.sources || obj.avatarImage)) ||
                  (obj.visuals && (obj.visuals.avatarImage?.sources || obj.visuals.avatarImage || obj.visuals)) ||
                  (obj.items && (obj.items[0]?.sources || obj.items[0]?.url ? obj.items : obj.items[0])) || 
                  (obj.coverArt && (obj.coverArt.sources || obj.coverArt)) ||
                  (obj.avatar && (obj.avatar.sources || obj.avatar));
  if (Array.isArray(sources) && sources.length > 0) {
    // Pick the highest resolution source if dimensions are available
    const valid = sources.filter(s => s && (typeof s === 'string' || s.url));
    if (valid.length > 0) {
      const sorted = [...valid].sort((a, b) => {
        const wA = (typeof a === 'object' && a.width) || 0;
        const wB = (typeof b === 'object' && b.width) || 0;
        return wB - wA;
      });
      const best = sorted[0];
      if (typeof best === 'string') return best;
      if (best && best.url) return best.url;
    }
    const first = sources[0];
    if (typeof first === 'string') return first;
    if (first && first.url) return first.url;
    if (first && Array.isArray(first.sources) && first.sources.length > 0) {
      return first.sources[0].url || '';
    }
  }
  if (sources && sources.url) return sources.url;
  if (sources && Array.isArray(sources.sources) && sources.sources.length > 0) {
    return sources.sources[0].url || '';
  }
  return '';
}

function extractReleaseDate(dateObj, fallback = new Date(0).toISOString()) {
  if (!dateObj) return fallback;
  if (typeof dateObj === 'string') {
    if (dateObj.includes('T')) return dateObj;
    const d = new Date(dateObj);
    return isNaN(d.getTime()) ? fallback : d.toISOString();
  }
  if (dateObj.isoString) return dateObj.isoString;
  if (typeof dateObj.year === 'number') {
    const year = dateObj.year;
    const month = typeof dateObj.month === 'number' ? dateObj.month : 1;
    const day = typeof dateObj.day === 'number' ? dateObj.day : 1;
    const d = new Date(Date.UTC(year, month - 1, day));
    return isNaN(d.getTime()) ? fallback : d.toISOString();
  }
  return fallback;
}

function extractArtists(artistsData) {
  if (!artistsData) return [];
  const list = Array.isArray(artistsData) ? artistsData : (artistsData.items || []);
  return list.map(a => {
    const rawUri = a.uri || '';
    const id = rawUri.includes(':') ? rawUri.split(':').pop() : (a.id || '');
    return {
      id: id,
      source: 'spotify',
      name: a.name || (a.profile && a.profile.name) || 'Unknown Artist',
      thumbnail_url: extractImageUrl(
        (a.visuals && a.visuals.avatarImage) ||
        a.avatarImage ||
        a.avatar ||
        a.visuals ||
        a.images ||
        a
      )
    };
  });
}

function extractDurationSecs(t) {
  if (!t) return 0;

  // Direct itemV3 check (duration lives at itemV3.data.consumptionExperienceTrait.duration, not itemV3.duration)
  const _v3d = t.itemV3 && t.itemV3.data && t.itemV3.data.consumptionExperienceTrait && t.itemV3.data.consumptionExperienceTrait.duration;
  if (_v3d && typeof _v3d.seconds === 'number' && _v3d.seconds > 0) {
    return _v3d.seconds;
  }
  if (_v3d && typeof _v3d.totalMilliseconds === 'number' && _v3d.totalMilliseconds > 0) {
    return Math.round(_v3d.totalMilliseconds / 1000);
  }
  // Direct itemV2 check
  if (t.itemV2 && t.itemV2.data && t.itemV2.data.trackDuration && typeof t.itemV2.data.trackDuration.totalMilliseconds === 'number' && t.itemV2.data.trackDuration.totalMilliseconds > 0) {
    return Math.round(t.itemV2.data.trackDuration.totalMilliseconds / 1000);
  }

  // 1. Direct seconds from consumptionExperienceTrait (Spotify GraphQL v3/v2)
  if (t.consumptionExperienceTrait && t.consumptionExperienceTrait.duration) {
    const d = t.consumptionExperienceTrait.duration;
    if (typeof d.seconds === 'number' && d.seconds > 0) return d.seconds;
    if (typeof d.totalMilliseconds === 'number' && d.totalMilliseconds > 0) {
      return Math.round(d.totalMilliseconds / 1000);
    }
  }

  // 2. Direct seconds field in duration object
  if (t.duration && typeof t.duration.seconds === 'number' && t.duration.seconds > 0) {
    return t.duration.seconds;
  }

  // 3. Milliseconds from trackDuration / duration object
  if (t.trackDuration) {
    if (typeof t.trackDuration.totalMilliseconds === 'number' && t.trackDuration.totalMilliseconds > 0) {
      return Math.round(t.trackDuration.totalMilliseconds / 1000);
    }
    if (typeof t.trackDuration.seconds === 'number' && t.trackDuration.seconds > 0) {
      return t.trackDuration.seconds;
    }
    if (typeof t.trackDuration === 'number' && t.trackDuration > 0) {
      return t.trackDuration > 10000 ? Math.round(t.trackDuration / 1000) : t.trackDuration;
    }
  }
  if (t.duration && typeof t.duration.totalMilliseconds === 'number' && t.duration.totalMilliseconds > 0) {
    return Math.round(t.duration.totalMilliseconds / 1000);
  }

  // 4. Milliseconds from duration_ms / durationMs
  if (typeof t.duration_ms === 'number' && t.duration_ms > 0) {
    return Math.round(t.duration_ms / 1000);
  }
  if (typeof t.durationMs === 'number' && t.durationMs > 0) {
    return Math.round(t.durationMs / 1000);
  }
  if (typeof t.totalMilliseconds === 'number' && t.totalMilliseconds > 0) {
    return Math.round(t.totalMilliseconds / 1000);
  }

  // 5. Primitive duration (could be seconds if < 10000, or ms if >= 10000)
  if (typeof t.duration === 'number' && t.duration > 0) {
    return t.duration > 10000 ? Math.round(t.duration / 1000) : t.duration;
  }

  // 6. Check inner wrappers: data, track, itemV3, itemV2
  if (t.data) {
    const s = extractDurationSecs(t.data);
    if (s > 0) return s;
  }
  if (t.track && typeof t.track === 'object') {
    const s = extractDurationSecs(t.track);
    if (s > 0) return s;
  }
  if (t.itemV3) {
    const s = extractDurationSecs(t.itemV3);
    if (s > 0) return s;
  }
  if (t.itemV2) {
    const s = extractDurationSecs(t.itemV2);
    if (s > 0) return s;
  }

  return 0;
}

function extractDurationMs(t) {
  return extractDurationSecs(t) * 1000;
}

function trackToGeneric(track, albumLookup = null, defaultArtist = null) {
  if (!track) return null;
  const rawUri = track.uri ||
                 track._uri ||
                 (track.track && (track.track.uri || track.track._uri)) ||
                 (track.data && (track.data.uri || track.data._uri)) ||
                 '';
  const id = rawUri.includes(':')
    ? rawUri.split(':').pop()
    : (track.id ||
       track._id ||
       (track.track && (track.track.id || track.track._id)) ||
       (track.data && (track.data.id || track.data._id)) ||
       '');
  let artists = extractArtists(track.artists);
  if ((!artists || artists.length === 0) && defaultArtist) {
    artists = [{
      id: defaultArtist.id || '',
      source: 'spotify',
      name: defaultArtist.name || '',
      thumbnail_url: defaultArtist.thumbnail_url || ''
    }];
  }

  const isExplicit = !!(
    (track.explicit === true) ||
    (track.contentRating && track.contentRating.label === 'EXPLICIT') ||
    (track.consumptionExperienceTrait && Array.isArray(track.consumptionExperienceTrait.contentRatings) &&
     track.consumptionExperienceTrait.contentRatings.some(r => r === 'CONTENT_RATING_EXPLICIT' || r === 'EXPLICIT')) ||
    (Array.isArray(track.attributes) && track.attributes.includes('EXPLICIT'))
  );
  const durationSecs = extractDurationSecs(track);

  let album = null;
  const albumData = track.albumOfTrack || track.album;
  if (albumData) {
    const albumUri = albumData.uri || albumData._uri || (albumData.id ? ('spotify:album:' + albumData.id) : '');
    const albumId = albumUri.includes(':') ? albumUri.split(':').pop() : (albumData.id || albumData._id || '');

    let matchedAlbum = null;
    if (albumLookup) {
      matchedAlbum = (albumUri && albumLookup.get(albumUri)) || (albumId && albumLookup.get(albumId));
    }

    if (matchedAlbum) {
      album = {
        id: matchedAlbum.id || albumId,
        source: 'spotify',
        title: matchedAlbum.title || matchedAlbum.name || '',
        thumbnail_url: extractImageUrl(albumData.coverArt || albumData.images) || matchedAlbum.thumbnail_url || '',
        artists: (matchedAlbum.artists && matchedAlbum.artists.length > 0) ? matchedAlbum.artists : (artists || []),
        label: matchedAlbum.label || '',
        release_date: matchedAlbum.release_date || extractReleaseDate(albumData.date)
      };
    } else {
      let albumArtists = extractArtists(albumData.artists);
      if ((!albumArtists || albumArtists.length === 0) && artists && artists.length > 0) {
        albumArtists = artists;
      }
      album = {
        id: albumId,
        source: 'spotify',
        title: albumData.name || '',
        thumbnail_url: extractImageUrl(albumData.coverArt || albumData.images),
        artists: albumArtists || [],
        label: albumData.label || '',
        release_date: extractReleaseDate(albumData.date)
      };
    }
  }

  return {
    id: id,
    source: 'spotify',
    title: track.name || '',
    artists: artists,
    thumbnail_url: extractImageUrl(track.coverArt || track.images || (album && album.thumbnail_url)) ||
                   extractImageUrl(track.visualIdentityTrait) || '',
    explicit: isExplicit,
    album: album,
    duration_secs: durationSecs
  };
}

function normalizeAlbumType(rawType) {
  const t = String(rawType || '').trim().toUpperCase();
  if (t === 'SINGLE') return 'single';
  if (t === 'EP') return 'ep';
  if (t === 'COMPILATION') return 'compilation';
  if (t === 'ALBUM') return 'album';
  return 'album';
}

function extractReleaseDatePrecision(dateObj) {
  if (!dateObj || typeof dateObj !== 'object') return null;
  const p = String(dateObj.precision || '').trim().toLowerCase();
  if (p === 'day' || p === 'month' || p === 'year') return p;
  return null;
}

function extractAlbumCopyrights(album) {
  const items = album && album.copyright && Array.isArray(album.copyright.items)
    ? album.copyright.items
    : [];
  const seen = new Set();
  const out = [];
  for (let i = 0; i < items.length; i++) {
    const entry = items[i];
    if (!entry) continue;
    let text = String(entry.text || '').trim();
    if (!text) continue;
    const type = String(entry.type || '').trim().toUpperCase();
    if (type === 'C' && !/^(©|\(c\))/i.test(text)) {
      text = '© ' + text;
    } else if (type === 'P' && !/^(℗|\(p\))/i.test(text)) {
      text = '℗ ' + text;
    }
    const key = text.toLowerCase();
    if (!seen.has(key)) {
      seen.add(key);
      out.push(text);
    }
  }
  return out;
}

function fullAlbumToGeneric(data, offset = 0, limit = 50) {
  const album = data.albumUnion || data.album || (data.data && data.data.albumUnion) || data;
  const albumUri = album.uri || '';
  const albumId = albumUri.includes(':') ? albumUri.split(':').pop() : (album.id || '');
  const artists = extractArtists(album.artists);
  const coverUrl = extractImageUrl(album.coverArt || album.images);

  const tracksData = album.tracksV2 || album.tracks;
  const hasTracks = !!(tracksData && (tracksData.items || Array.isArray(tracksData)));
  const trackItems = hasTracks ? (tracksData.items || (Array.isArray(tracksData) ? tracksData : [])) : [];
  const songs = hasTracks ? trackItems.map(item => {
    let durationSecs = 0;
    const _albV3dur = item.itemV3 && item.itemV3.data && item.itemV3.data.consumptionExperienceTrait && item.itemV3.data.consumptionExperienceTrait.duration;
    if (_albV3dur && typeof _albV3dur.seconds === 'number' && _albV3dur.seconds > 0) {
      durationSecs = _albV3dur.seconds;
    } else if (item.itemV3 && item.itemV3.duration && typeof item.itemV3.duration.seconds === 'number' && item.itemV3.duration.seconds > 0) {
      durationSecs = item.itemV3.duration.seconds;
    } else if (item.itemV2 && item.itemV2.data && item.itemV2.data.trackDuration && typeof item.itemV2.data.trackDuration.totalMilliseconds === 'number' && item.itemV2.data.trackDuration.totalMilliseconds > 0) {
      durationSecs = Math.round(item.itemV2.data.trackDuration.totalMilliseconds / 1000);
    } else {
      durationSecs = extractDurationSecs(item);
    }

    const t = (item.track && item.track.data) || item.track || (item.itemV2 && item.itemV2.data) || item.data || item;
    const song = trackToGeneric(t);
    if (song) {
      if (durationSecs > 0) {
        song.duration_secs = durationSecs;
      }
      if (!song.album) {
        song.album = {
          id: albumId,
          source: 'spotify',
          title: album.name || '',
          thumbnail_url: coverUrl,
          artists: artists,
          label: album.label || '',
          release_date: extractReleaseDate(album.date)
        };
      }
      song.thumbnail_url = coverUrl;
    }
    return song;
  }).filter(Boolean) : null;

  const totalCount = (tracksData && (tracksData.totalCount || tracksData.total)) || (songs ? songs.length : (album.totalTracks || album.total || 0));
  const hasMore = (offset + limit) < totalCount;

  return {
    id: albumId,
    source: 'spotify',
    title: album.name || '',
    thumbnail_url: coverUrl,
    artists: artists,
    label: album.label || '',
    release_date: extractReleaseDate(album.date),
    release_date_precision: extractReleaseDatePrecision(album.date),
    copyrights: extractAlbumCopyrights(album),
    album_type: normalizeAlbumType(album.type),
    explicit: false,
    songs: songs,
    duration_secs: songs ? songs.reduce((acc, s) => acc + (s.duration_secs || 0), 0) : (album.durationSecs || 0),
    total: totalCount,
    has_more: hasMore
  };
}

// ---------------------------------------------------------------------------
// Shared playlist-item extractor (used by both fetchPlaylist and
// fetchPlaylistContents response parsers so the logic lives in one place).
// ---------------------------------------------------------------------------
function extractPlaylistItems(contents, offset) {
  const songs = [];
  let trackNum = offset;

  for (let i = 0; i < contents.length; i++) {
    const item = contents[i];
    const sourceData = (item.itemV3 && item.itemV3.data) ||
                       (item.itemV2 && item.itemV2.data) ||
                       (item.track && item.track.data) ||
                       item.track ||
                       item.data ||
                       item;
    if (!sourceData) continue;

    trackNum++;
    const trackUri = sourceData.uri ||
                     sourceData._uri ||
                     (item.track && (item.track.uri || item.track._uri)) ||
                     (item.itemV2 && item.itemV2.data && (item.itemV2.data.uri || item.itemV2.data._uri)) ||
                     (item.itemV3 && item.itemV3.data && (item.itemV3.data.uri || item.itemV3.data._uri)) ||
                     item.uri ||
                     item._uri ||
                     '';
    const trackId = trackUri.includes(':')
      ? trackUri.split(':').pop()
      : (sourceData.id ||
         sourceData._id ||
         (item.track && (item.track.id || item.track._id)) ||
         item.id ||
         item._id ||
         '');

    const identity = sourceData.identityTrait;
    const title = (identity && identity.name) || sourceData.name || 'Unknown Track';

    let artists = [];
    if (identity && identity.contributors && identity.contributors.items) {
      artists = identity.contributors.items.map(c => {
        const cUri = c.uri || '';
        return {
          id: cUri.includes(':') ? cUri.split(':').pop() : (c.id || ''),
          source: 'spotify',
          name: c.name || '',
          thumbnail_url: ''
        };
      });
    } else {
      artists = extractArtists(sourceData.artists);
    }

    const albumData = (item.itemV2 && item.itemV2.data && item.itemV2.data.albumOfTrack) ||
                      sourceData.albumOfTrack ||
                      sourceData.album;
    let album = null;
    if (albumData) {
      const aUri = albumData.uri || '';
      album = {
        id: aUri.includes(':') ? aUri.split(':').pop() : (albumData.id || ''),
        source: 'spotify',
        title: albumData.name || '',
        thumbnail_url: extractImageUrl(albumData.coverArt || albumData.images),
        artists: extractArtists(albumData.artists),
        label: albumData.label || '',
        release_date: extractReleaseDate(albumData.date || null)
      };
    } else if (identity && identity.contentHierarchyParent) {
      const parent = identity.contentHierarchyParent;
      const pUri = parent.uri || '';
      const pId = pUri.includes(':') ? pUri.split(':').pop() : (parent.id || '');
      const pName = (parent.identityTrait && parent.identityTrait.name) || parent.name || '';
      const pDate = (parent.publishingMetadataTrait && parent.publishingMetadataTrait.firstPublishedAt && parent.publishingMetadataTrait.firstPublishedAt.isoString) || null;
      album = {
        id: pId,
        source: 'spotify',
        title: pName,
        thumbnail_url: extractImageUrl(sourceData.coverArt || sourceData.visualIdentityTrait) || '',
        artists: artists,
        label: '',
        release_date: extractReleaseDate(pDate)
      };
    }

    let durationSecs = 0;
    const _plV3dur = item.itemV3 && item.itemV3.data && item.itemV3.data.consumptionExperienceTrait && item.itemV3.data.consumptionExperienceTrait.duration;
    if (_plV3dur && typeof _plV3dur.seconds === 'number' && _plV3dur.seconds > 0) {
      durationSecs = _plV3dur.seconds;
    } else if (item.itemV3 && item.itemV3.duration && typeof item.itemV3.duration.seconds === 'number' && item.itemV3.duration.seconds > 0) {
      durationSecs = item.itemV3.duration.seconds;
    } else if (item.itemV2 && item.itemV2.data && item.itemV2.data.trackDuration && typeof item.itemV2.data.trackDuration.totalMilliseconds === 'number' && item.itemV2.data.trackDuration.totalMilliseconds > 0) {
      durationSecs = Math.round(item.itemV2.data.trackDuration.totalMilliseconds / 1000);
    } else {
      durationSecs = extractDurationSecs(item) || extractDurationSecs(sourceData);
    }

    const addedAtStr = (item.addedAt && item.addedAt.isoString) || item.added_at || new Date().toISOString();
    const trackThumbnail =
      extractImageUrl(sourceData.coverArt || sourceData.images || (identity && identity.coverArt)) ||
      extractImageUrl(sourceData.visualIdentityTrait) ||
      (album && album.thumbnail_url) || '';

    const isExplicit = !!(
      (sourceData.explicit === true) ||
      (item.explicit === true) ||
      (sourceData.contentRating && sourceData.contentRating.label === 'EXPLICIT') ||
      (item.itemV2 && item.itemV2.data && item.itemV2.data.contentRating && item.itemV2.data.contentRating.label === 'EXPLICIT') ||
      (item.track && item.track.contentRating && item.track.contentRating.label === 'EXPLICIT') ||
      (sourceData.consumptionExperienceTrait && Array.isArray(sourceData.consumptionExperienceTrait.contentRatings) &&
       sourceData.consumptionExperienceTrait.contentRatings.some(r => r === 'CONTENT_RATING_EXPLICIT' || r === 'EXPLICIT')) ||
      (item.itemV3 && item.itemV3.data && item.itemV3.data.consumptionExperienceTrait &&
       Array.isArray(item.itemV3.data.consumptionExperienceTrait.contentRatings) &&
       item.itemV3.data.consumptionExperienceTrait.contentRatings.some(r => r === 'CONTENT_RATING_EXPLICIT' || r === 'EXPLICIT')) ||
      (Array.isArray(item.attributes) && item.attributes.includes('EXPLICIT'))
    );

    songs.push({
      id: trackId,
      uid: item.uid || (item.itemV2 && item.itemV2.uid) || (item.itemV3 && item.itemV3.uid) || ('item_' + trackNum),
      source: 'spotify',
      title: title,
      artists: artists,
      thumbnail_url: trackThumbnail,
      explicit: isExplicit,
      album: album,
      duration_secs: durationSecs,
      added_at: addedAtStr,
      track_number: trackNum
    });
  }

  return songs;
}

function fullPlaylistToGeneric(data, offset = 0, limit = 50) {
  let pl = (data.data && data.data.playlistV2) || data.playlistV2 || (data.data && data.data.playlist) || data;
  const uri = pl.uri || '';
  const id = uri.includes(':') ? uri.split(':').pop() : (pl.id || '');
  const coverUrl = extractImageUrl(pl.images || pl.coverArt);

  const owner = pl.ownerV2 || pl.owner || {};
  const ownerData = owner.data || owner;
  const ownerAvatar = ownerData.avatar ||
                      ownerData.images ||
                      (ownerData.visualIdentity && ownerData.visualIdentity.image) ||
                      owner.avatar ||
                      owner.images;
  const author = {
    id: ownerData.username || ownerData.id || owner.username || owner.id || _cleanSpotifyId(ownerData.uri || owner.uri) || '',
    source: 'spotify',
    display_name: ownerData.name || ownerData.displayName || owner.name || owner.displayName || 'Spotify User',
    avatar_url: extractImageUrl(ownerAvatar)
  };

  const hasContent = !!((pl.content && pl.content.items) || (pl.tracks && pl.tracks.items));
  const contents = (pl.content && pl.content.items) || (pl.tracks && pl.tracks.items) || [];
  const songs = hasContent ? extractPlaylistItems(contents, offset) : null;

  const totalCount = (pl.content && pl.content.totalCount) || (pl.tracks && pl.tracks.total) || (songs ? songs.length : (pl.total || 0));
  const hasMore = (offset + limit) < totalCount;
  const isPublic = typeof pl.basePermission === 'string'
    ? pl.basePermission.toUpperCase() !== 'BLOCKED'
    : (typeof pl.public === 'boolean' ? pl.public : undefined);
  const rawMembers = (pl.members && Array.isArray(pl.members.items)) ? pl.members.items : [];
  const collaborators = [];
  for (let i = 0; i < rawMembers.length; i++) {
    const member = rawMembers[i];
    const uData = (member && member.user && member.user.data) || (member && member.data) || null;
    if (!uData) continue;
    const mId = uData.username || uData.id || _cleanSpotifyId(uData.uri) || '';
    if (!mId) continue;
    collaborators.push({
      id: mId,
      source: 'spotify',
      display_name: uData.name || uData.displayName || mId,
      avatar_url: extractImageUrl(uData.avatar || uData.images)
    });
  }

  const out = {
    id: id,
    source: 'spotify',
    title: pl.name || '',
    description: pl.description || (pl.details && pl.details.description) || '',
    thumbnail_url: coverUrl,
    author: author,
    songs: songs,
    duration_secs: songs ? songs.reduce((acc, s) => acc + (s.duration_secs || 0), 0) : (pl.durationSecs || 0),
    total: totalCount,
    has_more: hasMore,
    is_pinned: !!(data.pinned || (data.item && data.item.pinned))
  };
  if (typeof isPublic === 'boolean') out.is_public = isPublic;
  if (collaborators.length > 0) out.collaborators = collaborators;
  return out;
}

async function fullArtistToGeneric(data) {
  const artist = (data.data && data.data.artistUnion) || data.artistUnion || data;
  const uri = artist.uri || '';
  const id = uri.includes(':') ? uri.split(':').pop() : (artist.id || '');
  const artistName = (artist.profile && artist.profile.name) || artist.name || '';
  const avatarUrl = extractImageUrl(artist.visuals && artist.visuals.avatarImage);
  const defaultArtist = {
    id: id,
    source: 'spotify',
    name: artistName,
    thumbnail_url: avatarUrl
  };

  const discography = artist.discography || {};
  const relatedContent = artist.relatedContent || {};
  const albumLookup = new Map();

  function registerAlbum(item) {
    if (!item) return;
    const a = (item.releases && item.releases.items && item.releases.items[0]) || item;
    const aUri = a.uri || (a.id ? ('spotify:album:' + a.id) : '');
    const aId = aUri.includes(':') ? aUri.split(':').pop() : (a.id || '');
    if (!aId) return;

    let albArtists = extractArtists(a.artists);
    if (!albArtists || albArtists.length === 0) {
      albArtists = [defaultArtist];
    }

    const albumObj = {
      id: aId,
      source: 'spotify',
      title: a.name || '',
      thumbnail_url: extractImageUrl(a.coverArt || a.images),
      artists: albArtists,
      label: a.label || '',
      release_date: extractReleaseDate(a.date)
    };

    albumLookup.set(aId, albumObj);
    if (aUri) albumLookup.set(aUri, albumObj);
  }

  const collections = [
    discography.popularReleasesAlbums && discography.popularReleasesAlbums.items,
    discography.albums && discography.albums.items,
    discography.singles && discography.singles.items,
    discography.compilations && discography.compilations.items,
    discography.latest ? [discography.latest] : null,
    relatedContent.appearsOn && relatedContent.appearsOn.items
  ];

  for (const col of collections) {
    if (Array.isArray(col)) {
      for (const item of col) {
        registerAlbum(item);
      }
    }
  }

  const topTracks = (discography.topTracks && discography.topTracks.items) || [];
  const topSongs = topTracks.map(item => {
    const t = item.track || item;
    return trackToGeneric(t, albumLookup, defaultArtist);
  }).filter(Boolean);

  // If any top songs are still missing album title, fetch the missing album(s)
  const missingAlbumPromises = [];
  const missingAlbumIds = new Set();
  for (const song of topSongs) {
    if (song.album && (!song.album.title || song.album.title.trim() === '')) {
      if (song.album.id && !missingAlbumIds.has(song.album.id)) {
        missingAlbumIds.add(song.album.id);
        missingAlbumPromises.push(
          getAlbum(song.album.id).catch(() => null)
        );
      }
    }
  }

  if (missingAlbumPromises.length > 0) {
    const fetchedAlbums = await Promise.all(missingAlbumPromises);
    for (const fetched of fetchedAlbums) {
      if (fetched && fetched.id) {
        for (const song of topSongs) {
          if (song.album && song.album.id === fetched.id) {
            song.album = {
              id: fetched.id,
              source: 'spotify',
              title: fetched.title,
              thumbnail_url: song.album.thumbnail_url || fetched.thumbnail_url,
              artists: (fetched.artists && fetched.artists.length > 0) ? fetched.artists : [defaultArtist],
              label: fetched.label || song.album.label || '',
              release_date: fetched.release_date || song.album.release_date
            };
          }
        }
      }
    }
  }

  function mapReleaseCard(item, fallbackType) {
    const a = (item && item.releases && item.releases.items && item.releases.items[0]) || item;
    if (!a) return null;
    const aUri = a.uri || '';
    const aId = aUri.includes(':') ? aUri.split(':').pop() : (a.id || '');
    if (!aId) return null;
    let albArtists = extractArtists(a.artists);
    if (!albArtists || albArtists.length === 0) {
      albArtists = [defaultArtist];
    }
    return {
      id: aId,
      source: 'spotify',
      title: a.name || '',
      thumbnail_url: extractImageUrl(a.coverArt || a.images),
      artists: albArtists,
      label: a.label || '',
      release_date: extractReleaseDate(a.date),
      album_type: normalizeAlbumType(a.type || fallbackType)
    };
  }

  const headerImageUrl = extractImageUrl(
    (artist.headerImage && artist.headerImage.data) ||
    artist.headerImage ||
    (artist.visuals && artist.visuals.headerImage)
  ) || null;

  const galleryItems = (artist.visuals && artist.visuals.gallery && Array.isArray(artist.visuals.gallery.items))
    ? artist.visuals.gallery.items
    : [];
  const galleryImages = galleryItems
    .map(it => extractImageUrl(it))
    .filter(Boolean);

  const albumItems = (discography.albums && discography.albums.items) || [];
  const albums = albumItems.map(it => mapReleaseCard(it, 'ALBUM')).filter(Boolean);

  const singleItems = (discography.singles && discography.singles.items) || [];
  const singles = singleItems.map(it => mapReleaseCard(it, 'SINGLE')).filter(Boolean);

  const compilationItems = (discography.compilations && discography.compilations.items) || [];
  const compilations = compilationItems.map(it => mapReleaseCard(it, 'COMPILATION')).filter(Boolean);

  const appearsOnItems = (relatedContent.appearsOn && relatedContent.appearsOn.items) || [];
  const appearsOn = appearsOnItems.map(it => mapReleaseCard(it, 'ALBUM')).filter(Boolean);

  const featuringItems = (relatedContent.featuringV2 && relatedContent.featuringV2.items) || [];
  const featuring = featuringItems.map(item => {
    const d = (item && item.data) || item;
    if (!d || (d.__typename && d.__typename !== 'Playlist' && d.__typename !== 'PlaylistResponseWrapper')) {
      return null;
    }
    const pUri = d.uri || '';
    const pId = pUri.includes(':') ? pUri.split(':').pop() : (d.id || '');
    if (!pId || isSpotifyDjUri(pUri || pId)) return null;
    const owner = d.ownerV2 && d.ownerV2.data ? d.ownerV2.data : (d.ownerV2 || null);
    return {
      id: pId,
      source: 'spotify',
      title: d.name || '',
      description: d.description || '',
      thumbnail_url: extractImageUrl(d.images || d.coverArt),
      owner: owner ? {
        id: owner.username || owner.id || '',
        source: 'spotify',
        display_name: owner.name || owner.displayName || 'Spotify',
        avatar_url: ''
      } : null
    };
  }).filter(Boolean);

  const followers = (artist.stats && artist.stats.followers) || 0;
  const monthlyListeners = (artist.stats && artist.stats.monthlyListeners) || null;
  const biography = (artist.profile && artist.profile.biography && artist.profile.biography.text) || '';

  return {
    id: id,
    source: 'spotify',
    name: artistName,
    description: biography,
    thumbnail_url: avatarUrl,
    header_image_url: headerImageUrl,
    gallery_images: galleryImages,
    followers: followers,
    monthly_listeners: monthlyListeners,
    top_songs: topSongs,
    albums: albums,
    singles: singles,
    compilations: compilations,
    featuring: featuring,
    appears_on: appearsOn
  };
}

function simplifiedAlbumToGeneric(data) {
  const cleanId = data.uri ? data.uri.split(':').pop() : (data.id || '');
  const artists = (data.artists && data.artists.items) || [];
  const artistNames = artists.map(a => a.profile && a.profile.name || a.name || '').filter(Boolean);
  return {
    id: cleanId,
    source: 'spotify',
    title: data.name || '',
    artist: artistNames.join(', '),
    artists: artists.map(a => ({
      id: a.uri ? a.uri.split(':').pop() : (a.id || ''),
      source: 'spotify',
      name: a.profile && a.profile.name || a.name || '',
      thumbnail_url: ''
    })),
    thumbnail_url: extractImageUrl(data.coverArt),
    label: data.label || '',
    release_date: extractReleaseDate(data.date),
    total_tracks: (data.tracks && data.tracks.totalCount) || 0,
    type: data.type || 'album',
    is_pinned: false
  };
}

function simplifiedArtistToGeneric(data) {
  const cleanId = data.uri ? data.uri.split(':').pop() : (data.id || '');
  const profile = data.profile || {};
  return {
    id: cleanId,
    source: 'spotify',
    name: profile.name || data.name || '',
    thumbnail_url: extractImageUrl(data.visuals),
    is_pinned: false
  };
}

// ---------------------------------------------------------------------------
// Exported Cartridge Interface
// ---------------------------------------------------------------------------

const HASH_GET_TRACK = 'e7b1bf4e95cb3d733d48b442f93006e9712fd504e8b88d7a82e6e3bac9306a6b';

async function _fetchTrackViaGraphQL(cleanId) {
  const data = await queryGraphQL('getTrack', HASH_GET_TRACK, {
    uri: 'spotify:track:' + cleanId
  });
  const t = data && data.data && data.data.trackUnion;
  if (!t || !t.name) return null;
  const albumData = t.albumOfTrack || null;
  const sources = (albumData && albumData.coverArt && Array.isArray(albumData.coverArt.sources))
    ? albumData.coverArt.sources
    : [];
  let bestCover = '';
  let bestWidth = -1;
  for (let i = 0; i < sources.length; i++) {
    const s = sources[i];
    if (!s || !s.url) continue;
    const w = Number(s.width) || 0;
    if (w >= bestWidth) {
      bestWidth = w;
      bestCover = s.url;
    }
  }
  const artistItems = (t.artists && Array.isArray(t.artists.items))
    ? t.artists.items
    : ((t.firstArtist && Array.isArray(t.firstArtist.items)) ? t.firstArtist.items : []);
  const artists = artistItems
    .map(a => {
      if (!a) return null;
      const uri = a.uri || '';
      const name = (a.profile && a.profile.name) || a.name || '';
      if (!name) return null;
      return {
        id: uri ? _cleanSpotifyId(uri) : '',
        name: name,
        source: 'spotify',
        thumbnail_url: ''
      };
    })
    .filter(Boolean);
  const albumId = albumData && albumData.uri ? _cleanSpotifyId(albumData.uri) : '';
  const album = albumData ? {
    id: albumId,
    title: albumData.name || '',
    source: 'spotify',
    thumbnail_url: bestCover,
    artists: artists,
    label: '',
    release_date: new Date(0).toISOString()
  } : null;
  const durationMs = (t.duration && Number(t.duration.totalMilliseconds)) || 0;
  return {
    id: t.uri ? _cleanSpotifyId(t.uri) : cleanId,
    source: 'spotify',
    title: t.name,
    artists: artists,
    thumbnail_url: bestCover,
    explicit: !!(t.contentRating && t.contentRating.label === 'EXPLICIT'),
    album: album,
    duration_secs: Math.round(durationMs / 1000)
  };
}

async function getTrack(trackId) {
  const cleanId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
  const hexGid = spotifyIdToHexGid(cleanId);
  const endpoint = 'https://spclient.wg.spotify.com/metadata/4/track/' + hexGid + '?market=' + encodeURIComponent(getEffectiveMarket() || 'from_token');

  const res = await fetchSpClient(endpoint);
  if (res.status !== 200) {
    try {
      const gqlFallback = await _fetchTrackViaGraphQL(cleanId);
      if (gqlFallback) return gqlFallback;
    } catch (_) {}
    throw new Error('getTrack failed: ' + res.status);
  }

  const response = await res.json();
  const trackGid = response.gid || cleanId;
  const standardId = hexGidToSpotifyId(trackGid);

  const albumMap = response.album;
  const dateMap = albumMap ? (albumMap.release_date || albumMap.date) : null;
  let releaseDate = new Date(0).toISOString();
  if (dateMap && dateMap.year) {
    releaseDate = new Date(dateMap.year, (dateMap.month || 1) - 1, dateMap.day || 1).toISOString();
  }

  function pickCoverFileId(coverGroup) {
    const images = coverGroup && Array.isArray(coverGroup.image) ? coverGroup.image : null;
    if (!images || images.length === 0) return '';
    const large = images.find(img => img && img.size === 'LARGE' && img.file_id);
    if (large) return large.file_id;
    const def = images.find(img => img && img.size === 'DEFAULT' && img.file_id);
    if (def) return def.file_id;
    const first = images.find(img => img && img.file_id);
    return first ? first.file_id : '';
  }

  let coverFileId = pickCoverFileId(response.cover_group);
  if (!coverFileId && albumMap) {
    coverFileId = pickCoverFileId(albumMap.cover_group);
    if (!coverFileId && Array.isArray(albumMap.cover)) {
      coverFileId = pickCoverFileId({ image: albumMap.cover });
    }
  }
  if (!coverFileId && Array.isArray(response.alternative)) {
    for (let i = 0; i < response.alternative.length && !coverFileId; i++) {
      const alt = response.alternative[i];
      if (!alt) continue;
      coverFileId = pickCoverFileId(alt.cover_group);
      if (!coverFileId && alt.album) {
        coverFileId = pickCoverFileId(alt.album.cover_group);
        if (!coverFileId && Array.isArray(alt.album.cover)) {
          coverFileId = pickCoverFileId({ image: alt.album.cover });
        }
      }
    }
  }
  let trackCoverUrl = coverFileId ? ('https://i.scdn.co/image/' + coverFileId) : '';

  const artists = (response.artist || []).map(a => ({
    id: hexGidToSpotifyId(a.gid || ''),
    name: a.name || '',
    source: 'spotify',
    thumbnail_url: ''
  }));

  let album = null;
  if (albumMap) {
    const aCoverFileId = pickCoverFileId(albumMap.cover_group) ||
      (Array.isArray(albumMap.cover) ? pickCoverFileId({ image: albumMap.cover }) : '');
    album = {
      id: hexGidToSpotifyId(albumMap.gid || ''),
      title: albumMap.name || '',
      source: 'spotify',
      thumbnail_url: aCoverFileId ? ('https://i.scdn.co/image/' + aCoverFileId) : trackCoverUrl,
      artists: (albumMap.artist || []).map(a => ({
        id: hexGidToSpotifyId(a.gid || ''),
        name: a.name || '',
        source: 'spotify',
        thumbnail_url: ''
      })),
      label: albumMap.label || '',
      release_date: releaseDate
    };
  }

  let resolvedThumb = trackCoverUrl || (album && album.thumbnail_url) || '';
  if (!resolvedThumb) {
    try {
      const gqlTrack = await _fetchTrackViaGraphQL(cleanId);
      if (gqlTrack && gqlTrack.thumbnail_url) {
        resolvedThumb = gqlTrack.thumbnail_url;
        if (album && !album.thumbnail_url) {
          album.thumbnail_url = resolvedThumb;
        }
      }
    } catch (_) {}
  }

  const durationSecs = extractDurationSecs(response);
  return {
    id: standardId,
    source: 'spotify',
    title: response.name || '',
    artists: artists,
    thumbnail_url: resolvedThumb,
    explicit: !!response.explicit,
    album: album,
    duration_secs: durationSecs
  };
}

async function getTracks(trackIds) {
  if (!Array.isArray(trackIds) || trackIds.length === 0) return [];
  const seen = new Set();
  const cleanIds = [];
  for (let i = 0; i < trackIds.length; i++) {
    const raw = String(trackIds[i] || '').trim();
    if (!raw) continue;
    const clean = raw.includes(':') ? raw.split(':').pop() : raw;
    if (clean && !seen.has(clean)) {
      seen.add(clean);
      cleanIds.push(clean);
    }
  }
  if (cleanIds.length === 0) return [];

  const results = [];
  const chunkSize = 8;

  for (let i = 0; i < cleanIds.length; i += chunkSize) {
    const chunk = cleanIds.slice(i, i + chunkSize);
    const hydrated = await Promise.all(
      chunk.map(async (id) => {
        try {
          return await getTrack(id);
        } catch (e) {
          console.warn('[Spotify/Metadata] getTracks item failed for ' + id + ': ' + e);
          return null;
        }
      })
    );
    for (let j = 0; j < hydrated.length; j++) {
      if (hydrated[j]) results.push(hydrated[j]);
    }
  }
  return results;
}

async function getAlbum(albumId, options = {}) {
  const cleanId = albumId.includes(':') ? albumId.split(':').pop() : albumId;
  const offset = options.offset || 0;
  const limit = options.limit || 50;

  const data = await queryGraphQL(
    'getAlbum',
    'b9bfabef66ed756e5e13f68a942deb60bd4125ec1f1be8cc42769dc0259b4b10',
    {
      uri: 'spotify:album:' + cleanId,
      locale: getSpotifyLocale(),
      offset: offset,
      limit: limit
    }
  );

  return fullAlbumToGeneric(data, offset, limit);
}

async function getMoreAlbumTracks(albumId, options = {}) {
  const album = await getAlbum(albumId, options);
  return album.songs || [];
}

async function getPlaylist(playlistId, options = {}) {
  const cleanId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const offset = options.offset || 0;
  const limit = options.limit || 200;

  // fetchPlaylist only reliably returns ~82 tracks. For paginated requests
  // (offset > 0) we use fetchPlaylistContents which supports proper offsets.
  if (offset > 0) {
    const data = await queryGraphQL(
      'fetchPlaylistContents',
      '243c0ba2736f16da721e3a227004bbcdb8df6c846f198bd478172e00aa1faf42',
      { uri: 'spotify:playlist:' + cleanId, offset: offset, limit: limit }
    );
    const pl = (data.data && data.data.playlistV2) || data.playlistV2 || data;
    const contents = (pl.content && pl.content.items) || [];
    const totalCount = (pl.content && pl.content.totalCount) || 0;
    const songs = extractPlaylistItems(contents, offset);
    return {
      id: cleanId,
      source: 'spotify',
      title: '',
      description: '',
      thumbnail_url: '',
      author: { id: '', source: 'spotify', display_name: '', avatar_url: '' },
      songs: songs,
      duration_secs: songs.reduce((acc, s) => acc + (s.duration_secs || 0), 0),
      total: totalCount,
      has_more: (offset + limit) < totalCount
    };
  }

  const data = await queryGraphQL(
    'fetchPlaylist',
    '346811f856fb0b7e4f6c59f8ebea78dd081c6e2fb01b77c954b26259d5fc6763',
    {
      uri: 'spotify:playlist:' + cleanId,
      offset: 0,
      limit: limit,
      enableWatchFeedEntrypoint: true
    }
  );

  return fullPlaylistToGeneric(data, offset, limit);
}

async function getMorePlaylistTracks(playlistId, options = {}) {
  const cleanId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const offset = options.offset || 0;
  const limit = options.limit || 50;

  const data = await queryGraphQL(
    'fetchPlaylistContents',
    '243c0ba2736f16da721e3a227004bbcdb8df6c846f198bd478172e00aa1faf42',
    { uri: 'spotify:playlist:' + cleanId, offset: offset, limit: limit }
  );

  const pl = (data.data && data.data.playlistV2) || data.playlistV2 || data;
  const contents = (pl.content && pl.content.items) || [];
  return extractPlaylistItems(contents, offset);
}

async function getArtist(artistId) {
  const cleanId = artistId.includes(':') ? artistId.split(':').pop() : artistId;

  const data = await queryGraphQL(
    'queryArtistOverview',
    'eafb1620d783ece118e72fbfede2b0064483e029d3c1aafafa1c2de0e25a89e7',
    {
      uri: 'spotify:artist:' + cleanId,
      locale: getSpotifyLocale(),
      preReleaseV2: false,
      includeMusicVideoPreviews: false
    }
  );

  return await fullArtistToGeneric(data);
}

function unwrapSearchItem(item) {
  if (!item) return null;
  const w = item.item || item;
  if (w && w.data && w.data.__typename) return w.data;
  return (w && w.data) || w;
}

function mergeEpisodeRecords(existing, incoming) {
  if (!existing) return incoming;
  if (!incoming) return existing;
  return {
    ...existing,
    ...incoming,
    description: incoming.description || existing.description || '',
    thumbnail_url: incoming.thumbnail_url || existing.thumbnail_url || '',
    show_id: incoming.show_id || existing.show_id || '',
    show_name: incoming.show_name || existing.show_name || '',
    publisher: incoming.publisher || existing.publisher || '',
    duration_secs: incoming.duration_secs || existing.duration_secs || 0,
    duration_ms: incoming.duration_ms || existing.duration_ms || 0,
    release_date: incoming.release_date || existing.release_date || null,
    transcript_url: incoming.transcript_url || existing.transcript_url || null,
    played_ms: incoming.played_ms || existing.played_ms || 0,
    finished: Boolean(incoming.finished || existing.finished)
  };
}

async function searchEpisodes(query, options = {}) {
  const limit = options.limit || 20;
  const offset = options.offset || 0;
  const data = await queryGraphQL(
    'searchFullEpisodes',
    SEARCH_FULL_EPISODES_HASH,
    {
      searchTerm: query,
      offset: offset,
      limit: limit,
      numberOfTopResults: 5,
      includeAudiobooks: true,
      includeArtistHasConcertsField: false,
      includePreReleases: true,
      includeAlbumPreReleases: false,
      includeAuthors: true,
      includeEpisodeContentRatingsV2: false
    }
  );
  const searchData = (data.data && data.data.searchV2) || {};
  const rawEpisodes = (searchData.episodes && searchData.episodes.items) || [];
  return rawEpisodes.map(item => parseEpisodeData(unwrapSearchItem(item))).filter(Boolean);
}

async function search(query, options = {}) {
  const limit = options.limit || 20;
  const offset = options.offset || 0;

  const [desktopResult, fullEpisodesResult] = await Promise.allSettled([
    queryGraphQL(
      'searchDesktop',
      SEARCH_DESKTOP_HASH,
      {
        searchTerm: query,
        offset: offset,
        limit: limit,
        numberOfTopResults: 5,
        includeAudiobooks: true,
        includeArtistHasConcertsField: false,
        includePreReleases: true,
        includeAlbumPreReleases: false,
        includeAuthors: true,
        includeEpisodeContentRatingsV2: false,
        isPrefix: null,
        sectionFilters: ['GENERIC'],
        clientFeatures: []
      }
    ),
    searchEpisodes(query, { limit, offset })
  ]);

  if (desktopResult.status !== 'fulfilled') {
    throw desktopResult.reason;
  }
  const data = desktopResult.value;

  const searchData = (data.data && data.data.searchV2) || {};
  const rawTracks = (searchData.tracksV2 && searchData.tracksV2.items) || [];
  const tracks = rawTracks.map(item => {
    const itemData = (item.item && item.item.data) || item;
    return trackToGeneric(itemData);
  }).filter(Boolean);

  const rawArtists = (searchData.artists && searchData.artists.items) || [];
  const artists = rawArtists.map(item => {
    const itemData = (item.data) || item;
    const uri = itemData.uri || '';
    return {
      id: uri.includes(':') ? uri.split(':').pop() : (itemData.id || ''),
      source: 'spotify',
      name: (itemData.profile && itemData.profile.name) || itemData.name || '',
      thumbnail_url: extractImageUrl(itemData.visuals && itemData.visuals.avatarImage)
    };
  });

  const rawAlbums = (searchData.albumsV2 && searchData.albumsV2.items) || [];
  const albums = rawAlbums.map(item => {
    const itemData = (item.data) || item;
    const uri = itemData.uri || '';
    return {
      id: uri.includes(':') ? uri.split(':').pop() : (itemData.id || ''),
      source: 'spotify',
      title: itemData.name || '',
      thumbnail_url: extractImageUrl(itemData.coverArt),
      artists: extractArtists(itemData.artists),
      label: '',
      release_date: (itemData.date && itemData.date.isoString) || new Date(0).toISOString(),
      explicit: false,
      duration_secs: 0
    };
  });

  const rawPlaylists = (searchData.playlists && searchData.playlists.items) || [];
  const playlists = rawPlaylists.map(item => {
    const itemData = (item.data) || item;
    const uri = itemData.uri || '';
    const owner = itemData.ownerV2 || {};
    const id = uri.includes(':') ? uri.split(':').pop() : (itemData.id || '');
    if (isSpotifyDjUri(uri || id)) return null;
    return {
      id: id,
      source: 'spotify',
      title: itemData.name || '',
      description: itemData.description || '',
      thumbnail_url: extractImageUrl(itemData.images),
      author: {
        id: (owner.data && (owner.data.username || owner.data.id || _cleanSpotifyId(owner.data.uri))) || '',
        source: 'spotify',
        display_name: (owner.data && owner.data.name) || 'Spotify User',
        avatar_url: ''
      },
      duration_secs: 0
    };
  }).filter(Boolean);

  const showById = new Map();
  const rawPodcasts = (searchData.podcasts && searchData.podcasts.items) || [];
  const rawAudiobooks = (searchData.audiobooks && searchData.audiobooks.items) || [];
  for (const item of [...rawPodcasts, ...rawAudiobooks]) {
    const sh = parseShowObject(unwrapSearchItem(item));
    if (sh && sh.id && !showById.has(sh.id)) {
      showById.set(sh.id, sh);
    }
  }
  const shows = Array.from(showById.values());

  const episodeById = new Map();
  const rawEpisodes = (searchData.episodes && searchData.episodes.items) || [];
  for (const item of rawEpisodes) {
    const ep = parseEpisodeData(unwrapSearchItem(item));
    if (ep && ep.id) {
      episodeById.set(ep.id, mergeEpisodeRecords(episodeById.get(ep.id), ep));
    }
  }
  if (fullEpisodesResult.status === 'fulfilled' && Array.isArray(fullEpisodesResult.value)) {
    for (const ep of fullEpisodesResult.value) {
      if (ep && ep.id) {
        episodeById.set(ep.id, mergeEpisodeRecords(episodeById.get(ep.id), ep));
      }
    }
  }
  const episodes = Array.from(episodeById.values());

  let bestMatch = null;
  const topItems = (searchData.topResultsV2 && (searchData.topResultsV2.itemsV2 || searchData.topResultsV2.items)) || [];
  const topResult = topItems[0];
  const topData = unwrapSearchItem(topResult);
  if (topData) {
    const typename = topData.__typename;
    if (typename === 'TrackResponseWrapper' || typename === 'Track') {
      const s = trackToGeneric(topData);
      if (s) bestMatch = { kind: 'track', track: s };
    } else if (typename === 'ArtistResponseWrapper' || typename === 'Artist') {
      const aUri = topData.uri || '';
      bestMatch = {
        kind: 'artist',
        artist: {
          id: aUri.includes(':') ? aUri.split(':').pop() : (topData.id || ''),
          source: 'spotify',
          name: (topData.profile && topData.profile.name) || topData.name || '',
          thumbnail_url: extractImageUrl(topData.visuals && topData.visuals.avatarImage)
        }
      };
    } else if (typename === 'AlbumResponseWrapper' || typename === 'Album') {
      const a = fullAlbumToGeneric(topData);
      if (a) bestMatch = { kind: 'album', album: a };
    } else if (typename === 'PlaylistResponseWrapper' || typename === 'Playlist') {
      const p = fullPlaylistToGeneric(topData);
      if (p && !isSpotifyDjUri(topData.uri || topData.id || p.id)) {
        bestMatch = { kind: 'playlist', playlist: p };
      }
    } else if (typename === 'PodcastResponseWrapper' || typename === 'Podcast' || typename === 'Audiobook') {
      const sh = parseShowObject(topData);
      if (sh) bestMatch = { kind: 'show', show: sh };
    } else if (typename === 'EpisodeResponseWrapper' || typename === 'Episode' || typename === 'Chapter') {
      const ep = parseEpisodeData(topData);
      if (ep) bestMatch = { kind: 'episode', episode: ep };
    }
  }

  if (!bestMatch && tracks.length > 0) {
    bestMatch = { kind: 'track', track: tracks[0] };
  }

  return {
    tracks: tracks,
    artists: artists,
    albums: albums,
    playlists: playlists,
    shows: shows,
    episodes: episodes,
    best_match: bestMatch
  };
}

async function getCanvasUrl(trackId) {
  const cleanId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
  const uri = 'spotify:track:' + cleanId;

  try {
    const data = await queryGraphQL(
      'canvas',
      '575138ab27cd5c1b3e54da54d0a7cc8d85485402de26340c2145f0f6bb5e7a9f',
      { trackUri: uri }
    );
    const canvasObj = (data.data && data.data.trackUnion && data.data.trackUnion.canvas) ||
      (data.data && data.data.canvas);
    return (canvasObj && canvasObj.url) || null;
  } catch (e) {
    console.warn('[Spotify/Metadata] Canvas fetch error: ' + e);
    return null;
  }
}

async function getUserProfile() {
  const data = await queryGraphQL(
    'profileAttributes',
    '53bcb064f6cd18c23f752bc324a791194d20df612d8e1239c735144ab0399ced',
    {}
  );
  const profile = data.data && data.data.me && data.data.me.profile;
  if (!profile) return null;
  return {
    id: profile.username || '',
    displayName: profile.name || '',
    avatarUrl: profile.avatar || ''
  };
}

async function getUserHome(options = {}) {
  const timezone = getClientTimeZone(options && options.timezone);
  const desktopVars = {
    includeHomeChapterVideoCards: false,
    homeEndUserIntegration: 'INTEGRATION_DESKTOP',
    timeZone: timezone,
    sp_t: '',
    facet: '',
    sectionItemsLimit: 10,
    includeEpisodeContentRatingsV2: true
  };

  let data;
  try {
    data = await queryGraphQL(
      'home',
      'b15801631eddd11480e2ffff75f2e7e68678c3f2fa4e9893829ee6b7dff1ff0b',
      desktopVars
    );
  } catch (e) {
    console.warn('[Spotify/Metadata] Desktop home query failed, falling back to web player hash: ' + e);
    const locale = getSpotifyLocale();
    const webVars = {
      homeEndUserIntegration: 'INTEGRATION_WEB_PLAYER',
      timeZone: timezone,
      sp_t: '',
      facet: '',
      sectionItemsLimit: 10
    };
    if (locale) webVars.locale = locale;
    data = await queryGraphQL(
      'home',
      '66aedae92842f23d5254ba3371f4f7def0bf00342d0cbe3fea3de198d9414a60',
      webVars
    );
  }

  const homeObj = (data.data && data.data.home) || {};
  const sectionItems = (homeObj.sectionContainer && homeObj.sectionContainer.sections && homeObj.sectionContainer.sections.items) || [];
  const sections = {};

  function extractTitle(sec, index) {
    const d = sec.data || {};
    const t = d.title || sec.title;
    if (typeof t === 'string' && t.trim().length > 0) return t.trim();
    if (t && typeof t === 'object') {
      if (t.transformedLabel && t.transformedLabel.trim().length > 0) return t.transformedLabel.trim();
      if (t.translatedBaseText && t.translatedBaseText.trim().length > 0) return t.translatedBaseText.trim();
      if (t.text && t.text.trim().length > 0) return t.text.trim();
    }
    if (d.headerEntity && d.headerEntity.title) {
      const ht = d.headerEntity.title;
      if (typeof ht === 'string' && ht.trim().length > 0) return ht.trim();
      if (ht && typeof ht === 'object') {
        if (ht.transformedLabel && ht.transformedLabel.trim().length > 0) return ht.transformedLabel.trim();
        if (ht.translatedBaseText && ht.translatedBaseText.trim().length > 0) return ht.translatedBaseText.trim();
        if (ht.text && ht.text.trim().length > 0) return ht.text.trim();
      }
    }
    if (d.name && typeof d.name === 'string' && d.name.trim().length > 0) return d.name.trim();
    if (index === 0) return 'Recents';
    return 'Section ' + (index + 1);
  }

  for (let i = 0; i < sectionItems.length; i++) {
    const sec = sectionItems[i];
    const title = extractTitle(sec, i);
    const items = (sec.sectionItems && sec.sectionItems.items) || [];
    const convertedItems = [];

    for (let j = 0; j < items.length; j++) {
      const outer = items[j];
      if (!outer) continue;
      const content = outer.content || {};
      const rawItem = content.data || outer.data || outer;
      if (!rawItem) continue;
      const outerUri = outer.uri || content.uri || content._uri || '';
      const itemData = (!rawItem.uri && outerUri)
        ? Object.assign({}, rawItem, { uri: outerUri })
        : rawItem;
      const typename = itemData.__typename;
      if (typename === 'Playlist' || typename === 'PlaylistResponseWrapper') {
        const pl = fullPlaylistToGeneric(itemData);
        if (!isSpotifyDjUri(itemData.uri || itemData.id || (pl && pl.id))) {
          convertedItems.push({ __wispType: 'GenericPlaylist', data: pl });
        }
      } else if (typename === 'Album' || typename === 'AlbumResponseWrapper') {
        convertedItems.push({ __wispType: 'GenericAlbum', data: fullAlbumToGeneric(itemData) });
      } else if (typename === 'Artist' || typename === 'ArtistResponseWrapper') {
        convertedItems.push({
          __wispType: 'GenericSimpleArtist',
          data: {
            id: (itemData.uri && itemData.uri.split(':').pop()) || itemData.id || '',
            source: 'spotify',
            name: (itemData.profile && itemData.profile.name) || itemData.name || '',
            thumbnail_url: extractImageUrl(itemData.visuals && itemData.visuals.avatarImage)
          }
        });
      } else if (typename === 'Track' || typename === 'TrackResponseWrapper') {
        const t = trackToGeneric(itemData);
        if (t) convertedItems.push({ __wispType: 'GenericSong', data: t });
      } else if (
        typename === 'Podcast' ||
        typename === 'PodcastResponseWrapper' ||
        typename === 'Audiobook' ||
        typename === 'AudiobookResponseWrapper'
      ) {
        const sh = parseShowObject(itemData);
        if (sh) convertedItems.push({ __wispType: 'GenericShow', data: sh });
      } else if (
        typename === 'Episode' ||
        typename === 'EpisodeResponseWrapper' ||
        typename === 'PodcastEpisode' ||
        typename === 'PodcastEpisodeResponseWrapper' ||
        typename === 'Chapter' ||
        typename === 'ChapterResponseWrapper' ||
        typename === 'EpisodeOrChapter' ||
        typename === 'EpisodeOrChapterResponseWrapper'
      ) {
        const ep = parseEpisodeData(itemData);
        if (ep) convertedItems.push({ __wispType: 'GenericEpisode', data: ep });
      }
    }

    if (convertedItems.length > 0) {
      if (sections[title]) {
        const existingIds = new Set(sections[title].map(it => it.data && it.data.id).filter(Boolean));
        for (const it of convertedItems) {
          if (!it.data || !it.data.id || !existingIds.has(it.data.id)) {
            sections[title].push(it);
            if (it.data && it.data.id) existingIds.add(it.data.id);
          }
        }
      } else {
        sections[title] = convertedItems;
      }
    }
  }

  return { sections: sections };
}

async function getUserSavedTracks(options = {}) {
  const offset = options.offset || 0;
  const limit = options.limit || 50;

  const data = await queryGraphQL(
    'fetchLibraryTracks',
    '087278b20b743578a6262c2b0b4bcd20d879c503cc359a2285baf083ef944240',
    { offset: offset, limit: limit }
  );

  const tracksObj = (data.data && data.data.me && data.data.me.library && data.data.me.library.tracks) || {};
  const items = tracksObj.items || [];
  const songs = [];
  let trackNum = offset;

  for (let i = 0; i < items.length; i++) {
    const item = items[i];
    const trackData = (item.track && item.track.data) || item.track;
    if (!trackData) continue;
    trackNum++;

    const trackUri = (item.track && (item.track.uri || item.track._uri)) || item.uri || item._uri || '';
    const trackId = (item.track && (item.track.id || item.track._id)) || item.id || item._id || '';
    if (trackUri && !trackData.uri && !trackData._uri) {
      trackData.uri = trackUri;
    }
    if (trackId && !trackData.id && !trackData._id) {
      trackData.id = trackId;
    }

    const t = trackToGeneric(trackData);
    if (!t) continue;
    if (!t.id && (trackUri || trackId)) {
      t.id = trackUri ? (trackUri.includes(':') ? trackUri.split(':').pop() : trackUri) : trackId;
    }

    songs.push({
      id: t.id,
      uid: item.uid || ('item_' + trackNum),
      source: 'spotify',
      title: t.title,
      artists: t.artists,
      thumbnail_url: t.thumbnail_url,
      explicit: t.explicit,
      album: t.album,
      duration_secs: t.duration_secs,
      added_at: (item.addedAt && item.addedAt.isoString) || new Date().toISOString(),
      track_number: trackNum
    });
  }

  return songs;
}

async function getUserSavedTracksAll() {
  const allTracks = [];
  let offset = 0;
  const limit = 50;

  while (true) {
    const page = await getUserSavedTracks({ offset: offset, limit: limit });
    if (!page || page.length === 0) break;
    allTracks.push(...page);
    if (page.length < limit) break;
    offset += limit;
  }

  return allTracks;
}

async function getUserLibrary(options = {}) {
  const sortMode = options.sortMode || 'recent';
  let sortOrder = 'Recently Added';
  if (sortMode === 'alphabetical') sortOrder = 'Alphabetical';
  else if (sortMode === 'recent') sortOrder = 'Recents';
  else if (sortMode === 'recentlyAdded') sortOrder = 'Recently Added';

  let expanded = options.expandedFolders || [];

  async function fetchAllItems(expandedFolders) {
    const allItems = [];
    let offset = 0;
    const limit = 100;
    let totalCount = Infinity;

    while (offset < totalCount) {
      const data = await queryGraphQL(
        'libraryV3',
        '390c78e5b951029bad359785e69b07b536a509c581cbcd0aded5e5067f187455',
        {
          expandedFolders: expandedFolders,
          features: ['LIKED_SONGS'],
          flatten: false,
          folderUri: null,
          includeFoldersWhenFlattening: true,
          limit: limit,
          offset: offset,
          order: sortOrder,
          textFilter: null
        }
      );

      const libData = data && data.data && data.data.me && data.data.me.libraryV3;
      if (!libData) break;
      if (typeof libData.totalCount === 'number') {
        totalCount = libData.totalCount;
      }
      const items = libData.items || [];
      if (items.length === 0) break;
      allItems.push(...items);
      offset += items.length;
      if (items.length < limit) break;
    }
    return allItems;
  }

  let libraryItems = [];
  if (expanded.length > 0) {
    libraryItems = await fetchAllItems(expanded);
  } else {
    const initialItems = await fetchAllItems([]);
    const remoteFolderIds = [];
    for (let i = 0; i < initialItems.length; i++) {
      const itemData = (initialItems[i].item && initialItems[i].item.data) || initialItems[i].data || initialItems[i];
      if (itemData && (itemData.__typename === 'Folder' || itemData.type === 'folder')) {
        const uri = itemData.uri || itemData._uri || itemData.id || '';
        if (uri && !remoteFolderIds.includes(uri)) remoteFolderIds.push(uri);
      }
    }

    if (remoteFolderIds.length > 0) {
      libraryItems = await fetchAllItems(remoteFolderIds);

      const allFolderIds = [...remoteFolderIds];
      let hasNewFolders = false;
      for (let i = 0; i < libraryItems.length; i++) {
        const itemData = (libraryItems[i].item && libraryItems[i].item.data) || libraryItems[i].data || libraryItems[i];
        if (itemData && (itemData.__typename === 'Folder' || itemData.type === 'folder')) {
          const uri = itemData.uri || itemData._uri || itemData.id || '';
          if (uri && !allFolderIds.includes(uri)) {
            allFolderIds.push(uri);
            hasNewFolders = true;
          }
        }
      }
      if (hasNewFolders) {
        libraryItems = await fetchAllItems(allFolderIds);
      }
    } else {
      libraryItems = initialItems;
    }
  }

  const allOrganized = [];
  const savedAlbums = [];
  const savedPlaylists = [];
  const savedArtists = [];
  const savedShows = [];
  const folderAssignments = {};
  const folderStack = [];

  for (let i = 0; i < libraryItems.length; i++) {
    const wrapper = libraryItems[i];
    const itemData = (wrapper.item && wrapper.item.data) || wrapper.data || wrapper;
    if (!itemData) continue;
    const depth = (typeof wrapper.depth === 'number') ? wrapper.depth : 0;
    const typename = itemData.__typename;

    while (folderStack.length > 0 && folderStack[folderStack.length - 1].depth >= depth) {
      folderStack.pop();
    }

    if (typename === 'Playlist' || typename === 'PlaylistResponseWrapper') {
      const pl = fullPlaylistToGeneric(itemData);
      if (isSpotifyDjUri(itemData.uri || itemData.id || (pl && pl.id))) {
        continue;
      }
      pl.is_pinned = wrapper.pinned === true;
      savedPlaylists.push(pl);
      allOrganized.push({ __wispType: 'GenericPlaylist', data: pl });
      if (folderStack.length > 0) {
        folderAssignments[pl.id] = folderStack[folderStack.length - 1].uri;
      }
    } else if (typename === 'Album' || typename === 'AlbumResponseWrapper') {
      const isPinned = wrapper.pinned === true;
      const alb = fullAlbumToGeneric(itemData);
      alb.is_pinned = isPinned;
      savedAlbums.push(alb);
      const simpleAlb = simplifiedAlbumToGeneric(itemData);
      simpleAlb.is_pinned = isPinned;
      allOrganized.push({ __wispType: 'GenericSimpleAlbum', data: simpleAlb });
    } else if (typename === 'Artist' || typename === 'ArtistResponseWrapper') {
      const isPinned = wrapper.pinned === true;
      const art = await fullArtistToGeneric(itemData);
      art.is_pinned = isPinned;
      savedArtists.push(art);
      const simpleArt = simplifiedArtistToGeneric(itemData);
      simpleArt.is_pinned = isPinned;
      allOrganized.push({ __wispType: 'GenericSimpleArtist', data: simpleArt });
    } else if (typename === 'Podcast' || typename === 'PodcastResponseWrapper' || typename === 'Audiobook') {
      const isPinned = wrapper.pinned === true;
      const sh = parseShowObject(itemData);
      if (sh) {
        sh.is_pinned = isPinned;
        savedShows.push(sh);
        allOrganized.push({ __wispType: 'GenericShow', data: sh });
      }
    } else if (typename === 'Folder') {
      const uri = itemData.uri || itemData._uri || '';
      folderStack.push({ depth: depth, uri: uri });
      allOrganized.push({
        __typename: 'Folder',
        uri: uri,
        id: uri,
        name: itemData.name || '',
        playlistCount: itemData.playlistCount || 0,
        is_pinned: wrapper.pinned === true
      });
    }
  }

  return {
    all_organized: allOrganized,
    saved_albums: savedAlbums,
    saved_playlists: savedPlaylists,
    saved_artists: savedArtists,
    saved_shows: savedShows,
    folderAssignments: folderAssignments
  };
}

async function getUserPlaylists(options = {}) {
  const lib = await getUserLibrary(options);
  const items = lib.saved_playlists || [];
  const offset = options.offset || 0;
  const limit = options.limit || 20;
  return items.slice(offset, offset + limit);
}

async function getUserAlbums(options = {}) {
  const lib = await getUserLibrary(options);
  const items = lib.saved_albums || [];
  const offset = options.offset || 0;
  const limit = options.limit || 20;
  return items.slice(offset, offset + limit);
}

async function getUserFollowedArtists(options = {}) {
  const lib = await getUserLibrary(options);
  const items = lib.saved_artists || [];
  const offset = options.offset || 0;
  const limit = options.limit || 20;
  return items.slice(offset, offset + limit).map(a => ({
    id: a.id,
    source: 'spotify',
    name: a.name,
    thumbnail_url: a.thumbnail_url
  }));
}

// ---------------------------------------------------------------------------
// Library Mutations
// ---------------------------------------------------------------------------

async function likeTrack(trackId) {
  const cleanId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
  await queryGraphQL(
    'addToLibrary',
    '7c5a69420e2bfae3da5cc4e14cbc8bb3f6090f80afc00ffc179177f19be3f33d',
    { libraryItemUris: ['spotify:track:' + cleanId] }
  );
  return true;
}

async function unlikeTrack(trackId) {
  const cleanId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
  await queryGraphQL(
    'applyCurations',
    '05b739a3a73091c213385233b9d3ed8a857c2ca29d2eebadb3d04ed12e288697',
    {
      input: {
        curations: [
          {
            contextUri: 'spotify:collection:tracks',
            curationType: 'UNCURATE'
          }
        ],
        itemUris: ['spotify:track:' + cleanId]
      }
    }
  );
  return true;
}

async function saveAlbum(albumId) {
  const cleanId = albumId.includes(':') ? albumId.split(':').pop() : albumId;
  await queryGraphQL(
    'addToLibrary',
    '7c5a69420e2bfae3da5cc4e14cbc8bb3f6090f80afc00ffc179177f19be3f33d',
    { libraryItemUris: ['spotify:album:' + cleanId] }
  );
  return true;
}

async function unsaveAlbum(albumId) {
  const cleanId = albumId.includes(':') ? albumId.split(':').pop() : albumId;
  await queryGraphQL(
    'applyCurations',
    '05b739a3a73091c213385233b9d3ed8a857c2ca29d2eebadb3d04ed12e288697',
    {
      input: {
        curations: [
          {
            contextUri: 'spotify:collection:albums',
            curationType: 'UNCURATE'
          }
        ],
        itemUris: ['spotify:album:' + cleanId]
      }
    }
  );
  return true;
}

async function followArtist(artistId) {
  const cleanId = artistId.includes(':') ? artistId.split(':').pop() : artistId;
  await queryGraphQL(
    'addToLibrary',
    '7c5a69420e2bfae3da5cc4e14cbc8bb3f6090f80afc00ffc179177f19be3f33d',
    { libraryItemUris: ['spotify:artist:' + cleanId] }
  );
  return true;
}

async function unfollowArtist(artistId) {
  const cleanId = artistId.includes(':') ? artistId.split(':').pop() : artistId;
  await queryGraphQL(
    'applyCurations',
    '05b739a3a73091c213385233b9d3ed8a857c2ca29d2eebadb3d04ed12e288697',
    {
      input: {
        curations: [
          {
            contextUri: 'spotify:collection:artists',
            curationType: 'UNCURATE'
          }
        ],
        itemUris: ['spotify:artist:' + cleanId]
      }
    }
  );
  return true;
}

async function getCuratedStatus(trackIds) {
  if (!Array.isArray(trackIds) || trackIds.length === 0) return {};
  const uris = trackIds.map(id => {
    const cleanId = id.includes(':') ? id.split(':').pop() : id;
    return 'spotify:track:' + cleanId;
  });

  try {
    const data = await queryGraphQL(
      'checkLibraryStatus',
      '14867b4e8c187e14cb1396a84d1bc94541cb4ea1db6a2ecb1ff87d7b275ea13f',
      { uris: uris }
    );
    const results = {};
    const items = (data.data && data.data.lookup) || [];
    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      const rawUri = item.uri || '';
      const cleanId = rawUri.includes(':') ? rawUri.split(':').pop() : rawUri;
      results[cleanId] = !!item.inLibrary;
    }
    return results;
  } catch (e) {
    console.warn('[Spotify/Metadata] getCuratedStatus error: ' + e);
    return {};
  }
}

async function createPlaylist(options = {}) {
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('Cannot create playlist: User not found');

  const name = String(options.name || 'New Playlist').trim() || 'New Playlist';
  const values = { name: name };
  if (typeof options.description === 'string' && options.description.length > 0) {
    values.description = options.description;
  }

  const res = await fetchSpClient('/playlist/v2/playlist', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({
      ops: [
        {
          kind: 'UPDATE_LIST_ATTRIBUTES',
          updateListAttributes: {
            newAttributes: { values: values }
          }
        }
      ]
    })
  });

  if (res.status < 200 || res.status >= 300) {
    throw new Error('createPlaylist failed: ' + res.status);
  }

  const json = await res.json();
  const uri = json && json.uri ? String(json.uri) : '';
  if (!uri) throw new Error('createPlaylist response has no uri');
  const cleanId = _cleanSpotifyId(uri);

  const ts = String(Date.now());
  const add = {
    items: [{ uri: uri, attributes: { timestamp: ts } }]
  };
  _applyRootlistPosition(add, options.position);
  await _postRootlistChanges(user.id, _listChangesBody([{ kind: 'ADD', add: add }]));

  if (typeof options.isPublic === 'boolean') {
    await setPlaylistPublic(cleanId, options.isPublic);
  } else if (typeof options.public === 'boolean') {
    await setPlaylistPublic(cleanId, options.public);
  }

  return cleanId;
}

async function renamePlaylist(playlistId, name) {
  return updatePlaylistDetails(playlistId, { name: name });
}

async function updatePlaylistDetails(playlistId, options = {}) {
  const cleanId = _cleanSpotifyId(playlistId);
  const values = {};
  const noValue = [];

  if (typeof options.name === 'string') {
    const trimmed = options.name.trim();
    if (!trimmed) throw new Error('Playlist name cannot be empty');
    values.name = trimmed;
  }
  if (options.clearDescription === true) {
    noValue.push('LIST_DESCRIPTION');
  } else if (typeof options.description === 'string') {
    if (options.description.length === 0) {
      noValue.push('LIST_DESCRIPTION');
    } else {
      values.description = options.description;
    }
  }

  if (Object.keys(values).length > 0 || noValue.length > 0) {
    const newAttributes = {};
    if (Object.keys(values).length > 0) newAttributes.values = values;
    if (noValue.length > 0) newAttributes.noValue = noValue;
    await _postPlaylistChanges(cleanId, _listChangesBody([
      {
        kind: 'UPDATE_LIST_ATTRIBUTES',
        updateListAttributes: { newAttributes: newAttributes }
      }
    ]));
  }

  if (typeof options.isPublic === 'boolean') {
    await setPlaylistPublic(cleanId, options.isPublic);
  } else if (typeof options.public === 'boolean') {
    await setPlaylistPublic(cleanId, options.public);
  }

  return true;
}

async function deletePlaylist(playlistId) {
  const cleanId = _cleanSpotifyId(playlistId);
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('Cannot delete playlist: User not found');
  await _postRootlistChanges(user.id, _listChangesBody([
    {
      kind: 'REM',
      rem: {
        itemsAsKey: true,
        items: [{ uri: 'spotify:playlist:' + cleanId }]
      }
    }
  ]));
  return true;
}

const PLAYLIST_MUTATION_HASH = 'b907ad6b088d5bf7680fa81198996d58398c2d55dfcdf59fcc959e0be98a418a';

async function addTracksToPlaylist(playlistId, trackIds) {
  const cleanId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const uris = trackIds.map(id => 'spotify:track:' + (id.includes(':') ? id.split(':').pop() : id));
  await queryGraphQL(
    'addToPlaylist',
    PLAYLIST_MUTATION_HASH,
    {
      interactionId: generateUuid(),
      newPosition: { fromUid: null, moveType: 'BOTTOM_OF_PLAYLIST' },
      playlistItemUris: uris,
      playlistUri: 'spotify:playlist:' + cleanId
    }
  );
  return true;
}

async function removeTracksFromPlaylist(playlistId, trackIds) {
  const cleanId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const isUid = (id) => typeof id === 'string' && /^[0-9a-fA-F]{16}$/.test(id);

  let uids = [];
  const needsResolution = trackIds.some(id => !isUid(id));

  if (needsResolution) {
    const playlist = await getPlaylist(cleanId, { limit: 200 });
    let songs = playlist.songs || [];
    const idToUid = new Map();
    for (const song of songs) {
      if (song.uid && isUid(song.uid)) {
        idToUid.set(song.id, song.uid);
        idToUid.set('spotify:track:' + song.id, song.uid);
      }
    }

    let offset = songs.length;
    const total = playlist.total || songs.length;
    while (trackIds.some(id => !isUid(id) && !idToUid.has(id.includes(':') ? id.split(':').pop() : id)) && offset < total) {
      const moreTracks = await getMorePlaylistTracks(cleanId, { offset: offset, limit: 100 });
      if (!moreTracks || moreTracks.length === 0) break;
      for (const song of moreTracks) {
        if (song.uid && isUid(song.uid)) {
          idToUid.set(song.id, song.uid);
          idToUid.set('spotify:track:' + song.id, song.uid);
        }
      }
      offset += moreTracks.length;
    }

    for (const id of trackIds) {
      if (isUid(id)) {
        uids.push(id);
      } else {
        const cleanTrackId = id.includes(':') ? id.split(':').pop() : id;
        const resolved = idToUid.get(cleanTrackId) || idToUid.get(id);
        if (resolved) {
          uids.push(resolved);
        } else {
          console.warn('[Spotify/Metadata] Could not resolve UID for track: ' + id);
        }
      }
    }
  } else {
    uids = trackIds;
  }

  if (uids.length === 0) {
    throw new Error('removeTracksFromPlaylist: Could not resolve valid Spotify UIDs for: ' + JSON.stringify(trackIds));
  }

  await queryGraphQL(
    'removeFromPlaylist',
    PLAYLIST_MUTATION_HASH,
    {
      playlistUri: 'spotify:playlist:' + cleanId,
      uids: uids
    }
  );
  return true;
}

async function reorderPlaylistTracks(playlistId, oldIndex, newIndex) {
  if (oldIndex === newIndex) return true;
  const cleanId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const maxNeeded = Math.max(oldIndex, newIndex) + 2;
  const playlist = await getPlaylist(cleanId, { limit: 200 });
  let songs = playlist.songs || [];

  let offset = songs.length;
  const total = playlist.total || songs.length;
  while (songs.length < maxNeeded && offset < total) {
    const moreTracks = await getMorePlaylistTracks(cleanId, { offset: offset, limit: 100 });
    if (!moreTracks || moreTracks.length === 0) break;
    songs = songs.concat(moreTracks);
    offset += moreTracks.length;
  }

  if (!songs[oldIndex] || !songs[oldIndex].uid) {
    throw new Error('reorderPlaylistTracks: Track at oldIndex ' + oldIndex + ' does not exist or has no UID');
  }

  const movedUid = songs[oldIndex].uid;
  let newPosition;

  if (newIndex >= songs.length - 1) {
    const lastSong = songs[songs.length - 1];
    newPosition = {
      fromUid: lastSong.uid,
      moveType: 'AFTER_UID'
    };
  } else {
    const targetSongIndex = newIndex > oldIndex ? newIndex + 1 : newIndex;
    const targetSong = songs[targetSongIndex];
    if (!targetSong || !targetSong.uid) {
      throw new Error('reorderPlaylistTracks: Target song at index ' + targetSongIndex + ' does not exist');
    }
    newPosition = {
      fromUid: targetSong.uid,
      moveType: 'BEFORE_UID'
    };
  }

  await queryGraphQL(
    'moveItemsInPlaylist',
    PLAYLIST_MUTATION_HASH,
    {
      newPosition: newPosition,
      playlistUri: 'spotify:playlist:' + cleanId,
      uids: [movedUid]
    }
  );
  return true;
}

async function getSimilarTracks(trackId) {
  const cleanTrackId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
  const res = await fetchSpClient('/inspiredby-mix/v2/seed_to_playlist/spotify:track:' + cleanTrackId + '?response-format=json');
  if (res.status !== 200) {
    throw new Error('getSimilarTracks radio failed: ' + res.status);
  }
  const data = await res.json();
  const mediaItems = data && data.mediaItems;
  if (!mediaItems || !mediaItems.length) return [];
  const playlistUri = mediaItems[0].uri || '';
  const playlistId = playlistUri.includes(':') ? playlistUri.split(':').pop() : playlistUri;
  const playlist = await getPlaylist(playlistId);
  if (playlist && Array.isArray(playlist.songs)) {
    return playlist.songs.slice(1);
  }
  return [];
}

async function addPlaylistToFolder(playlistId, folderId) {
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  let trueFolderId = folderId;
  let truePlaylistId = playlistId;
  if (folderId.startsWith('spotify:user:')) {
    const parts = folderId.split(':');
    if (parts.length >= 5) trueFolderId = parts[4];
  }
  if (playlistId.startsWith('spotify:playlist:')) {
    const parts = playlistId.split(':');
    if (parts.length >= 3) truePlaylistId = parts[2];
  }

  const url = '/playlist/v2/user/' + encodeURIComponent(user.id) + '/rootlist/changes';
  const body = {
    deltas: [
      {
        ops: [
          {
            kind: 'MOV',
            mov: {
              items: [{ uri: 'spotify:playlist:' + truePlaylistId, attributes: {} }],
              addAfterItem: { uri: 'spotify:start-group:' + trueFolderId, attributes: {} }
            }
          }
        ],
        info: { source: { client: 'WEBPLAYER' } }
      }
    ]
  };

  const res = await fetchSpClient(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });

  if (res.status !== 200) {
    throw new Error('addPlaylistToFolder failed: ' + res.status);
  }
  const json = await res.json();
  if (json && json.changeRequiresResync === true) {
    throw new Error('addPlaylistToFolder requires resync');
  }
  return true;
}

async function removePlaylistFromFolder(playlistId) {
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  let truePlaylistId = playlistId;
  if (playlistId.startsWith('spotify:playlist:')) {
    const parts = playlistId.split(':');
    if (parts.length >= 3) truePlaylistId = parts[2];
  }

  const url = '/playlist/v2/user/' + encodeURIComponent(user.id) + '/rootlist/changes';
  const body = {
    deltas: [
      {
        ops: [
          {
            kind: 'MOV',
            mov: {
              items: [{ uri: 'spotify:playlist:' + truePlaylistId, attributes: {} }],
              addFirst: true
            }
          }
        ],
        info: { source: { client: 'WEBPLAYER' } }
      }
    ]
  };

  const res = await fetchSpClient(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });

  if (res.status !== 200) {
    throw new Error('removePlaylistFromFolder failed: ' + res.status);
  }
  const json = await res.json();
  if (json && json.changeRequiresResync === true) {
    throw new Error('removePlaylistFromFolder requires resync');
  }
  return true;
}

async function pinLibraryItem(uri) {
  let targetUri = uri;
  if (!targetUri.startsWith('spotify:')) {
    targetUri = 'spotify:playlist:' + uri;
  }
  const data = await queryGraphQL(
    'pinLibraryItem',
    '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    {
      pinnableItemUri: targetUri
    }
  );
  const result = data && data.data && data.data.pinItemInLibrary && data.data.pinItemInLibrary.pinResult;
  if (result !== 'SUCCESSFUL') {
    throw new Error('pinLibraryItem failed: ' + result);
  }
  return true;
}

async function unpinLibraryItem(uri) {
  let targetUri = uri;
  if (!targetUri.startsWith('spotify:')) {
    targetUri = 'spotify:playlist:' + uri;
  }
  const data = await queryGraphQL(
    'unpinLibraryItem',
    '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148',
    {
      pinnableItemUri: targetUri
    }
  );
  const result = data && data.data && data.data.unpinItemInLibrary && data.data.unpinItemInLibrary.pinResult;
  if (result !== 'SUCCESSFUL') {
    throw new Error('unpinLibraryItem failed: ' + result);
  }
  return true;
}

// ---------------------------------------------------------------------------
// Protobuf Writer, Reader & User Profile View Parsers
// ---------------------------------------------------------------------------
class SimpleProtoWriter {
  constructor() {
    this.buffer = [];
  }
  writeVarint(value) {
    let v = value >>> 0;
    while (v >= 0x80) {
      this.buffer.push((v & 0x7F) | 0x80);
      v = v >>> 7;
    }
    this.buffer.push(v & 0x7F);
  }
  writeTag(fieldNumber, wireType) {
    this.writeVarint((fieldNumber << 3) | wireType);
  }
  writeString(fieldNumber, str) {
    if (!str) return;
    const bytes = [];
    for (let i = 0; i < str.length; i++) {
      let code = str.charCodeAt(i);
      if (code < 0x80) bytes.push(code);
      else if (code < 0x800) {
        bytes.push(0xc0 | (code >> 6), 0x80 | (code & 0x3f));
      } else {
        bytes.push(0xe0 | (code >> 12), 0x80 | ((code >> 6) & 0x3f), 0x80 | (code & 0x3f));
      }
    }
    this.writeBytes(fieldNumber, bytes);
  }
  writeBytes(fieldNumber, bytes) {
    this.writeTag(fieldNumber, 2);
    this.writeVarint(bytes.length);
    for (let i = 0; i < bytes.length; i++) this.buffer.push(bytes[i]);
  }
  writeInt32(fieldNumber, val) {
    if (val === undefined || val === null) return;
    this.writeTag(fieldNumber, 0);
    this.writeVarint(val);
  }
  writeMessage(fieldNumber, writer) {
    this.writeBytes(fieldNumber, writer.toBytes());
  }
  toBytes() {
    return new Uint8Array(this.buffer);
  }
}

class SimpleProtoReader {
  constructor(uint8Array) {
    this.bytes = uint8Array;
    this.offset = 0;
  }
  hasMore() {
    return this.offset < this.bytes.length;
  }
  readVarint() {
    let result = 0;
    let shift = 0;
    while (this.offset < this.bytes.length) {
      const b = this.bytes[this.offset++];
      result |= (b & 0x7F) << shift;
      shift += 7;
      if ((b & 0x80) === 0) break;
    }
    return result >>> 0;
  }
  readTag() {
    if (!this.hasMore()) return null;
    const tag = this.readVarint();
    const field = tag >> 3;
    const wire = tag & 0x07;
    if (wire !== 0 && wire !== 1 && wire !== 2 && wire !== 5) {
      throw new Error('Unknown protobuf wire type: ' + wire);
    }
    return { field: field, wire: wire };
  }
  readLengthDelimited() {
    const len = this.readVarint();
    if (this.offset + len > this.bytes.length) {
      throw new Error('Protobuf length-delimited out of bounds: ' + len);
    }
    const slice = this.bytes.subarray(this.offset, this.offset + len);
    this.offset += len;
    return slice;
  }
  readString() {
    const slice = this.readLengthDelimited();
    if (typeof TextDecoder !== 'undefined') {
      try {
        return new TextDecoder('utf-8').decode(slice);
      } catch (_) {}
    }
    let str = '';
    for (let i = 0; i < slice.length; i++) {
      str += String.fromCharCode(slice[i]);
    }
    try {
      return decodeURIComponent(escape(str));
    } catch (_) {
      return str;
    }
  }
  skipField(wireType) {
    if (wireType === 0) this.readVarint();
    else if (wireType === 1) this.offset += 8;
    else if (wireType === 2) {
      const len = this.readVarint();
      if (this.offset + len > this.bytes.length) throw new Error('Protobuf skip out of bounds');
      this.offset += len;
    } else if (wireType === 5) this.offset += 4;
    else throw new Error('Unknown protobuf wire type: ' + wireType);
  }
}

function parseUserProfileProto(bytes) {
  if (!bytes) return null;
  let u8;
  if (bytes instanceof Uint8Array) {
    u8 = bytes;
  } else if (typeof bytes === 'string') {
    u8 = new Uint8Array(bytes.length);
    for (let i = 0; i < bytes.length; i++) u8[i] = bytes.charCodeAt(i) & 0xff;
  } else if (Array.isArray(bytes)) {
    u8 = new Uint8Array(bytes);
  } else {
    return null;
  }

  if (u8.length === 0) return null;

  // In case leading 0x0a was stripped from text dumps
  if (u8[0] === 0x26 && u8[1] === 0x73 && u8[2] === 0x70) {
    const fixed = new Uint8Array(u8.length + 1);
    fixed[0] = 0x0a;
    fixed.set(u8, 1);
    u8 = fixed;
  }

  const result = {
    uri: '',
    name: '',
    image_url: '',
    followers_count: 0,
    following_count: 0,
    recently_played_artists: [],
    public_playlists: [],
    total_public_playlists_count: 0
  };

  try {
    const reader = new SimpleProtoReader(u8);
    while (reader.hasMore()) {
      const tag = reader.readTag();
      if (!tag) break;
      if (tag.field === 1 && tag.wire === 2) {
        const u = reader.readString();
        if (!result.uri && u.startsWith('spotify:user:')) result.uri = u;
      } else if (tag.field === 2 && tag.wire === 2) {
        if (!result.name) result.name = reader.readString();
        else reader.skipField(2);
      } else if (tag.field === 3 && tag.wire === 2) {
        if (!result.image_url) result.image_url = reader.readString();
        else reader.skipField(2);
      } else if (tag.field === 4 && tag.wire === 0) {
        result.followers_count = reader.readVarint();
      } else if (tag.field === 5 && tag.wire === 0) {
        result.following_count = reader.readVarint();
      } else if (tag.field === 7 && tag.wire === 2) {
        const artistBytes = reader.readLengthDelimited();
        const aReader = new SimpleProtoReader(artistBytes);
        const artist = { uri: '', name: '', image_url: '', followers_count: 0 };
        while (aReader.hasMore()) {
          const aTag = aReader.readTag();
          if (!aTag) break;
          if (aTag.field === 1 && aTag.wire === 2) {
            artist.uri = aReader.readString();
          } else if (aTag.field === 2 && aTag.wire === 2) {
            artist.name = aReader.readString();
          } else if (aTag.field === 3 && aTag.wire === 2) {
            artist.image_url = aReader.readString();
          } else if (aTag.field === 4 && aTag.wire === 0) {
            artist.followers_count = aReader.readVarint();
          } else {
            aReader.skipField(aTag.wire);
          }
        }
        if (artist.uri || artist.name) {
          result.recently_played_artists.push(artist);
        }
      } else if (tag.field === 8 && tag.wire === 2) {
        const plBytes = reader.readLengthDelimited();
        const pReader = new SimpleProtoReader(plBytes);
        const playlist = { uri: '', name: '', image_url: '', followers_count: 0, owner_name: '', owner_uri: '' };
        while (pReader.hasMore()) {
          const pTag = pReader.readTag();
          if (!pTag) break;
          if (pTag.field === 1 && pTag.wire === 2) {
            playlist.uri = pReader.readString();
          } else if (pTag.field === 2 && pTag.wire === 2) {
            playlist.name = pReader.readString();
          } else if (pTag.field === 3 && pTag.wire === 2) {
            playlist.image_url = pReader.readString();
          } else if (pTag.field === 4 && pTag.wire === 0) {
            playlist.followers_count = pReader.readVarint();
          } else if (pTag.field === 5 && pTag.wire === 2) {
            playlist.owner_name = pReader.readString();
          } else if (pTag.field === 6 && pTag.wire === 2) {
            playlist.owner_uri = pReader.readString();
          } else {
            pReader.skipField(pTag.wire);
          }
        }
        if (playlist.uri || playlist.name) {
          result.public_playlists.push(playlist);
        }
      } else if (tag.field === 9 && tag.wire === 0) {
        result.total_public_playlists_count = reader.readVarint();
      } else {
        reader.skipField(tag.wire);
      }
    }
  } catch (_) {
    return null;
  }

  return (result.uri && (result.public_playlists.length > 0 || result.recently_played_artists.length > 0)) ? result : null;
}

function parseUserProfileFromText(text) {
  if (!text || typeof text !== 'string') return null;
  const result = {
    uri: '',
    name: '',
    image_url: '',
    followers_count: 0,
    following_count: 0,
    recently_played_artists: [],
    public_playlists: [],
    total_public_playlists_count: 0
  };

  const userMatch = text.match(/spotify:user:([a-zA-Z0-9_-]+)/);
  if (userMatch) {
    result.uri = 'spotify:user:' + userMatch[1];
    const afterUser = text.slice(userMatch.index + userMatch[0].length);
    const imgIdx = afterUser.indexOf('https://');
    if (imgIdx !== -1) {
      result.name = afterUser.slice(0, imgIdx).replace(/^[\x00-\x1f\s]+/, '').replace(/[\x00-\x1f].*$/, '').trim();
      const afterImg = afterUser.slice(imgIdx);
      const endImg = afterImg.search(/[\x00-\x20]/);
      result.image_url = endImg !== -1 ? afterImg.slice(0, endImg) : afterImg;
    }
  }

  const artistRegex = /spotify:artist:([a-zA-Z0-9]+)/g;
  let aMatch;
  const artistIndices = [];
  while ((aMatch = artistRegex.exec(text)) !== null) {
    artistIndices.push({ id: aMatch[1], start: aMatch.index, end: aMatch.index + aMatch[0].length });
  }

  const plRegex = /spotify:playlist:([a-zA-Z0-9]+)/g;
  let pMatch;
  const plIndices = [];
  while ((pMatch = plRegex.exec(text)) !== null) {
    plIndices.push({ id: pMatch[1], start: pMatch.index, end: pMatch.index + pMatch[0].length });
  }

  for (let i = 0; i < artistIndices.length; i++) {
    const cur = artistIndices[i];
    const nextLimit = (i + 1 < artistIndices.length) ? artistIndices[i + 1].start : (plIndices.length > 0 ? plIndices[0].start : text.length);
    const chunk = text.slice(cur.end, nextLimit);
    const imgIdx = chunk.indexOf('https://');
    let name = '';
    let img = '';
    if (imgIdx !== -1) {
      name = chunk.slice(0, imgIdx).replace(/^[\x00-\x1f\s]+/, '').replace(/[\x00-\x1f].*$/, '').trim();
      const afterImg = chunk.slice(imgIdx);
      const endImg = afterImg.search(/[\x00-\x20]/);
      img = endImg !== -1 ? afterImg.slice(0, endImg) : afterImg;
    }
    result.recently_played_artists.push({
      uri: 'spotify:artist:' + cur.id,
      name: name,
      image_url: img,
      followers_count: 0
    });
  }

  for (let i = 0; i < plIndices.length; i++) {
    const cur = plIndices[i];
    const nextLimit = (i + 1 < plIndices.length) ? plIndices[i + 1].start : text.length;
    const chunk = text.slice(cur.end, nextLimit);
    let imgIdx = chunk.indexOf('https://');
    if (imgIdx === -1) imgIdx = chunk.indexOf('spotify:mosaic:');
    let title = '';
    let img = '';
    let ownerName = '';
    let ownerUri = '';
    if (imgIdx !== -1) {
      title = chunk.slice(0, imgIdx).replace(/^[\x00-\x1f\s]+/, '').replace(/[\x00-\x1f].*$/, '').trim();
      const afterImg = chunk.slice(imgIdx);
      const ownerIdx = afterImg.indexOf('spotify:user:');
      if (ownerIdx !== -1) {
        const ownerMatch = afterImg.slice(ownerIdx).match(/^spotify:user:([a-zA-Z0-9_-]+)/);
        if (ownerMatch) ownerUri = ownerMatch[0];
        const midPart = afterImg.slice(0, ownerIdx);
        const parts = midPart.split('*');
        if (parts.length > 1) {
          ownerName = parts[parts.length - 1].replace(/^[\x00-\x1f\s]+/, '').replace(/[\x00-\x1f].*$/, '').replace(/[\s0-9&]+$/g, '').trim();
        }
        const imgPart = parts[0].trim();
        const endImg = imgPart.search(/[\x00-\x20]/);
        img = endImg !== -1 ? imgPart.slice(0, endImg) : imgPart;
      } else {
        const endImg = afterImg.search(/[\x00-\x20]/);
        img = endImg !== -1 ? afterImg.slice(0, endImg) : afterImg;
      }
    }
    result.public_playlists.push({
      uri: 'spotify:playlist:' + cur.id,
      name: title,
      image_url: img,
      followers_count: 0,
      owner_name: ownerName,
      owner_uri: ownerUri
    });
  }

  return (result.uri || result.name || result.public_playlists.length > 0) ? result : null;
}

function parseUserListProto(bytes) {
  if (!bytes) return [];
  let u8;
  if (bytes instanceof Uint8Array) {
    u8 = bytes;
  } else if (typeof bytes === 'string') {
    u8 = new Uint8Array(bytes.length);
    for (let i = 0; i < bytes.length; i++) u8[i] = bytes.charCodeAt(i) & 0xff;
  } else if (Array.isArray(bytes)) {
    u8 = new Uint8Array(bytes);
  } else {
    return [];
  }

  if (u8.length === 0) return [];
  const reader = new SimpleProtoReader(u8);
  const profiles = [];
  try {
    while (reader.hasMore()) {
      const tag = reader.readTag();
      if (!tag) break;
      if (tag.wire === 2) {
        const itemBytes = reader.readLengthDelimited();
        try {
          const iReader = new SimpleProtoReader(itemBytes);
          const item = { id: '', uri: '', name: '', image_url: '', followers_count: 0 };
          while (iReader.hasMore()) {
            const iTag = iReader.readTag();
            if (!iTag) break;
            if (iTag.field === 1 && iTag.wire === 2) {
              item.uri = iReader.readString();
            } else if (iTag.field === 2 && iTag.wire === 2) {
              item.name = iReader.readString();
            } else if (iTag.field === 3 && iTag.wire === 2) {
              item.image_url = iReader.readString();
            } else if (iTag.field === 4 && iTag.wire === 0) {
              item.followers_count = iReader.readVarint();
            } else {
              iReader.skipField(iTag.wire);
            }
          }
          if (item.uri && (item.uri.startsWith('spotify:user:') || item.uri.startsWith('spotify:artist:'))) {
            item.id = item.uri.split(':').pop();
            profiles.push(item);
          }
        } catch (_) {}
      } else {
        reader.skipField(tag.wire);
      }
    }
  } catch (_) {
    return profiles.length > 0 ? profiles : [];
  }
  return profiles;
}

function parseUserListFromText(text) {
  if (!text || typeof text !== 'string') return [];
  const results = [];
  const regex = /spotify:(user|artist):([a-zA-Z0-9_-]+)/g;
  let match;
  const matches = [];
  while ((match = regex.exec(text)) !== null) {
    matches.push({
      type: match[1],
      id: match[2],
      fullUri: match[0],
      start: match.index,
      end: match.index + match[0].length
    });
  }

  for (let i = 0; i < matches.length; i++) {
    const cur = matches[i];
    const nextLimit = (i + 1 < matches.length) ? matches[i + 1].start : text.length;
    const chunk = text.slice(cur.end, nextLimit);

    const imgIdx = chunk.indexOf('https://');
    let name = '';
    let img = '';
    let afterNameChunk = '';
    if (imgIdx !== -1) {
      const rawName = chunk.slice(0, imgIdx).replace(/^[\x00-\x1f\s]+/, '');
      name = rawName.split(/[\x00-\x1f]/)[0].trim();
      const afterImg = chunk.slice(imgIdx);
      const endImg = afterImg.search(/[\x00-\x20]/);
      img = endImg !== -1 ? afterImg.slice(0, endImg) : afterImg;
      afterNameChunk = endImg !== -1 ? afterImg.slice(endImg) : '';
    } else {
      const rawName = chunk.replace(/^[\x00-\x1f\s]+/, '');
      name = rawName.split(/[\x00-\x1f]/)[0].trim();
      const namePos = chunk.indexOf(name);
      if (namePos !== -1) {
        afterNameChunk = chunk.slice(namePos + name.length);
      }
    }

    let followersCount = 0;
    if (afterNameChunk) {
      const tag4 = afterNameChunk.indexOf(' ');
      if (tag4 !== -1 && tag4 < 10) {
        const val = afterNameChunk.charCodeAt(tag4 + 1);
        if (!isNaN(val) && val < 128) {
          followersCount = val;
        }
      }
    }

    results.push({
      id: cur.id,
      uri: cur.fullUri,
      name: name,
      image_url: img,
      followers_count: followersCount,
      source: 'spotify'
    });
  }
  return results;
}

async function getUserProfileView(userId, options = {}) {
  const cleanId = userId.includes(':') ? userId.split(':').pop() : userId;
  const pLimit = options.playlistLimit || 10;
  const aLimit = options.artistLimit || 10;
  const eLimit = options.episodeLimit || 10;
  const url = '/user-profile-view/v3/profile/' + encodeURIComponent(cleanId) +
    '?playlist_limit=' + pLimit + '&artist_limit=' + aLimit + '&episode_limit=' + eLimit + '&market=' + encodeURIComponent(getEffectiveMarket() || 'from_token');

  const res = await fetchSpClient(url, {
    headers: {
      'Accept': 'application/x-protobuf, application/protobuf, application/json, */*'
    }
  });
  if (res.status !== 200) {
    throw new Error('getUserProfileView failed: ' + res.status);
  }

  let data = null;
  // 1. Try parsing JSON first
  try {
    data = await res.json();
  } catch (_) {}

  // 2. If not JSON, try parsing protobuf bytes
  if (!data || !data.uri) {
    try {
      if (typeof res.bytes === 'function') {
        const bytes = await res.bytes();
        if (bytes && bytes.length > 0) {
          data = parseUserProfileProto(bytes);
        }
      }
    } catch (e) {
      console.warn('[Spotify] Failed parsing user profile protobuf bytes: ' + e);
    }
  }

  // 3. Fallback: try parsing from response text
  if (!data || !data.uri || ((!data.public_playlists || data.public_playlists.length === 0) && (!data.recently_played_artists || data.recently_played_artists.length === 0))) {
    try {
      const text = await res.text();
      if (text) {
        if (text.trim().startsWith('{')) {
          try {
            data = JSON.parse(text);
          } catch (_) {
            data = null;
          }
        }
        if (!data || !data.uri) {
          data = parseUserProfileProto(text) || parseUserProfileFromText(text);
        }
      }
    } catch (e) {
      console.warn('[Spotify] Failed parsing user profile text fallback: ' + e);
    }
  }

  if (!data) {
    throw new Error('getUserProfileView failed: unable to parse user profile response');
  }

  const uri = data.uri || data.id || '';
  const cleanUriId = uri.includes(':') ? uri.split(':').pop() : (uri || cleanId);

  const recentArtists = (data.recently_played_artists || []).map(a => ({
    id: a.uri ? a.uri.split(':').pop() : (a.id || ''),
    source: 'spotify',
    name: a.name || '',
    thumbnail_url: extractImageUrl(a.image_url || a.images || a.image) || ''
  }));

  const publicPlaylists = (data.public_playlists || []).map(p => {
    let pOwner = null;
    if (p.owner_name || p.owner_uri) {
      let ownerId = p.owner_uri ? (p.owner_uri.includes(':') ? p.owner_uri.split(':').pop() : p.owner_uri) : '';
      if (ownerId && cleanId && ownerId.startsWith(cleanId)) {
        ownerId = cleanId;
      }
      pOwner = {
        id: ownerId || cleanId,
        source: 'spotify',
        display_name: p.owner_name || data.name || '',
        avatar_url: ''
      };
    }
    return {
      id: p.uri ? p.uri.split(':').pop() : (p.id || ''),
      source: 'spotify',
      title: p.name || '',
      thumbnail_url: extractImageUrl(p.image_url || p.images || p.image) || '',
      total_tracks: p.total_tracks || 0,
      follower_count: p.followers_count !== undefined ? p.followers_count : (p.follower_count || 0),
      owner: pOwner
    };
  });

  return {
    id: cleanUriId,
    source: 'spotify',
    display_name: data.name || data.display_name || 'Unknown User',
    avatar_url: extractImageUrl(data.image_url || data.images || data.avatar_url || data.avatar) || '',
    follower_count: data.followers_count !== undefined ? data.followers_count : (data.follower_count || 0),
    following_count: data.following_count !== undefined ? data.following_count : 0,
    recent_artists: recentArtists,
    public_playlists: publicPlaylists,
    followers: [],
    following: []
  };
}

async function getUserFollowers(userId) {
  const cleanId = userId.includes(':') ? userId.split(':').pop() : userId;
  const url = '/user-profile-view/v3/profile/' + encodeURIComponent(cleanId) + '/followers?market=' + encodeURIComponent(getEffectiveMarket() || 'from_token');
  const res = await fetchSpClient(url, {
    headers: {
      'Accept': 'application/x-protobuf, application/protobuf, application/json, */*'
    }
  });
  if (res.status !== 200) return [];
  let data = null;
  try {
    data = await res.json();
  } catch (_) {}
  if (!data || (Array.isArray(data) && data.length === 0)) {
    try {
      const bytes = typeof res.bytes === 'function' ? await res.bytes() : null;
      if (bytes && bytes.length > 0) {
        const parsed = parseUserListProto(bytes);
        if (parsed && parsed.length > 0) {
          data = parsed;
        }
      }
    } catch (_) {}
  }
  if (!data || (Array.isArray(data) && data.length === 0)) {
    try {
      const text = typeof res.text === 'function' ? await res.text() : null;
      if (text) {
        if (text.trim().startsWith('{') || text.trim().startsWith('[')) {
          try {
            data = JSON.parse(text);
          } catch (_) {
            data = null;
          }
        }
        if (!data || (Array.isArray(data) && data.length === 0)) {
          const parsed = parseUserListProto(text);
          if (parsed && parsed.length > 0) {
            data = parsed;
          } else {
            data = parseUserListFromText(text);
          }
        }
      }
    } catch (_) {}
  }
  if (!data) return [];
  let items = [];
  if (Array.isArray(data)) {
    items = data;
  } else if (data && typeof data === 'object') {
    items = data.profiles || data.followers || data.items || data.values || [];
  }
  return items.map(u => {
    const rawUri = u.uri || u.profile_url || (u.id ? (u.id.startsWith('spotify:') ? u.id : '') : '');
    const cleanUserId = rawUri ? rawUri.split(':').pop() : (u.id || '');
    const name = u.display_name || u.name || '';
    const avatar = extractImageUrl(u.image_url || u.images || u.image || u.avatar_url || u.avatar || u.thumbnail_url) || '';
    const profileUri = rawUri || (cleanUserId ? ('spotify:user:' + cleanUserId) : '');
    const followerCount = u.followers_count !== undefined ? u.followers_count : (u.follower_count !== undefined ? u.follower_count : 0);

    return {
      id: cleanUserId,
      source: 'spotify',
      name: name,
      display_name: name,
      avatar_url: avatar || null,
      thumbnail_url: avatar || '',
      profile_url: profileUri || null,
      is_artist: profileUri.startsWith('spotify:artist:'),
      follower_count: followerCount
    };
  });
}

async function getUserFollowing(userId) {
  const cleanId = userId.includes(':') ? userId.split(':').pop() : userId;
  const url = '/user-profile-view/v3/profile/' + encodeURIComponent(cleanId) + '/following?market=' + encodeURIComponent(getEffectiveMarket() || 'from_token');
  const res = await fetchSpClient(url, {
    headers: {
      'Accept': 'application/x-protobuf, application/protobuf, application/json, */*'
    }
  });
  if (res.status !== 200) return [];
  let data = null;
  try {
    data = await res.json();
  } catch (_) {}
  if (!data || (Array.isArray(data) && data.length === 0)) {
    try {
      const bytes = typeof res.bytes === 'function' ? await res.bytes() : null;
      if (bytes && bytes.length > 0) {
        const parsed = parseUserListProto(bytes);
        if (parsed && parsed.length > 0) {
          data = parsed;
        }
      }
    } catch (_) {}
  }
  if (!data || (Array.isArray(data) && data.length === 0)) {
    try {
      const text = typeof res.text === 'function' ? await res.text() : null;
      if (text) {
        if (text.trim().startsWith('{') || text.trim().startsWith('[')) {
          try {
            data = JSON.parse(text);
          } catch (_) {
            data = null;
          }
        }
        if (!data || (Array.isArray(data) && data.length === 0)) {
          const parsed = parseUserListProto(text);
          if (parsed && parsed.length > 0) {
            data = parsed;
          } else {
            data = parseUserListFromText(text);
          }
        }
      }
    } catch (_) {}
  }
  if (!data) return [];
  let items = [];
  if (Array.isArray(data)) {
    items = data;
  } else if (data && typeof data === 'object') {
    items = data.profiles || data.following || data.items || data.values || [];
  }
  return items.map(u => {
    const rawUri = u.uri || u.profile_url || (u.id ? (u.id.startsWith('spotify:') ? u.id : '') : '');
    const cleanEntityId = rawUri ? rawUri.split(':').pop() : (u.id || '');
    const name = u.display_name || u.name || '';
    const avatar = extractImageUrl(u.image_url || u.images || u.image || u.avatar_url || u.avatar || u.thumbnail_url) || '';
    const profileUri = rawUri || (cleanEntityId ? ('spotify:user:' + cleanEntityId) : '');
    const followerCount = u.followers_count !== undefined ? u.followers_count : (u.follower_count !== undefined ? u.follower_count : 0);

    return {
      id: cleanEntityId,
      source: 'spotify',
      name: name,
      display_name: name,
      avatar_url: avatar || null,
      thumbnail_url: avatar || '',
      profile_url: profileUri || null,
      is_artist: profileUri.startsWith('spotify:artist:'),
      follower_count: followerCount
    };
  });
}

async function getRecommended(playlistId, skippedTrackIds = [], numResults = 20) {
  const cleanPlaylistId = playlistId.includes(':') ? playlistId.split(':').pop() : playlistId;
  const cleanSkipped = skippedTrackIds.map(id => id.includes(':') ? id.split(':').pop() : id);
  const body = {
    numResults: numResults,
    playlistURI: 'spotify:playlist:' + cleanPlaylistId,
    trackSkipIDs: cleanSkipped
  };
  const res = await fetchSpClient('/playlistextender/extendp/', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  if (res.status !== 200) {
    throw new Error('getRecommended failed: ' + res.status);
  }
  const data = await res.json();
  const tracks = data.recommendedTracks || (data.result && data.result.tracks) || data.tracks || [];
  return tracks.map((t, idx) => {
    const rawUri = t.uri || '';
    const cleanTrackId = (t.id ? (t.id.includes(':') ? t.id.split(':').pop() : t.id) : (rawUri.includes(':') ? rawUri.split(':').pop() : (t.originalId || '')));
    const albumData = t.album || {};
    const albumCover = albumData.imageUrl || albumData.largeImageUrl || extractImageUrl(albumData.images || albumData.coverArt) || '';
    const durationMs = extractDurationMs(t);
    return {
      id: cleanTrackId,
      uid: t.uid || ('rec_' + (idx + 1)),
      source: 'spotify',
      title: t.name || t.trackName || '',
      artists: (t.artists || []).map(a => ({
        id: (a.id ? (a.id.includes(':') ? a.id.split(':').pop() : a.id) : (a.uri ? a.uri.split(':').pop() : '')),
        source: 'spotify',
        name: a.name || a.artistName || 'Unknown Artist',
        thumbnail_url: ''
      })),
      thumbnail_url: albumCover,
      explicit: !!t.explicit,
      album: {
        id: (albumData.id ? (albumData.id.includes(':') ? albumData.id.split(':').pop() : albumData.id) : (albumData.uri ? albumData.uri.split(':').pop() : '')),
        title: albumData.name || albumData.albumName || 'Unknown Album',
        source: 'spotify',
        thumbnail_url: albumCover,
        artists: [],
        label: '',
        release_date: new Date(0).toISOString()
      },
      duration_secs: Math.round(durationMs / 1000),
      added_at: new Date().toISOString(),
      track_number: idx + 1
    };
  });
}

async function isAuthenticated() {
  const session = await authManager.getSession();
  return !!(session && ((session.cookies && session.cookies.sp_dc) || session.cookie || session.accessToken));
}

// ---------------------------------------------------------------------------
// Track Descriptors (Genres)
// ---------------------------------------------------------------------------

function parseTrackDescriptorsResponse(bytes) {
  const genres = [];
  try {
    const root = new SimpleProtoReader(bytes);
    while (root.hasMore()) {
      const tag = root.readTag();
      if (!tag) break;
      if (tag.field === 2 && tag.wire === 2) {
        const arr = new SimpleProtoReader(root.readLengthDelimited());
        let kind = 0;
        const extDataSlices = [];
        while (arr.hasMore()) {
          const aTag = arr.readTag();
          if (!aTag) break;
          if (aTag.field === 2 && aTag.wire === 0) {
            kind = arr.readVarint();
          } else if (aTag.field === 3 && aTag.wire === 2) {
            extDataSlices.push(arr.readLengthDelimited());
          } else {
            arr.skipField(aTag.wire);
          }
        }
        if (kind === 6) {
          for (const extBytes of extDataSlices) {
            let anyValue = null;
            const ext = new SimpleProtoReader(extBytes);
            while (ext.hasMore()) {
              const eTag = ext.readTag();
              if (!eTag) break;
              if (eTag.field === 3 && eTag.wire === 2) {
                const any = new SimpleProtoReader(ext.readLengthDelimited());
                while (any.hasMore()) {
                  const anyTag = any.readTag();
                  if (!anyTag) break;
                  if (anyTag.field === 2 && anyTag.wire === 2) {
                    anyValue = any.readLengthDelimited();
                  } else {
                    any.skipField(anyTag.wire);
                  }
                }
              } else {
                ext.skipField(eTag.wire);
              }
            }
            if (anyValue) {
              const desc = new SimpleProtoReader(anyValue);
              while (desc.hasMore()) {
                const dTag = desc.readTag();
                if (!dTag) break;
                if (dTag.field === 1 && dTag.wire === 2) {
                  const item = new SimpleProtoReader(desc.readLengthDelimited());
                  let rawTag = null;
                  let displayName = null;
                  while (item.hasMore()) {
                    const iTag = item.readTag();
                    if (!iTag) break;
                    if (iTag.field === 1 && iTag.wire === 2) {
                      rawTag = item.readString();
                    } else if (iTag.field === 5 && iTag.wire === 2) {
                      displayName = item.readString();
                    } else {
                      item.skipField(iTag.wire);
                    }
                  }
                  const resolved = displayName || rawTag;
                  if (resolved) genres.push(resolved);
                } else {
                  desc.skipField(dTag.wire);
                }
              }
            }
          }
        }
      } else {
        root.skipField(tag.wire);
      }
    }
  } catch (e) {
    console.warn('[Spotify] Failed parsing track descriptors: ' + e);
  }
  return genres;
}

async function getTrackGenres(trackId) {
  try {
    if (!trackId || typeof trackId !== 'string') return [];
    const cleanTrackId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
    const trackUri = 'spotify:track:' + cleanTrackId;
    const token = await authManager.getAccessToken();
    if (!token) return [];

    const queryWriter = new SimpleProtoWriter();
    queryWriter.writeInt32(1, 6);

    const entityWriter = new SimpleProtoWriter();
    entityWriter.writeString(1, trackUri);
    entityWriter.writeMessage(2, queryWriter);

    const rootWriter = new SimpleProtoWriter();
    rootWriter.writeString(1, 'PT');
    rootWriter.writeString(2, 'premium');
    const traceId = [];
    for (let i = 0; i < 16; i++) traceId.push(Math.floor(Math.random() * 256));
    rootWriter.writeBytes(3, traceId);
    rootWriter.writeMessage(2, entityWriter);

    const bodyBytes = rootWriter.toBytes();
    const session = await authManager.getSession();
    const clientToken = session ? (session.clientToken || '') : '';

    const headers = {
      'Authorization': 'Bearer ' + token,
      'App-Platform': 'Win32_x86_64',
      'Accept': 'application/protobuf',
      'Content-Type': 'application/protobuf',
      'Spotify-App-Version': APP_VERSION,
      'User-Agent': USER_AGENT
    };
    if (clientToken) headers['Client-Token'] = clientToken;

    const res = await wisp.fetch('https://gew1-spclient.spotify.com/extended-metadata/v0/extended-metadata', {
      method: 'POST',
      headers: headers,
      body: bodyBytes
    });

    if (res.status !== 200) {
      return [];
    }

    const bytes = await res.bytes();
    return parseTrackDescriptorsResponse(bytes);
  } catch (e) {
    console.warn('[Spotify] Failed getTrackGenres: ' + e);
    return [];
  }
}

async function getTrackIsrc(trackId) {
  try {
    if (!trackId || typeof trackId !== 'string') return null;
    const cleanTrackId = trackId.includes(':') ? trackId.split(':').pop() : trackId;
    const hexGid = spotifyIdToHexGid(cleanTrackId);

    // 1. Check direct metadata/4/track endpoint first (fastest)
    try {
      const endpoint = 'https://spclient.wg.spotify.com/metadata/4/track/' + hexGid + '?market=' + encodeURIComponent(getEffectiveMarket() || 'from_token');
      const res = await fetchSpClient(endpoint);
      if (res.status === 200) {
        const data = await res.json();
        if (data && Array.isArray(data.external_id)) {
          const isrcEntry = data.external_id.find(e => e.type === 'isrc' || e.type === 'ISRC');
          if (isrcEntry && isrcEntry.id) return isrcEntry.id;
        }
      }
    } catch (_) {}

    // 2. Fallback to extended-metadata endpoint
    const trackUri = 'spotify:track:' + cleanTrackId;
    const token = await authManager.getAccessToken();
    if (!token) return null;

    const queryWriter = new SimpleProtoWriter();
    queryWriter.writeInt32(1, 1); // Track metadata extension

    const entityWriter = new SimpleProtoWriter();
    entityWriter.writeString(1, trackUri);
    entityWriter.writeMessage(2, queryWriter);

    const rootWriter = new SimpleProtoWriter();
    rootWriter.writeString(1, 'PT');
    rootWriter.writeString(2, 'premium');
    const traceId = [];
    for (let i = 0; i < 16; i++) traceId.push(Math.floor(Math.random() * 256));
    rootWriter.writeBytes(3, traceId);
    rootWriter.writeMessage(2, entityWriter);

    const bodyBytes = rootWriter.toBytes();
    const session = await authManager.getSession();
    const clientToken = session ? (session.clientToken || '') : '';

    const headers = {
      'Authorization': 'Bearer ' + token,
      'App-Platform': 'Win32_x86_64',
      'Accept': 'application/json',
      'Content-Type': 'application/protobuf',
      'Spotify-App-Version': APP_VERSION,
      'User-Agent': USER_AGENT
    };
    if (clientToken) headers['Client-Token'] = clientToken;

    const res = await wisp.fetch('https://gew1-spclient.spotify.com/extended-metadata/v0/extended-metadata', {
      method: 'POST',
      headers: headers,
      body: bodyBytes
    });

    if (res.status === 200) {
      const json = await res.json();
      if (json && Array.isArray(json.extended_metadata)) {
        for (const ext of json.extended_metadata) {
          if (ext && Array.isArray(ext.external_id)) {
            const entry = ext.external_id.find(e => (e.type || '').toLowerCase() === 'isrc');
            if (entry && entry.id) return entry.id;
          }
        }
      }
    }

    return null;
  } catch (e) {
    console.warn('[Spotify] Failed getTrackIsrc: ' + e);
    return null;
  }
}

async function searchByIsrc(isrc) {
  const clean = (isrc || '').trim();
  if (!clean) return null;
  const res = await search('isrc:' + clean, { limit: 1 });
  if (res && res.tracks && res.tracks.length > 0) {
    return res.tracks[0];
  }
  return null;
}

async function getShareUrl(type, id) {
  if (!type || !id) return null;
  const cleanId = id.includes(':') ? id.split(':').pop() : id;
  const t = String(type).toLowerCase();
  if (t === 'track') return `https://open.spotify.com/track/${cleanId}`;
  if (t === 'album') return `https://open.spotify.com/album/${cleanId}`;
  if (t === 'artist') return `https://open.spotify.com/artist/${cleanId}`;
  if (t === 'playlist') return `https://open.spotify.com/playlist/${cleanId}`;
  if (t === 'show') return `https://open.spotify.com/show/${cleanId}`;
  if (t === 'episode') return `https://open.spotify.com/episode/${cleanId}`;
  return null;
}

// ---------------------------------------------------------------------------
// Spotify Podcasts, Shows, Episodes & Transcripts (davidonchik/rustify parity)
// ---------------------------------------------------------------------------
const SPOTIFY_TRANSCRIPT_PREFIX = 'https://spclient.wg.spotify.com/transcript-read-along/v2/episode/';
const SEARCH_DESKTOP_HASH = 'dd4baf2c2759133c5422531bda654eadd8363589991778e0496abb8b9d9a40bc';
const SEARCH_FULL_EPISODES_HASH = '397a4e93a21d140d088cfd26641133c5146a2f5f08e420654868153e720f5571';
const SEARCH_PODCASTS_HASH = '0195d9f61b43606d490bca64c3456e3593528cea6cc05c7e822c7c42beed0f4e';
const PODCAST_LIBRARY_ADD_REMOVE_HASH = '896ebcb47815681340860d121cb5d494e157e2a78d3950385cd54e0393c67148';
const PODCAST_ARE_IN_LIBRARY_HASH = '134337999233cc6fdd6b1e6dbf94841409f04a946c5c7b744b09ba0dfe5a85ed';
const QUERY_SHOW_METADATA_V2_HASH = '7bf63b90dd8f0390e0973bf9ad40ee340732153ee45d942d251183aaa35d4714';
const QUERY_PODCAST_EPISODES_HASH = '3539d746cf882f3909660de40b4ef472b3f5893a0761d617c282541de5d412c5';
const QUERY_BOOK_CHAPTERS_HASH = '8f342d1c624755901657fa65cbb80dd3bacbcca2f6d802f570ae3269d59a403e';
const GET_EPISODE_OR_CHAPTER_HASH = 'ba44ed60ac53e1dee63e6a9afd961ed14ecfd222fe5a1c0d8864172be1508266';
const QUERY_NPV_EPISODE_HASH = '5704293e4a52b987c87bc11afe210aaca52813405c85ff8d0632e7587ebc6e18';

const NAMED_HTML_ENTITIES = {
  amp: '&',
  lt: '<',
  gt: '>',
  quot: '"',
  apos: "'",
  nbsp: ' ',
  rsquo: '\u2019',
  lsquo: '\u2018',
  rdquo: '\u201D',
  ldquo: '\u201C',
  mdash: '\u2014',
  ndash: '\u2013',
  hellip: '\u2026',
  bull: '\u2022',
  middot: '\u00B7',
  copy: '\u00A9',
  reg: '\u00AE',
  trade: '\u2122'
};

function decodeHtmlEntities(str) {
  let current = String(str || '');
  if (!current.includes('&')) return current;
  for (let pass = 0; pass < 2; pass++) {
    let changed = false;
    current = current.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z]+);/gi, (match, entity) => {
      const lower = entity.toLowerCase();
      if (Object.prototype.hasOwnProperty.call(NAMED_HTML_ENTITIES, lower)) {
        changed = true;
        return NAMED_HTML_ENTITIES[lower];
      }
      if (lower.startsWith('#x')) {
        const cp = parseInt(lower.slice(2), 16);
        if (Number.isFinite(cp) && cp >= 0 && cp <= 0x10FFFF) {
          changed = true;
          return String.fromCodePoint(cp);
        }
      } else if (lower.startsWith('#')) {
        const cp = parseInt(lower.slice(1), 10);
        if (Number.isFinite(cp) && cp >= 0 && cp <= 0x10FFFF) {
          changed = true;
          return String.fromCodePoint(cp);
        }
      }
      return match;
    });
    if (!changed || !current.includes('&')) break;
  }
  return current;
}

function extractHtmlParagraphs(htmlOrObj) {
  let raw = '';
  if (typeof htmlOrObj === 'string') {
    raw = htmlOrObj;
  } else if (htmlOrObj && typeof htmlOrObj === 'object') {
    const html = String(htmlOrObj.htmlDescription || '').trim();
    const plain = String(htmlOrObj.description || '').trim();
    raw = html || plain;
  }
  if (!raw) return '';
  let s = raw
    .replace(/<\/p>/gi, '\n\n')
    .replace(/<\/ul>/gi, '\n')
    .replace(/<\/ol>/gi, '\n')
    .replace(/<\/li>/gi, '\n')
    .replace(/<li[^>]*>/gi, '• ')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<[^>]+>/g, '');
  s = decodeHtmlEntities(s);
  const lines = s.split(/\r?\n/);
  const out = [];
  let emptyCount = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i].trim();
    if (!line) {
      emptyCount++;
      continue;
    }
    if (out.length > 0) {
      out.push(emptyCount > 0 ? '\n\n' : '\n');
    }
    out.push(line);
    emptyCount = 0;
  }
  return out.join('');
}

function oldestPageRange(total, offset, limit) {
  if (limit <= 0 || offset >= total) return null;
  const serverOffset = Math.max(0, total - (offset + limit));
  const take = Math.min(limit, total - offset);
  return { serverOffset, take };
}

function sortEpisodesOldestFirst(episodes) {
  return [...episodes].sort((a, b) => {
    const ad = a.release_date || '';
    const bd = b.release_date || '';
    if (!ad && !bd) return 0;
    if (!ad) return 1;
    if (!bd) return -1;
    return ad < bd ? -1 : (ad > bd ? 1 : 0);
  });
}

function parseTranscriptJson(v) {
  const sections = (v && Array.isArray(v.section)) ? v.section : [];
  const parts = [];
  for (let i = 0; i < sections.length; i++) {
    const s = sections[i];
    if (!s) continue;
    const startMs = typeof s.startMs === 'number' ? s.startMs : 0;
    const speaker = s.title && typeof s.title.title === 'string' ? s.title.title.trim() : '';
    const sentence = s.text && s.text.sentence && typeof s.text.sentence.text === 'string'
      ? s.text.sentence.text.trim()
      : '';
    const text = speaker || sentence;
    if (!text) continue;
    parts.push({
      start_ms: startMs,
      text: text,
      is_speaker: Boolean(speaker)
    });
  }
  return {
    by_author: Boolean(v && v.creatorProvided === true),
    segments: parts
  };
}

function parseEpisodeData(data, fallbackShow = null) {
  if (!data) return null;
  const obj = data.data || data;
  const typename = obj.__typename || '';
  if (
    typename &&
    typename !== 'Episode' &&
    typename !== 'PodcastEpisode' &&
    typename !== 'Chapter' &&
    typename !== 'EpisodeResponseWrapper' &&
    typename !== 'PodcastEpisodeResponseWrapper' &&
    typename !== 'ChapterResponseWrapper' &&
    typename !== 'EpisodeOrChapter' &&
    typename !== 'EpisodeOrChapterResponseWrapper'
  ) {
    return null;
  }
  const uri = obj.uri || obj._uri || data.uri || data._uri || '';
  if (!uri) return null;
  const id = uri.includes(':') ? uri.split(':').pop() : uri;
  const pod =
    (obj.podcastV2 && obj.podcastV2.data) ||
    (obj.audiobookV2 && obj.audiobookV2.data) ||
    (obj.podcast && (obj.podcast.data || obj.podcast)) ||
    (obj.show && (obj.show.data || obj.show)) ||
    {};
  const showUri = pod.uri || (fallbackShow ? ('spotify:show:' + fallbackShow.id) : '');
  const showId = showUri.includes(':') ? showUri.split(':').pop() : (fallbackShow ? fallbackShow.id : '');
  const showName = pod.name || (fallbackShow ? fallbackShow.title : '');
  const publisher = (pod.publisher && pod.publisher.name) || (fallbackShow ? fallbackShow.publisher : '');
  const durationMs = (obj.duration && typeof obj.duration.totalMilliseconds === 'number')
    ? obj.duration.totalMilliseconds
    : 0;
  const releaseDate = (obj.releaseDate && obj.releaseDate.isoString) || null;
  const explicit = Boolean(
    obj.contentRating && String(obj.contentRating.label || '').toUpperCase() === 'EXPLICIT'
  );
  const playable = !(obj.playability && obj.playability.playable === false);
  const mediaTypes = Array.isArray(obj.mediaTypes) ? obj.mediaTypes.map(String) : [];
  const isVideo = mediaTypes.some(m => m.toUpperCase() === 'VIDEO');
  const isVideoOnly = isVideo && !mediaTypes.some(m => m.toUpperCase() === 'AUDIO');
  const transcriptItems = (obj.transcripts && Array.isArray(obj.transcripts.items))
    ? obj.transcripts.items
    : [];
  let transcriptUrl = null;
  for (let i = 0; i < transcriptItems.length; i++) {
    const candidate = transcriptItems[i] && transcriptItems[i].readAlongUrlV2;
    if (typeof candidate === 'string' && candidate.startsWith(SPOTIFY_TRANSCRIPT_PREFIX)) {
      transcriptUrl = candidate;
      break;
    }
  }
  const playedState = obj.playedState || {};
  const playedMs = typeof playedState.playPositionMilliseconds === 'number'
    ? playedState.playPositionMilliseconds
    : 0;
  const finished = playedState.state === 'COMPLETED';
  const coverUrl = extractImageUrl(obj.coverArt || obj.images || obj.visualIdentity || (fallbackShow && fallbackShow.thumbnail_url));

  return {
    id: id,
    source: 'spotify',
    title: obj.name || '',
    show_id: showId,
    show_name: showName,
    publisher: publisher,
    description: extractHtmlParagraphs(obj),
    thumbnail_url: coverUrl,
    duration_secs: Math.round(durationMs / 1000),
    duration_ms: durationMs,
    release_date: releaseDate,
    explicit: explicit,
    playable: playable,
    media_types: mediaTypes,
    is_video: isVideo,
    is_video_only: isVideoOnly,
    transcript_url: transcriptUrl,
    played_ms: playedMs,
    finished: finished
  };
}

function parseShowObject(obj) {
  if (!obj) return null;
  const inner = obj.data || obj;
  const typename = inner.__typename || '';
  if (
    typename &&
    typename !== 'Podcast' &&
    typename !== 'Audiobook' &&
    typename !== 'Show' &&
    typename !== 'PodcastResponseWrapper' &&
    typename !== 'AudiobookResponseWrapper'
  ) {
    return null;
  }
  const uri = inner.uri || inner._uri || obj.uri || obj._uri || '';
  if (!uri) return null;
  const id = uri.includes(':') ? uri.split(':').pop() : uri;
  const avgRatingObj = inner.rating && inner.rating.averageRating;
  const ratingAverage = (avgRatingObj && avgRatingObj.showAverage === true && typeof avgRatingObj.average === 'number')
    ? avgRatingObj.average
    : null;
  const ratingCount = (avgRatingObj && avgRatingObj.showAverage === true && typeof avgRatingObj.totalRatings === 'number')
    ? avgRatingObj.totalRatings
    : null;
  const topics = (inner.topics && Array.isArray(inner.topics.items))
    ? inner.topics.items
        .filter(t => t && t.title)
        .map(t => ({ title: String(t.title), uri: String(t.uri || '') }))
    : [];
  const showBase = {
    id: id,
    source: 'spotify',
    title: inner.name || '',
    publisher: (inner.publisher && inner.publisher.name) ||
      (Array.isArray(inner.authorsV2) && inner.authorsV2[0] && inner.authorsV2[0].name) || '',
    thumbnail_url: extractImageUrl(inner.coverArt || inner.images || inner.visualIdentity)
  };
  const trailerRaw = inner.trailerV2 && inner.trailerV2.data;
  const trailer = trailerRaw ? parseEpisodeData(trailerRaw, showBase) : null;

  return {
    id: id,
    source: 'spotify',
    title: showBase.title,
    publisher: showBase.publisher,
    description: extractHtmlParagraphs(inner),
    thumbnail_url: showBase.thumbnail_url,
    media_type: String(inner.mediaType || ''),
    playable: !(inner.playability && inner.playability.playable === false),
    is_audiobook: typename === 'Audiobook',
    is_podcast: typename !== 'Audiobook',
    rating_average: ratingAverage,
    rating_count: ratingCount,
    topics: topics,
    trailer: trailer,
    is_pinned: false
  };
}

async function fetchShowEpisodeChunk(cleanId, isAudiobook, offset, limit, fallbackShow) {
  const opName = isAudiobook ? 'queryBookChapters' : 'queryPodcastEpisodes';
  const hash = isAudiobook ? QUERY_BOOK_CHAPTERS_HASH : QUERY_PODCAST_EPISODES_HASH;
  const pageKey = isAudiobook ? 'chaptersV2' : 'episodesV2';
  const data = await queryGraphQL(opName, hash, {
    uri: 'spotify:show:' + cleanId,
    offset: offset,
    limit: limit,
    includeEpisodeContentRatingsV2: false
  });
  const pageVal = (data.data && data.data.podcastUnionV2 && data.data.podcastUnionV2[pageKey]) || {};
  const totalCount = typeof pageVal.totalCount === 'number' ? pageVal.totalCount : 0;
  const nextOffset = (pageVal.pagingInfo && typeof pageVal.pagingInfo.nextOffset === 'number')
    ? pageVal.pagingInfo.nextOffset
    : null;
  const rawItems = Array.isArray(pageVal.items) ? pageVal.items : [];
  const episodes = rawItems
    .map(it => parseEpisodeData(it && it.entity && it.entity.data, fallbackShow))
    .filter(Boolean);
  return { episodes, totalCount, nextOffset };
}

async function getShow(showId, options = {}) {
  const cleanId = String(showId || '').includes(':') ? String(showId).split(':').pop() : String(showId || '');
  const metaData = await queryGraphQL('queryShowMetadataV2', QUERY_SHOW_METADATA_V2_HASH, {
    uri: 'spotify:show:' + cleanId,
    includeContentCapabilityTrait: false,
    includeEpisodeContentRatingsV2: false
  });
  const show = parseShowObject(metaData.data && metaData.data.podcastUnionV2);
  if (!show) {
    throw new Error('queryShowMetadataV2 returned no Podcast/Audiobook');
  }
  const offset = typeof options.offset === 'number' ? options.offset : 0;
  const limit = typeof options.limit === 'number' ? options.limit : 20;
  if (limit <= 0) {
    return { show, episodes: [], total_episodes: 0, next_offset: null };
  }
  const sort = String(options.sort || 'newest').toLowerCase();
  if (sort === 'oldest' && !show.is_audiobook) {
    const probe = await fetchShowEpisodeChunk(cleanId, false, 0, offset === 0 ? limit : 1, show);
    const range = oldestPageRange(probe.totalCount, offset, limit);
    if (!range) {
      return { show, episodes: [], total_episodes: probe.totalCount, next_offset: null };
    }
    const eps = (offset === 0 && range.take === probe.totalCount)
      ? sortEpisodesOldestFirst(probe.episodes)
      : sortEpisodesOldestFirst((await fetchShowEpisodeChunk(cleanId, false, range.serverOffset, range.take, show)).episodes);
    const nextOffset = (offset + range.take < probe.totalCount) ? (offset + range.take) : null;
    return { show, episodes: eps, total_episodes: probe.totalCount, next_offset: nextOffset };
  }
  const chunk = await fetchShowEpisodeChunk(cleanId, show.is_audiobook, offset, limit, show);
  return {
    show,
    episodes: chunk.episodes,
    total_episodes: chunk.totalCount,
    next_offset: chunk.nextOffset
  };
}

async function getShowEpisodes(showId, options = {}) {
  const page = await getShow(showId, options);
  return {
    episodes: page.episodes,
    total_episodes: page.total_episodes,
    next_offset: page.next_offset
  };
}

async function getEpisode(episodeId) {
  const cleanId = String(episodeId || '').includes(':') ? String(episodeId).split(':').pop() : String(episodeId || '');
  const data = await queryGraphQL('getEpisodeOrChapter', GET_EPISODE_OR_CHAPTER_HASH, {
    uri: 'spotify:episode:' + cleanId,
    includeEpisodeContentRatingsV2: false
  });
  const ep = parseEpisodeData(data.data && data.data.episodeUnionV2);
  if (!ep) {
    throw new Error('getEpisodeOrChapter returned no Episode/Chapter');
  }
  return ep;
}

async function getNpvEpisode(episodeId) {
  const cleanId = String(episodeId || '').includes(':') ? String(episodeId).split(':').pop() : String(episodeId || '');
  const data = await queryGraphQL('queryNpvEpisode', QUERY_NPV_EPISODE_HASH, {
    uri: 'spotify:episode:' + cleanId
  });
  const node = (data.data && (data.data.episodeUnionV2 || data.data.episode)) || null;
  return node ? parseEpisodeData(node) : null;
}

async function getEpisodeTranscript(transcriptUrl) {
  const url = String(transcriptUrl || '').trim();
  if (!url.startsWith(SPOTIFY_TRANSCRIPT_PREFIX)) {
    throw new Error('Rejected untrusted transcript URL origin');
  }
  const sep = url.includes('?') ? '&' : '?';
  const res = await fetchSpClient(url + sep + 'format=json&maxSentenceLength=500&excludeCC=true');
  if (res.status !== 200) {
    throw new Error('getEpisodeTranscript failed with status ' + res.status);
  }
  const json = await res.json();
  return parseTranscriptJson(json);
}

async function saveShow(showId) {
  const cleanId = String(showId || '').includes(':') ? String(showId).split(':').pop() : String(showId || '');
  await queryGraphQL('addToLibrary', PODCAST_LIBRARY_ADD_REMOVE_HASH, {
    libraryItemUris: ['spotify:show:' + cleanId]
  });
  return true;
}

async function unsaveShow(showId) {
  const cleanId = String(showId || '').includes(':') ? String(showId).split(':').pop() : String(showId || '');
  await queryGraphQL('removeFromLibrary', PODCAST_LIBRARY_ADD_REMOVE_HASH, {
    libraryItemUris: ['spotify:show:' + cleanId]
  });
  return true;
}

async function saveEpisode(episodeId) {
  const cleanId = String(episodeId || '').includes(':') ? String(episodeId).split(':').pop() : String(episodeId || '');
  await queryGraphQL('addToLibrary', PODCAST_LIBRARY_ADD_REMOVE_HASH, {
    libraryItemUris: ['spotify:episode:' + cleanId]
  });
  return true;
}

async function unsaveEpisode(episodeId) {
  const cleanId = String(episodeId || '').includes(':') ? String(episodeId).split(':').pop() : String(episodeId || '');
  await queryGraphQL('removeFromLibrary', PODCAST_LIBRARY_ADD_REMOVE_HASH, {
    libraryItemUris: ['spotify:episode:' + cleanId]
  });
  return true;
}

async function checkEntitiesSaved(uris) {
  if (!Array.isArray(uris) || uris.length === 0) return {};
  const data = await queryGraphQL('areEntitiesInLibrary', PODCAST_ARE_IN_LIBRARY_HASH, {
    uris: uris
  });
  const lookups = (data.data && Array.isArray(data.data.lookup)) ? data.data.lookup : [];
  const results = {};
  for (let i = 0; i < uris.length; i++) {
    const entry = lookups[i];
    const entryData = entry && entry.data;
    if (!entryData) continue;
    if (typeof entryData.saved === 'boolean') {
      results[uris[i]] = entryData.saved;
    } else if (typeof entryData.following === 'boolean') {
      results[uris[i]] = entryData.following;
    }
  }
  return results;
}

// ---------------------------------------------------------------------------
// Spotify AI DJ X (Lexicon radio pages + playlist v2 signals + TTS clips)
// Modeled on Davidonchik/rustify (`crates/rustify-core/src/dj.rs`).
// Uses pure IEEE-754 safe-integer math (zero BigInt) for QuickJS compatibility.
// ---------------------------------------------------------------------------
const SPOTIFY_DJ_URI = 'spotify:playlist:' + SPOTIFY_DJ_PLAYLIST_ID;
const SPOTIFY_DJ_SESSION_PATH = 'lexicon-session-provider/context-resolve/v2/session';
const SPOTIFY_DJ_NEXT_SIGNAL = 'list-next-page';
const SPOTIFY_DJ_SPCLIENT_BASE = 'https://spclient.wg.spotify.com';
const SPOTIFY_DJ_DESKTOP_VERSION = '1.3.14.3042';
const SPOTIFY_DJ_USER_AGENT = 'Spotify/' + SPOTIFY_DJ_DESKTOP_VERSION;
const SPOTIFY_DJ_UNAVAILABLE = 'DJ is unavailable for this account or region.';
const SPOTIFY_DJ_MAX_CLIPS_PER_PAGE = 12;
const SPOTIFY_DJ_MAX_AUDIO_BYTES = 8000000;
const SPOTIFY_DJ_SUGGESTIONS = [
  'Melodic techno for a morning workout',
  'Play my old favorites',
  'Late night synthwave',
  'Find new artists I might like',
  'Chill jazz for cooking',
  'Upbeat hits for a road trip',
  'Focus music without words',
  'Throwback hits from the 2000s',
  'Something calm before sleep'
];

let _djNarrationSeq = 0;

function djPbVarint(buf, value) {
  let v = Math.floor(Number(value));
  if (!isFinite(v) || v < 0) v = 0;
  while (v >= 0x80) {
    buf.push((v % 0x80) | 0x80);
    v = Math.floor(v / 0x80);
  }
  buf.push(v & 0x7f);
}

function djPbFieldVarint(buf, num, value) {
  djPbVarint(buf, (num * 8) + 0);
  djPbVarint(buf, value);
}

function djPbFieldBytes(buf, num, bytes) {
  djPbVarint(buf, (num * 8) + 2);
  djPbVarint(buf, bytes.length);
  for (let i = 0; i < bytes.length; i++) buf.push(bytes[i] & 0xff);
}

function djUtf8Encode(str) {
  const s = String(str || '');
  const bytes = [];
  for (let i = 0; i < s.length; i++) {
    let c = s.charCodeAt(i);
    if (c < 0x80) {
      bytes.push(c);
    } else if (c < 0x800) {
      bytes.push(0xc0 | (c >> 6), 0x80 | (c & 0x3f));
    } else if (c >= 0xd800 && c <= 0xdbff && i + 1 < s.length) {
      const next = s.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        c = 0x10000 + ((c - 0xd800) << 10) + (next - 0xdc00);
        i++;
        bytes.push(
          0xf0 | (c >> 18),
          0x80 | ((c >> 12) & 0x3f),
          0x80 | ((c >> 6) & 0x3f),
          0x80 | (c & 0x3f)
        );
      } else {
        bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
      }
    } else {
      bytes.push(0xe0 | (c >> 12), 0x80 | ((c >> 6) & 0x3f), 0x80 | (c & 0x3f));
    }
  }
  return bytes;
}

function djPbFieldString(buf, num, str) {
  djPbFieldBytes(buf, num, djUtf8Encode(str));
}

function djPbParseFields(bytes) {
  if (!bytes || !bytes.length) return [];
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

function djPbFirstBytes(fields, num) {
  for (let i = 0; i < fields.length; i++) {
    if (fields[i].num === num && fields[i].wire === 2) return fields[i].bytes;
  }
  return null;
}

function djPbNested(bytes, tag) {
  if (!bytes) return null;
  const fields = djPbParseFields(bytes);
  return djPbFirstBytes(fields, tag);
}

function djBytesToUtf8(bytes) {
  if (!bytes || !bytes.length) return '';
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

function djBase64EncodeBytes(bytes) {
  if (!bytes || !bytes.length) return '';
  const parts = [];
  for (let i = 0; i < bytes.length; i += 4096) {
    const end = i + 4096 < bytes.length ? i + 4096 : bytes.length;
    const chunk = bytes instanceof Uint8Array
      ? bytes.subarray(i, end)
      : bytes.slice(i, end);
    parts.push(String.fromCharCode.apply(null, chunk));
  }
  return btoa(parts.join(''));
}

function djBase64DecodeBytes(b64) {
  if (!b64) return new Uint8Array(0);
  const raw = atob(String(b64));
  const out = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) {
    out[i] = raw.charCodeAt(i) & 0xff;
  }
  return out;
}

function stripSsml(ssml) {
  return String(ssml || '')
    .replace(/<[^>]*>/g, ' ')
    .replace(/&amp;/g, '&')
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&#39;|&apos;/g, "'")
    .replace(/\s+/g, ' ')
    .trim();
}

function djHeaderIgnoreCase(headers, name) {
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

function djWithTimeout(promise, ms) {
  return new Promise((resolve, reject) => {
    let settled = false;
    const timer = setTimeout(() => {
      if (settled) return;
      settled = true;
      reject(new Error('TIMEOUT'));
    }, ms);
    Promise.resolve(promise).then(
      (val) => {
        if (settled) return;
        settled = true;
        if (typeof clearTimeout === 'function') clearTimeout(timer);
        resolve(val);
      },
      (err) => {
        if (settled) return;
        settled = true;
        if (typeof clearTimeout === 'function') clearTimeout(timer);
        reject(err);
      }
    );
  });
}

function extractDjSongUri(item) {
  const uri = item && item.uri;
  if (typeof uri !== 'string') return null;
  if (!uri.startsWith('spotify:track:')) return null;
  const id = uri.slice('spotify:track:'.length);
  if (id.length === 22 && /^[0-9A-Za-z]+$/.test(id)) return uri;
  return null;
}

function parseTrustedDjPageUrl(pageObj) {
  if (!pageObj || typeof pageObj.next_page_url !== 'string') return null;
  const raw = pageObj.next_page_url;
  if (!raw.startsWith('hm://')) return null;
  const path = raw.slice('hm://'.length);
  const prefix = SPOTIFY_DJ_SESSION_PATH + '/';
  if (!path.startsWith(prefix)) return null;
  const tail = path.slice(prefix.length);
  if (!tail) return null;
  const pathPart = tail.split('?')[0];
  if (!pathPart || pathPart.includes('..')) return null;
  return SPOTIFY_DJ_SPCLIENT_BASE + '/' + path;
}

function extractNarrationMetadata(metadata, slot) {
  if (!metadata || typeof metadata !== 'object') return null;
  const ssml = String(metadata['narration.' + slot + '.ssml'] || '').trim();
  if (!ssml) return null;
  return {
    ssml: ssml,
    provider: String(metadata['narration.' + slot + '.tts_provider'] || ''),
    voice: String(metadata['narration.' + slot + '.voice'] || ''),
    image: String(metadata['narration.' + slot + '.image'] || '')
  };
}

function extractAuxiliaryNarration(attrs, slot) {
  if (!attrs || !Array.isArray(attrs.formatAttributes)) return null;
  let encoded = '';
  for (let i = 0; i < attrs.formatAttributes.length; i++) {
    const kv = attrs.formatAttributes[i];
    if (kv && kv.key === 'auxiliary_media' && typeof kv.value === 'string') {
      encoded = kv.value;
      break;
    }
  }
  if (!encoded || encoded.length > 200000) return null;
  try {
    const data = djBase64DecodeBytes(encoded);
    const slotBytes = djPbNested(data, slot);
    const item = djPbNested(slotBytes, 1);
    const wrapper = djPbNested(item, 2);
    const tts = djPbNested(wrapper, 1);
    if (!tts) return null;
    const ssml = djBytesToUtf8(djPbNested(tts, 2) || new Uint8Array(0)).trim();
    if (!ssml) return null;
    return {
      ssml: ssml,
      voice: djBytesToUtf8(djPbNested(tts, 3) || new Uint8Array(0)),
      provider: djBytesToUtf8(djPbNested(tts, 4) || new Uint8Array(0)),
      image: ''
    };
  } catch (_) {
    return null;
  }
}

function djTtsProviderEnum(providerName) {
  switch (String(providerName || '').toUpperCase()) {
    case 'CLOUD_TTS': return 1;
    case 'READSPEAKER': return 2;
    case 'POLLY': return 3;
    case 'WELL_SAID': return 4;
    case 'SONANTIC_DEPRECATED': return 5;
    case 'OPENAI': return 7;
    case 'SONANTIC_LARGE': return 8;
    case 'ELEVEN_LABS': return 9;
    default: return 6;
  }
}

function encodeTtsRequest(line) {
  const b = [];
  djPbFieldString(b, 2, line.ssml);
  djPbFieldVarint(b, 3, 5); // MP3
  const parsedVoice = parseInt(String(line.voice || '').replace(/^VOICE/, ''), 10);
  djPbFieldVarint(b, 5, isFinite(parsedVoice) && parsedVoice > 0 ? parsedVoice : 1);
  djPbFieldVarint(b, 6, djTtsProviderEnum(line.provider));
  djPbFieldVarint(b, 7, 44100);
  return b;
}

function encodeDjPromptPayload(text) {
  const trimmed = String(text || '').trim();
  if (!trimmed || trimmed.length > 500 || /[\x00-\x1f\x7f]/.test(trimmed)) {
    throw new Error('Enter a request of 1–500 characters.');
  }
  const b = [];
  djPbFieldString(b, 1, trimmed);
  djPbFieldVarint(b, 2, 2);
  const innerB64 = djBase64EncodeBytes(new Uint8Array(b));
  // Signal.client_payload is a bytes field containing a base64 string.
  return djBase64EncodeBytes(djUtf8Encode(innerB64));
}

async function fetchDjSpClient(endpoint, options = {}) {
  let tokens = await authManager.getTokens();
  if (!tokens || !tokens.accessToken) {
    throw new Error('NOT_AUTHENTICATED: No Spotify tokens available');
  }

  if (options.includeClientToken && !(tokens.desktopClientToken || tokens.clientToken)) {
    const refreshed = await authManager.getTokens(true);
    if (refreshed && refreshed.accessToken) {
      tokens = refreshed;
    }
  }

  const url = endpoint.startsWith('http')
    ? endpoint
    : (SPOTIFY_DJ_SPCLIENT_BASE + endpoint);

  const buildHeaders = (t) => {
    const base = {
      'Authorization': 'Bearer ' + t.accessToken,
      'Accept': 'application/json',
      'User-Agent': SPOTIFY_DJ_USER_AGENT,
      'App-Platform': 'Win32',
      'Spotify-App-Version': SPOTIFY_DJ_DESKTOP_VERSION
    };
    if (options.includeClientToken) {
      const ct = t.desktopClientToken || t.clientToken || '';
      if (ct) base['client-token'] = ct;
    }
    return Object.assign(base, options.headers || {});
  };

  const doRequest = (t) => wisp.fetch(url, {
    method: options.method || 'GET',
    headers: buildHeaders(t),
    body: options.body !== undefined ? options.body : null,
    redirect: options.redirect || null,
    responseType: options.responseType || null,
    timeoutMs: options.timeoutMs || 20000
  });

  let res = await doRequest(tokens);
  const shouldRetryAuth =
    res.status === 401 ||
    (Boolean(options.includeClientToken) && (res.status === 400 || res.status === 403));
  if (shouldRetryAuth) {
    const refreshed = await authManager.getTokens(true);
    if (refreshed && refreshed.accessToken) {
      tokens = refreshed;
      res = await doRequest(tokens);
    } else if (res.status === 401) {
      throw new Error('TOKEN_REFRESH_FAILED');
    }
  }
  return res;
}

function mapDjStatusError(status) {
  if (status === 403 || status === 404) {
    const err = new Error(SPOTIFY_DJ_UNAVAILABLE);
    err.code = 'UNAVAILABLE';
    err.status = status;
    return err;
  }
  if (status === 429) {
    const err = new Error('Spotify is busy. Try again in a minute.');
    err.code = 'RATE_LIMITED';
    err.status = status;
    return err;
  }
  const err = new Error('Couldn’t reach Spotify DJ. Try again.');
  err.code = 'NETWORK';
  err.status = status;
  return err;
}

async function fetchDjPlaylistV2(market, signal, language) {
  const path = signal ? '/signals' : '';
  let url = SPOTIFY_DJ_SPCLIENT_BASE + '/playlist/v2/playlist/' +
    SPOTIFY_DJ_PLAYLIST_ID + path + '?format=json&product=0';
  const cleanMarket = getEffectiveMarket(market);
  if (/^[A-Z]{2}$/.test(cleanMarket)) {
    url += '&country=' + cleanMarket;
  }
  const res = await fetchDjSpClient(url, {
    method: signal ? 'POST' : 'GET',
    includeClientToken: true,
    headers: {
      'spotify-list-player-enabled': 'true',
      'x-accept-list-items': 'audio-track, audio-episode, video-episode, audiobook',
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Accept-Language': getAcceptLanguage(language)
    },
    body: signal
      ? JSON.stringify({
          baseRevision: signal.revision,
          emittedSignals: [signal.action]
        })
      : null
  });
  if (res.status !== 200) {
    let snippet = '';
    try {
      const txt = typeof res.text === 'function' ? await res.text() : '';
      snippet = String(txt || '').slice(0, 240);
    } catch (_) {}
    console.warn('[Spotify/DJ] playlist/v2 failed: status=' + res.status + ' body=' + snippet);
    throw mapDjStatusError(res.status);
  }
  return await res.json();
}

function djPlaylistItems(v) {
  return (v && v.contents && Array.isArray(v.contents.items))
    ? v.contents.items
    : [];
}

function findDjSignal(obj, name) {
  if (!obj || !Array.isArray(obj.availableSignals)) return null;
  for (let i = 0; i < obj.availableSignals.length; i++) {
    const a = obj.availableSignals[i];
    if (a && a.identifier === name) return Object.assign({}, a);
  }
  return null;
}

function findDjPromptSignal(v) {
  const items = djPlaylistItems(v);
  for (let i = 0; i < items.length; i++) {
    const sig = findDjSignal(items[i] && items[i].attributes, 'prompt');
    if (sig) return sig;
  }
  return null;
}

async function fetchMoreDjPlaylist(market, v) {
  const action = findDjSignal(v && v.contents, SPOTIFY_DJ_NEXT_SIGNAL);
  if (!action) {
    throw new Error('DJ did not offer another set.');
  }
  return await fetchDjPlaylistV2(market, {
    revision: v.revision,
    action: action
  });
}

async function fulfillNarrationLine(line) {
  try {
    const reqBytes = new Uint8Array(encodeTtsRequest(line));
    const res = await djWithTimeout(
      fetchDjSpClient('/client-tts/v1/fulfill', {
        method: 'POST',
        headers: {
          'Content-Type': 'application/x-protobuf',
          'Accept': '*/*'
        },
        body: reqBytes,
        redirect: 'manual',
        responseType: 'bytes',
        timeoutMs: 10000
      }),
      10000
    );

    const text = stripSsml(line.ssml);
    const makeBaseTrack = () => ({
      id: 'wisp:dj:' + (++_djNarrationSeq),
      source: 'spotify',
      title: 'DJ is speaking',
      artists: [{
        id: 'spotify_dj',
        source: 'spotify',
        name: 'Spotify DJ',
        thumbnail_url: ''
      }],
      thumbnail_url: '',
      explicit: false,
      duration_secs: 0,
      is_narration: true,
      narration_text: text
    });

    if (res.status === 303 || res.status === 302 || res.status === 301 || res.status === 307 || res.status === 308) {
      const location = djHeaderIgnoreCase(res.headers, 'location');
      if (location && /^https?:\/\//i.test(location)) {
        const track = makeBaseTrack();
        try {
          const cdnRes = await djWithTimeout(
            wisp.fetch(location, {
              method: 'GET',
              headers: { 'Accept': '*/*' },
              responseType: 'bytes',
              timeoutMs: 10000
            }),
            10000
          );
          if (cdnRes.status === 200) {
            const bytes = await cdnRes.bytes();
            if (bytes && bytes.length > 0 && bytes.length <= SPOTIFY_DJ_MAX_AUDIO_BYTES) {
              track.narration_audio_base64 = djBase64EncodeBytes(bytes);
              return track;
            }
          }
        } catch (e) {
          console.warn('[Spotify/DJ] CDN TTS prefetch failed, falling back to direct URL: ' + e);
        }
        track.direct_stream_url = location;
        return track;
      }
      return null;
    }

    if (res.status === 200) {
      const bytes = await res.bytes();
      if (!bytes || bytes.length === 0 || bytes.length > SPOTIFY_DJ_MAX_AUDIO_BYTES) {
        return null;
      }
      const track = makeBaseTrack();
      track.narration_audio_base64 = djBase64EncodeBytes(bytes);
      return track;
    }
    return null;
  } catch (_) {
    return null;
  }
}

async function assembleDjPage(uris, lines, nextCursor, sessionId) {
  if (!uris || uris.length === 0) {
    throw new Error('DJ returned no songs. Try another request.');
  }
  const cleanIds = uris.map(u => u.startsWith('spotify:track:') ? u.slice('spotify:track:'.length) : u);
  const limitedLines = lines.slice(0, SPOTIFY_DJ_MAX_CLIPS_PER_PAGE);

  const [songs, fulfilledClips] = await Promise.all([
    getTracks(cleanIds),
    Promise.all(
      limitedLines.map(async (entry) => ({
        pos: entry.pos,
        track: await fulfillNarrationLine(entry.line)
      }))
    )
  ]);

  const byId = Object.create(null);
  if (Array.isArray(songs)) {
    for (let i = 0; i < songs.length; i++) {
      const s = songs[i];
      if (s && s.id) {
        byId[s.id] = s;
      }
    }
  }

  const ordered = [];
  let matchedSongs = 0;
  for (let i = 0; i < cleanIds.length; i++) {
    const s = byId[cleanIds[i]];
    if (s) {
      matchedSongs++;
      ordered.push({ pos: i * 3 + 2, track: s });
    }
  }

  if (matchedSongs === 0) {
    throw new Error('DJ couldn’t load these tracks. Try again.');
  }

  let fulfilledCount = 0;
  for (let i = 0; i < fulfilledClips.length; i++) {
    const clip = fulfilledClips[i];
    if (clip && clip.track) {
      fulfilledCount++;
      ordered.push({ pos: clip.pos, track: clip.track });
    }
  }
  ordered.sort((a, b) => a.pos - b.pos);

  return {
    sessionId: sessionId || generateUuid(),
    providerId: 'spotify',
    contextId: SPOTIFY_DJ_PLAYLIST_ID,
    contextName: 'Spotify DJ',
    tracks: ordered.map(e => e.track),
    nextCursor: nextCursor || null,
    missedVoice: fulfilledCount !== limitedLines.length,
    hasMore: !!nextCursor
  };
}

async function loadDjRadioPage(url, welcomeLine, sessionId) {
  const res = await fetchDjSpClient(url, { method: 'GET' });
  if (res.status !== 200) {
    let snippet = '';
    try {
      const txt = typeof res.text === 'function' ? await res.text() : '';
      snippet = String(txt || '').slice(0, 240);
    } catch (_) {}
    console.warn('[Spotify/DJ] lexicon request failed: status=' + res.status + ' body=' + snippet);
    throw mapDjStatusError(res.status);
  }
  const page = await res.json();
  const lines = [];
  if (welcomeLine) {
    lines.push({ pos: 0, line: welcomeLine });
  }
  const uris = [];
  const rawTracks = Array.isArray(page && page.tracks) ? page.tracks : [];
  for (let i = 0; i < rawTracks.length && uris.length < 30; i++) {
    const item = rawTracks[i];
    const uri = extractDjSongUri(item);
    if (!uri) continue;
    const base = uris.length * 3;
    uris.push(uri);
    const intro = extractNarrationMetadata(item.metadata, 'intro');
    if (intro) lines.push({ pos: base + 1, line: intro });
    const outro = extractNarrationMetadata(item.metadata, 'outro');
    if (outro) lines.push({ pos: base + 3, line: outro });
  }
  const nextUrl = parseTrustedDjPageUrl(page);
  const nextCursor = (nextUrl && nextUrl !== url)
    ? { type: 'radio', url: nextUrl }
    : null;
  return await assembleDjPage(uris, lines, nextCursor, sessionId);
}

async function loadDjRequestedPage(market, page, previousIds, ackLine, sessionId) {
  const lines = [];
  if (ackLine) {
    lines.push({ pos: 0, line: ackLine });
  }
  const uris = [];
  const ids = [];
  const prevSet = new Set(Array.isArray(previousIds) ? previousIds : []);
  const rawItems = djPlaylistItems(page);
  for (let i = 0; i < rawItems.length && i < 100; i++) {
    const item = rawItems[i];
    const attrs = (item && item.attributes) || {};
    const uri = extractDjSongUri(item);
    if (!uri) continue;
    const itemId = typeof attrs.itemId === 'string' && attrs.itemId ? attrs.itemId : uri;
    const seen = prevSet.has(itemId);
    ids.push(itemId);
    if (seen) continue;
    const base = uris.length * 3;
    uris.push(uri);
    const intro = extractAuxiliaryNarration(attrs, 1);
    if (intro) lines.push({ pos: base + 1, line: intro });
    const outro = extractAuxiliaryNarration(attrs, 2);
    if (outro) lines.push({ pos: base + 3, line: outro });
  }
  const nextAction = findDjSignal(page && page.contents, SPOTIFY_DJ_NEXT_SIGNAL);
  const nextCursor = nextAction
    ? {
        type: 'request',
        revision: page.revision,
        action: nextAction,
        ids: ids,
        market: market || ''
      }
    : null;
  return await assembleDjPage(uris, lines, nextCursor, sessionId);
}

async function startDjPromptSession(market, promptText, sessionId) {
  const input = encodeDjPromptPayload(promptText);
  let v = await fetchDjPlaylistV2(market, null);
  let promptAction = findDjPromptSignal(v);
  if (!promptAction) {
    v = await fetchMoreDjPlaylist(market, v);
    promptAction = findDjPromptSignal(v);
  }
  if (!promptAction) {
    throw new Error('Spotify hasn’t enabled DJ requests for this account.');
  }
  promptAction.clientPayload = input;
  const response = await fetchDjPlaylistV2(market, {
    revision: v.revision,
    action: promptAction
  });
  const ack = extractAuxiliaryNarration(response && response.attributes, 1);
  const page = djPlaylistItems(response).length === 0
    ? await fetchMoreDjPlaylist(market, response)
    : response;
  return await loadDjRequestedPage(market, page, [], ack, sessionId);
}

async function startDjRadioSession(sessionId) {
  const res = await fetchDjSpClient(
    '/' + SPOTIFY_DJ_SESSION_PATH + '?contextUri=' + encodeURIComponent(SPOTIFY_DJ_URI) + '&reason=interactive',
    { method: 'GET' }
  );
  if (res.status !== 200) {
    let snippet = '';
    try {
      const txt = typeof res.text === 'function' ? await res.text() : '';
      snippet = String(txt || '').slice(0, 240);
    } catch (_) {}
    console.warn('[Spotify/DJ] lexicon request failed: status=' + res.status + ' body=' + snippet);
    throw mapDjStatusError(res.status);
  }
  const session = await res.json();
  const firstPage = session && Array.isArray(session.pages) ? session.pages[0] : null;
  const firstUrl = parseTrustedDjPageUrl(firstPage);
  if (!firstUrl) {
    throw new Error('Spotify did not return a DJ session.');
  }
  const welcome = extractNarrationMetadata(session && session.metadata, 'welcome');
  return await loadDjRadioPage(firstUrl, welcome, sessionId || generateUuid());
}

async function probeDjLexiconSession() {
  try {
    const res = await fetchDjSpClient(
      '/' + SPOTIFY_DJ_SESSION_PATH + '?contextUri=' + encodeURIComponent(SPOTIFY_DJ_URI) + '&reason=interactive',
      { method: 'GET' }
    );
    if (res.status !== 200) {
      let snippet = '';
      try {
        const txt = typeof res.text === 'function' ? await res.text() : '';
        snippet = String(txt || '').slice(0, 240);
      } catch (_) {}
      console.warn('[Spotify/DJ] lexicon request failed: status=' + res.status + ' body=' + snippet);
      return false;
    }
    const session = await res.json();
    const firstPage = session && Array.isArray(session.pages) ? session.pages[0] : null;
    return Boolean(parseTrustedDjPageUrl(firstPage));
  } catch (e) {
    console.warn('[Spotify/DJ] lexicon probe error: ' + e);
    return false;
  }
}

async function getDJCapabilities(options = {}) {
  const market = getEffectiveMarket(options && options.market);
  const language = options && options.language;
  try {
    const v = await fetchDjPlaylistV2(market, null, language);
    if (djPlaylistItems(v).length > 0) {
      return {
        available: true,
        providerId: 'spotify',
        displayName: 'Spotify DJ',
        supportsPrompts: true,
        supportsVibeSwitch: true,
        supportsCommentary: true,
        suggestions: SPOTIFY_DJ_SUGGESTIONS,
        transientError: false,
        unavailableReason: null
      };
    }
    if (await probeDjLexiconSession()) {
      return {
        available: true,
        providerId: 'spotify',
        displayName: 'Spotify DJ',
        supportsPrompts: false,
        supportsVibeSwitch: true,
        supportsCommentary: true,
        suggestions: SPOTIFY_DJ_SUGGESTIONS,
        transientError: false,
        unavailableReason: null
      };
    }
    return {
      available: false,
      providerId: 'spotify',
      displayName: 'Spotify DJ',
      supportsPrompts: true,
      supportsVibeSwitch: true,
      supportsCommentary: true,
      suggestions: SPOTIFY_DJ_SUGGESTIONS,
      transientError: false,
      unavailableReason: SPOTIFY_DJ_UNAVAILABLE
    };
  } catch (e) {
    const code = e && e.code;
    const isDefiniteRefusal = code === 'UNAVAILABLE';
    if (isDefiniteRefusal && await probeDjLexiconSession()) {
      return {
        available: true,
        providerId: 'spotify',
        displayName: 'Spotify DJ',
        supportsPrompts: false,
        supportsVibeSwitch: true,
        supportsCommentary: true,
        suggestions: SPOTIFY_DJ_SUGGESTIONS,
        transientError: false,
        unavailableReason: null
      };
    }
    return {
      available: false,
      providerId: 'spotify',
      displayName: 'Spotify DJ',
      supportsPrompts: true,
      supportsVibeSwitch: true,
      supportsCommentary: true,
      suggestions: SPOTIFY_DJ_SUGGESTIONS,
      transientError: !isDefiniteRefusal,
      unavailableReason: (e && e.message) ? String(e.message) : SPOTIFY_DJ_UNAVAILABLE
    };
  }
}

async function startDJSession(options = {}) {
  const prompt = options && typeof options.prompt === 'string' ? options.prompt.trim() : '';
  const market = getEffectiveMarket(options && options.market);
  const sessionId = generateUuid();
  if (prompt) {
    return await startDjPromptSession(market, prompt, sessionId);
  }
  return await startDjRadioSession(sessionId);
}

async function nextDJSegment(options = {}) {
  const sessionId = (options && options.sessionId) || generateUuid();
  const reason = String((options && options.reason) || 'continue').toLowerCase();
  const cursor = options && options.cursor;
  const market = getEffectiveMarket((options && options.market) || (cursor && cursor.market));
  const prompt = options && typeof options.prompt === 'string' ? options.prompt.trim() : '';

  if (reason === 'prompt') {
    return await startDjPromptSession(market, prompt, sessionId);
  }
  if (reason === 'switch_vibe' || reason === 'switchvibe') {
    return await startDjRadioSession(sessionId);
  }
  if (cursor && cursor.type === 'radio' && typeof cursor.url === 'string') {
    return await loadDjRadioPage(cursor.url, null, sessionId);
  }
  if (cursor && cursor.type === 'request' && cursor.action) {
    const nextPage = await fetchDjPlaylistV2(market, {
      revision: cursor.revision,
      action: cursor.action
    });
    return await loadDjRequestedPage(market, nextPage, cursor.ids || [], null, sessionId);
  }
  return await startDjRadioSession(sessionId);
}

// ---------------------------------------------------------------------------
// Permissions, Rootlist v2, Social, Credits, Taste & Discovery Helpers
// (Modeled on davidonchik/rustify; zero BigInt for QuickJS compatibility)
// ---------------------------------------------------------------------------
const HASH_PLAYLIST_PERMISSIONS = 'e43d1d35f231cf289c23c9d9c489f4a4f502e4eda09839c530608f107b6556b8';
const HASH_EDITABLE_PLAYLISTS = 'd5c4b8096437dcc2ac9528c91dfcd299e35b747cda2f8f75d28f41f49c5092ba';
const HASH_ARE_ENTITIES_IN_LIBRARY = '134337999233cc6fdd6b1e6dbf94841409f04a946c5c7b744b09ba0dfe5a85ed';
const HASH_USER_FOLLOW = 'c00e0cb6c7766e7230fc256cf4fe07aec63b53d1160a323940fce7b664e95596';
const HASH_TRACK_CREDITS = 'c5ac6204bd7548b8c191923166af82bd119ae3ac6d775354d56ed0dbe54bba3d';
const HASH_WHATS_NEW = 'd889c8c936ab192af8ced595427f5ba2acdf63478fdc0a181c8d477f8322630e';
const HASH_RECENT_SEARCHES = '167ce429fb79589360d2f75a6f63eb71a08a68c8cf833f70ec291742e01cb4cc';
const HASH_SEARCH_SUGGESTIONS = '384b40abf8539c17d0627bc004f87b92b98bead65ff7173f68895633c66b1c06';

function _cleanSpotifyId(raw) {
  const s = String(raw || '').trim();
  if (!s) return '';
  return s.includes(':') ? s.split(':').pop() : s;
}

function _randomHex8() {
  const hex = '0123456789abcdef';
  let out = '';
  for (let i = 0; i < 16; i++) {
    out += hex[Math.floor(Math.random() * 16)];
  }
  return out;
}

function _encodeFolderName(name) {
  const collapsed = String(name || '').trim().replace(/\s+/g, ' ');
  return encodeURIComponent(collapsed).replace(/%20/g, '+');
}

function _folderHash(folderUri) {
  const s = String(folderUri || '');
  const idx = s.lastIndexOf(':folder:');
  if (idx >= 0) return s.slice(idx + 8);
  const parts = s.split(':');
  return parts.length >= 5 ? parts[4] : s;
}

function _rootlistRefUri(uri) {
  const s = String(uri || '');
  if (s.indexOf(':folder:') >= 0) {
    return 'spotify:start-group:' + _folderHash(s);
  }
  return s;
}

function _applyRootlistPosition(target, position) {
  const pos = position || { moveType: 'top' };
  const mt = String(pos.moveType || 'top').toLowerCase();
  if (mt === 'bottom') {
    target.addLast = true;
  } else if (mt === 'beforeuri' && pos.targetUri) {
    target.addBeforeItem = { uri: _rootlistRefUri(pos.targetUri), attributes: {} };
  } else if (mt === 'afteruri' && pos.targetUri) {
    target.addAfterItem = { uri: _rootlistRefUri(pos.targetUri), attributes: {} };
  } else {
    target.addFirst = true;
  }
}

function _listChangesBody(ops) {
  return {
    deltas: [
      {
        ops: ops,
        info: { source: { client: 'WEBPLAYER' } }
      }
    ],
    wantResultingRevisions: false,
    wantSyncResult: false,
    nonces: []
  };
}

async function _postRootlistChanges(username, body) {
  const res = await fetchSpClient('/playlist/v2/user/' + encodeURIComponent(username) + '/rootlist/changes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error('rootlist/changes failed: ' + res.status);
  }
  return res;
}

async function _postPlaylistChanges(playlistId, body) {
  const cleanId = _cleanSpotifyId(playlistId);
  const res = await fetchSpClient('/playlist/v2/playlist/' + encodeURIComponent(cleanId) + '/changes', {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body)
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error('playlist/changes failed: ' + res.status);
  }
  return res;
}

async function savePlaylist(playlistId) {
  const cleanId = _cleanSpotifyId(playlistId);
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('Cannot save playlist: User not found');
  const ts = String(Date.now());
  await _postRootlistChanges(user.id, _listChangesBody([
    {
      kind: 'ADD',
      add: {
        addFirst: true,
        items: [{ uri: 'spotify:playlist:' + cleanId, attributes: { timestamp: ts } }]
      }
    }
  ]));
  return true;
}

async function unsavePlaylist(playlistId) {
  const cleanId = _cleanSpotifyId(playlistId);
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('Cannot remove playlist: User not found');
  await _postRootlistChanges(user.id, _listChangesBody([
    {
      kind: 'REM',
      rem: {
        itemsAsKey: true,
        items: [{ uri: 'spotify:playlist:' + cleanId }]
      }
    }
  ]));
  return true;
}

async function setPlaylistPublic(playlistId, isPublic) {
  const cleanId = _cleanSpotifyId(playlistId);
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('Cannot update playlist visibility: User not found');
  await _postRootlistChanges(user.id, _listChangesBody([
    {
      kind: 'UPDATE_ITEM_ATTRIBUTES',
      updateItemAttributes: {
        newAttributes: { values: { public: !!isPublic } },
        item: { uri: 'spotify:playlist:' + cleanId }
      }
    }
  ]));
  return true;
}

async function movePlaylistItems(playlistId, uids, position) {
  const cleanId = _cleanSpotifyId(playlistId);
  if (!Array.isArray(uids) || uids.length === 0) return true;
  const pos = position || { moveType: 'BOTTOM_OF_PLAYLIST', fromUid: null };
  await queryGraphQL(
    'moveItemsInPlaylist',
    PLAYLIST_MUTATION_HASH,
    {
      newPosition: {
        moveType: pos.moveType || 'BOTTOM_OF_PLAYLIST',
        fromUid: pos.fromUid || null
      },
      playlistUri: 'spotify:playlist:' + cleanId,
      uids: uids
    }
  );
  return true;
}

async function createFolder(options = {}) {
  const name = String(options.name || '').trim();
  if (!name) throw new Error('Folder name cannot be empty');
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  const hash = _randomHex8();
  const folderUri = 'spotify:user:' + user.id + ':folder:' + hash;
  const encoded = _encodeFolderName(name);
  const ts = String(Date.now());
  const add = {
    items: [
      { uri: 'spotify:start-group:' + hash + ':' + encoded, attributes: { timestamp: ts } },
      { uri: 'spotify:end-group:' + hash, attributes: { timestamp: ts } }
    ]
  };
  _applyRootlistPosition(add, options.position);
  await _postRootlistChanges(user.id, _listChangesBody([{ kind: 'ADD', add: add }]));
  return folderUri;
}

async function renameFolder(folderId, newName) {
  const cleanName = String(newName || '').trim();
  if (!cleanName) throw new Error('Folder name cannot be empty');
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  const hash = _folderHash(folderId);
  const baseline = 'spotify:start-group:' + hash;
  const newStart = baseline + ':' + _encodeFolderName(cleanName);
  const tempStart = 'spotify:start-group:' + _randomHex8() + ':' + _encodeFolderName(cleanName);
  const ts = String(Date.now());
  await _postRootlistChanges(user.id, _listChangesBody([
    {
      kind: 'ADD',
      add: {
        addBeforeItem: { uri: baseline, attributes: {} },
        items: [{ uri: tempStart, attributes: { timestamp: ts } }]
      }
    },
    { kind: 'REM', rem: { itemsAsKey: true, items: [{ uri: baseline }] } },
    {
      kind: 'ADD',
      add: {
        addBeforeItem: { uri: tempStart, attributes: {} },
        items: [{ uri: newStart, attributes: { timestamp: ts } }]
      }
    },
    { kind: 'REM', rem: { itemsAsKey: true, items: [{ uri: tempStart }] } }
  ]));
  return true;
}

async function deleteFolder(folderId) {
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  const hash = _folderHash(folderId);
  const rootRes = await fetchSpClient('/playlist/v2/user/' + encodeURIComponent(user.id) + '/rootlist?format=json');
  if (rootRes.status !== 200) throw new Error('rootlist fetch failed: ' + rootRes.status);
  const root = await rootRes.json();
  const items = (root && root.contents && Array.isArray(root.contents.items)) ? root.contents.items : [];
  const startPrefix = 'spotify:start-group:' + hash;
  let startIdx = -1;
  for (let i = 0; i < items.length; i++) {
    const u = items[i] && items[i].uri ? String(items[i].uri) : '';
    if (u === startPrefix || u.indexOf(startPrefix + ':') === 0) {
      startIdx = i;
      break;
    }
  }
  if (startIdx < 0) throw new Error('Folder start marker not found');
  const endUri = 'spotify:end-group:' + hash;
  let endIdx = -1;
  for (let i = startIdx; i < items.length; i++) {
    if (items[i] && items[i].uri === endUri) {
      endIdx = i;
      break;
    }
  }
  if (endIdx < 0) throw new Error('Folder end marker not found');
  const body = {
    baseRevision: root.revision,
    deltas: [
      {
        ops: [{ kind: 'REM', rem: { fromIndex: startIdx, length: endIdx - startIdx + 1 } }],
        info: { source: { client: 'WEBPLAYER' } }
      }
    ],
    wantResultingRevisions: false,
    wantSyncResult: false,
    nonces: []
  };
  await _postRootlistChanges(user.id, body);
  return true;
}

async function moveInRootlist(uris, position) {
  if (!Array.isArray(uris) || uris.length === 0) return true;
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  const mov = {
    items: uris.map(u => ({ uri: u, attributes: {} }))
  };
  _applyRootlistPosition(mov, position);
  await _postRootlistChanges(user.id, _listChangesBody([{ kind: 'MOV', mov: mov }]));
  return true;
}

async function followUser(userId) {
  const cleanId = _cleanSpotifyId(userId);
  await queryGraphQL('followUsers', HASH_USER_FOLLOW, { usernames: [cleanId] });
  return true;
}

async function unfollowUser(userId) {
  const cleanId = _cleanSpotifyId(userId);
  await queryGraphQL('unfollowUsers', HASH_USER_FOLLOW, { usernames: [cleanId] });
  return true;
}

async function isFollowingUsers(userIds) {
  if (!Array.isArray(userIds) || userIds.length === 0) return {};
  const uris = userIds.map(id => 'spotify:user:' + _cleanSpotifyId(id));
  const data = await queryGraphQL('isFollowingUsers', HASH_USER_FOLLOW, { uris: uris });
  const users = (data && data.data && Array.isArray(data.data.users)) ? data.data.users : [];
  const out = {};
  for (let i = 0; i < users.length; i++) {
    const u = users[i];
    if (!u || !u.uri) continue;
    out[_cleanSpotifyId(u.uri)] = !!u.following;
  }
  return out;
}

async function editUserProfile(options = {}) {
  const name = options && typeof options.displayName === 'string' ? options.displayName.trim() : '';
  if (!name) throw new Error('Display name cannot be empty');
  const user = await getUserProfile();
  if (!user || !user.id) throw new Error('User not found');
  const paths = new SimpleProtoWriter();
  paths.writeString(1, 'name');
  const value = new SimpleProtoWriter();
  value.writeString(1, name);
  const profile = new SimpleProtoWriter();
  profile.writeMessage(2, value);
  const body = new SimpleProtoWriter();
  body.writeMessage(1, paths);
  body.writeMessage(2, profile);
  const res = await fetchSpClient('/identity/v3/user/username/' + encodeURIComponent(user.id), {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-protobuf', 'Accept': 'application/json' },
    body: new Uint8Array(body.buffer)
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error('editUserProfile failed: ' + res.status);
  }
  return true;
}

async function _isBlockingUser(userId) {
  try {
    const me = await getUserProfile();
    if (!me || !me.id) return false;
    const cleanId = _cleanSpotifyId(userId);
    const res = await fetchSpClient(
      '/socialgraph/v4/' + encodeURIComponent(me.id) + '/is-blocking/' + encodeURIComponent(cleanId),
      { headers: { 'Accept': 'application/x-protobuf' } }
    );
    if (res.status !== 200) return false;
    if (typeof res.arrayBuffer === 'function') {
      const buf = new Uint8Array(await res.arrayBuffer());
      return buf.length >= 2 && buf[0] === 8 && buf[1] === 1;
    }
    return false;
  } catch (_) {
    return false;
  }
}

async function blockUser(userId) {
  const me = await getUserProfile();
  if (!me || !me.id) throw new Error('User not found');
  const cleanId = _cleanSpotifyId(userId);
  const res = await fetchSpClient(
    '/socialgraph/v4/' + encodeURIComponent(me.id) + '/is-blocking/' + encodeURIComponent(cleanId),
    { method: 'POST' }
  );
  if (res.status < 200 || res.status >= 300) {
    throw new Error('blockUser failed: ' + res.status);
  }
  return true;
}

async function unblockUser(userId) {
  const me = await getUserProfile();
  if (!me || !me.id) throw new Error('User not found');
  const cleanId = _cleanSpotifyId(userId);
  const res = await fetchSpClient(
    '/socialgraph/v4/' + encodeURIComponent(me.id) + '/is-blocking/' + encodeURIComponent(cleanId),
    { method: 'DELETE' }
  );
  if (res.status < 200 || res.status >= 300) {
    throw new Error('unblockUser failed: ' + res.status);
  }
  return true;
}

async function _isActivityHidden(userId) {
  try {
    const cleanId = _cleanSpotifyId(userId);
    const res = await fetchSpClient('/listening-activity/v1/hidden/state', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ username: cleanId })
    });
    if (res.status !== 200) return null;
    const json = await res.json();
    if (typeof json.isHidden === 'boolean') return json.isHidden;
    if (typeof json.hidden === 'boolean') return json.hidden;
    return null;
  } catch (_) {
    return null;
  }
}

async function setUserActivityHidden(userId, hidden) {
  const cleanId = _cleanSpotifyId(userId);
  const res = await fetchSpClient('/listening-activity/v1/hide', {
    method: 'PUT',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ username: cleanId, hide: !!hidden })
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error('setUserActivityHidden failed: ' + res.status);
  }
  return true;
}

async function getIgnoredTrackIds() {
  try {
    const me = await getUserProfile();
    if (!me || !me.id) return [];
    const body = new SimpleProtoWriter();
    body.writeString(1, me.id);
    body.writeString(2, 'ignoreinrecs');
    body.writeInt32(4, 300);
    const res = await fetchSpClient('/collection/v2/paging', {
      method: 'POST',
      headers: { 'Content-Type': 'application/protobuf', 'Accept': 'application/protobuf' },
      body: new Uint8Array(body.buffer)
    });
    if (res.status !== 200 || typeof res.arrayBuffer !== 'function') return [];
    const bytes = new Uint8Array(await res.arrayBuffer());
    const text = [];
    let str = '';
    for (let i = 0; i < bytes.length; i++) {
      const b = bytes[i];
      if (b >= 32 && b < 127) {
        str += String.fromCharCode(b);
      } else {
        if (str.indexOf('spotify:track:') >= 0) {
          const match = str.match(/spotify:track:[A-Za-z0-9]+/);
          if (match) text.push(_cleanSpotifyId(match[0]));
        }
        str = '';
      }
    }
    if (str.indexOf('spotify:track:') >= 0) {
      const match = str.match(/spotify:track:[A-Za-z0-9]+/);
      if (match) text.push(_cleanSpotifyId(match[0]));
    }
    return Array.from(new Set(text));
  } catch (_) {
    return [];
  }
}

async function setTrackExcludedFromTaste(trackId, excluded) {
  const me = await getUserProfile();
  if (!me || !me.id) throw new Error('User not found');
  const cleanId = _cleanSpotifyId(trackId);
  const nowSec = Math.floor(Date.now() / 1000);
  const item = new SimpleProtoWriter();
  item.writeString(1, 'spotify:track:' + cleanId);
  item.writeInt32(2, nowSec);
  item.writeInt32(3, excluded ? 0 : 1);
  const body = new SimpleProtoWriter();
  body.writeString(1, me.id);
  body.writeString(2, 'ignoreinrecs');
  body.writeMessage(3, item);
  body.writeString(4, _randomHex8());
  const res = await fetchSpClient('/collection/v2/write', {
    method: 'POST',
    headers: { 'Content-Type': 'application/protobuf', 'Accept': 'application/protobuf' },
    body: new Uint8Array(body.buffer)
  });
  if (res.status < 200 || res.status >= 300) {
    throw new Error('setTrackExcludedFromTaste failed: ' + res.status);
  }
  return true;
}

async function getEditablePlaylistIds() {
  try {
    const ids = [];
    const seen = new Set();
    const limit = 200;
    let offset = 0;
    const maxItems = 5000;
    while (offset < maxItems) {
      const data = await queryGraphQL('editablePlaylists', HASH_EDITABLE_PLAYLISTS, {
        offset: offset,
        limit: limit
      });
      const container = data && data.data && data.data.me && data.data.me.editablePlaylists;
      const raw = (container && Array.isArray(container.items)) ? container.items : [];
      for (let i = 0; i < raw.length; i++) {
        const it = raw[i];
        const uri = (it && (it.uri || (it.data && it.data.uri))) || '';
        const id = _cleanSpotifyId(uri);
        if (id && !seen.has(id)) {
          seen.add(id);
          ids.push(id);
        }
      }
      const total = (container && typeof container.totalCount === 'number')
        ? container.totalCount
        : null;
      if (raw.length < limit) break;
      offset += raw.length;
      if (total !== null && offset >= total) break;
    }
    return ids;
  } catch (e) {
    console.warn('[Spotify/Metadata] getEditablePlaylistIds fallback: ' + e);
    return [];
  }
}

async function playlistPermissions(playlistId, context = {}) {
  const cleanId = _cleanSpotifyId(playlistId);
  const isSystem = cleanId === 'liked_songs' || isSpotifyDjUri(cleanId);
  if (isSystem) {
    return {
      is_owner: false,
      is_collaborator: false,
      in_library: true,
      is_pinned: !!context.is_pinned,
      is_public: false,
      is_system: true,
      is_local: false,
      is_remote_backed: true,
      can_save_to_library: false,
      can_remove_from_library: false,
      can_delete: false,
      can_edit_details: false,
      can_change_visibility: false,
      can_change_cover: true,
      can_add_tracks: false,
      can_remove_tracks: false,
      can_reorder_tracks: false,
      can_pin: true,
      can_move_to_folder: false,
      can_share: false
    };
  }

  let user = null;
  try { user = await getUserProfile(); } catch (_) {}
  const myId = user && user.id ? String(user.id).toLowerCase() : '';
  const ownerId = context.owner_id ? String(context.owner_id).toLowerCase() : '';
  let isOwner = !!(myId && ownerId && myId === ownerId);
  let isCollaborator = false;
  let inLibrary = !!context.in_library;
  let isPublic = typeof context.is_public === 'boolean' ? context.is_public : null;

  try {
    const permData = await queryGraphQL('playlistPermissions', HASH_PLAYLIST_PERMISSIONS, {
      uri: 'spotify:playlist:' + cleanId
    });
    const pl = permData && permData.data && permData.data.playlistV2;
    if (pl) {
      const level = String(pl.basePermission || '').toUpperCase();
      if (level) isPublic = level !== 'BLOCKED';

      const caps = pl.currentUserCapabilities || null;
      if (caps) {
        if (caps.canAdministratePermissions === true) isOwner = true;
        if (caps.canEditItems === true && !isOwner) isCollaborator = true;
        if (caps.canCancelMembership === true) inLibrary = true;
      }

      const members = (pl.members && Array.isArray(pl.members.items)) ? pl.members.items : [];
      if (myId && members.length > 0) {
        for (let i = 0; i < members.length; i++) {
          const m = members[i];
          if (!m) continue;
          const uData = (m.user && m.user.data) || m.data || null;
          const mId = String((uData && (uData.username || uData.id || _cleanSpotifyId(uData.uri))) || '').toLowerCase();
          if (mId && mId === myId) {
            if (m.isOwner === true) isOwner = true;
            const pLevel = String(m.permissionLevel || '').toUpperCase();
            if ((pLevel === 'CONTRIBUTOR' || pLevel === 'ADMIN') && !isOwner) {
              isCollaborator = true;
            }
            inLibrary = true;
            break;
          }
        }
      }

      const perms = pl.permissions || pl.viewerPermissions || {};
      if (perms.isOwner === true) isOwner = true;
      if (perms.canEditItems === true && !isOwner) isCollaborator = true;
      if (typeof perms.inLibrary === 'boolean') inLibrary = perms.inLibrary;

      const oData = (pl.ownerV2 && pl.ownerV2.data) || null;
      if (oData && myId) {
        const remoteOwner = String(oData.username || oData.id || _cleanSpotifyId(oData.uri) || '').toLowerCase();
        if (remoteOwner) isOwner = remoteOwner === myId;
      }
    }
  } catch (_) {}

  try {
    const saved = await checkEntitiesSaved(['spotify:playlist:' + cleanId]);
    const savedVal = saved['spotify:playlist:' + cleanId];
    if (savedVal === true) {
      inLibrary = true;
    } else if (savedVal === false && !context.in_library && !isOwner && !isCollaborator) {
      inLibrary = false;
    }
  } catch (_) {}

  if (isOwner) inLibrary = true;

  const out = {
    is_owner: isOwner,
    is_collaborator: isCollaborator,
    in_library: inLibrary || isOwner,
    is_pinned: !!context.is_pinned,
    is_system: false,
    is_local: false,
    is_remote_backed: true,
    can_save_to_library: !isOwner && !inLibrary,
    can_remove_from_library: !isOwner && inLibrary,
    can_delete: isOwner,
    can_edit_details: isOwner,
    can_change_visibility: isOwner,
    can_change_cover: true,
    can_add_tracks: isOwner || isCollaborator,
    can_remove_tracks: isOwner || isCollaborator,
    can_reorder_tracks: isOwner || isCollaborator,
    can_pin: isOwner || inLibrary,
    can_move_to_folder: isOwner || inLibrary,
    can_share: true
  };
  if (typeof isPublic === 'boolean') out.is_public = isPublic;
  return out;
}

async function albumPermissions(albumId, context = {}) {
  const cleanId = _cleanSpotifyId(albumId);
  let inLibrary = !!context.in_library;
  try {
    const saved = await checkEntitiesSaved(['spotify:album:' + cleanId]);
    if (typeof saved['spotify:album:' + cleanId] === 'boolean') {
      inLibrary = saved['spotify:album:' + cleanId];
    }
  } catch (_) {}
  return {
    in_library: inLibrary,
    is_pinned: !!context.is_pinned,
    can_save_to_library: !inLibrary,
    can_remove_from_library: inLibrary,
    can_pin: inLibrary,
    can_add_to_playlist: true,
    can_share: true
  };
}

async function artistPermissions(artistId, context = {}) {
  const cleanId = _cleanSpotifyId(artistId);
  let isFollowing = !!context.is_following;
  try {
    const saved = await checkEntitiesSaved(['spotify:artist:' + cleanId]);
    if (typeof saved['spotify:artist:' + cleanId] === 'boolean') {
      isFollowing = saved['spotify:artist:' + cleanId];
    }
  } catch (_) {}
  return {
    is_following: isFollowing,
    is_pinned: !!context.is_pinned,
    is_blocked: !!context.is_blocked,
    can_follow: !isFollowing,
    can_unfollow: isFollowing,
    can_pin: isFollowing,
    can_block: true,
    can_radio: true,
    can_share: true
  };
}

async function userPermissions(userId, context = {}) {
  const cleanId = _cleanSpotifyId(userId);
  let me = null;
  try { me = await getUserProfile(); } catch (_) {}
  const isSelf = !!(me && me.id && String(me.id).toLowerCase() === cleanId.toLowerCase());
  let isFollowing = !!context.is_following;
  let isBlocked = !!context.is_blocked;
  let isActivityHidden = typeof context.is_activity_hidden === 'boolean' ? context.is_activity_hidden : null;

  if (!isSelf) {
    try {
      const fMap = await isFollowingUsers([cleanId]);
      if (typeof fMap[cleanId] === 'boolean') isFollowing = fMap[cleanId];
    } catch (_) {}
    isBlocked = await _isBlockingUser(cleanId);
    isActivityHidden = await _isActivityHidden(cleanId);
  }

  const out = {
    is_self: isSelf,
    is_following: isFollowing,
    is_blocked: isBlocked,
    can_edit_profile: isSelf,
    can_follow: !isSelf && !isFollowing,
    can_unfollow: !isSelf && isFollowing,
    can_block: !isSelf,
    can_hide_activity: !isSelf && isActivityHidden !== null,
    can_share: true
  };
  if (typeof isActivityHidden === 'boolean') out.is_activity_hidden = isActivityHidden;
  return out;
}

async function trackPermissions(trackId, context = {}) {
  const cleanId = _cleanSpotifyId(trackId);
  const isNarration = !!context.is_narration;
  let isLiked = !!context.is_liked;
  if (!isNarration) {
    try {
      const status = await getCuratedStatus([cleanId]);
      if (typeof status[cleanId] === 'boolean') isLiked = status[cleanId];
    } catch (_) {}
  }
  return {
    is_liked: isLiked,
    is_excluded_from_taste: !!context.is_excluded_from_taste,
    is_local: false,
    is_narration: isNarration,
    can_like: !isNarration && !isLiked,
    can_unlike: !isNarration && isLiked,
    can_add_to_playlist: !isNarration,
    can_remove_from_playlist: !!context.can_remove_from_playlist,
    can_reorder_in_playlist: !!context.can_reorder_in_playlist,
    can_exclude_from_taste: !isNarration,
    can_view_credits: !isNarration,
    can_radio: !isNarration,
    can_share: !isNarration
  };
}

async function showPermissions(showId, context = {}) {
  const cleanId = _cleanSpotifyId(showId);
  let inLibrary = !!context.in_library;
  try {
    const saved = await checkEntitiesSaved(['spotify:show:' + cleanId]);
    if (typeof saved['spotify:show:' + cleanId] === 'boolean') {
      inLibrary = saved['spotify:show:' + cleanId];
    }
  } catch (_) {}
  return {
    in_library: inLibrary,
    is_pinned: !!context.is_pinned,
    can_save_to_library: !inLibrary,
    can_remove_from_library: inLibrary,
    can_pin: inLibrary,
    can_share: true
  };
}

async function episodePermissions(episodeId, context = {}) {
  const cleanId = _cleanSpotifyId(episodeId);
  const isVideoOnly = !!context.is_video_only;
  let inLibrary = !!context.in_library;
  try {
    const saved = await checkEntitiesSaved(['spotify:episode:' + cleanId]);
    if (typeof saved['spotify:episode:' + cleanId] === 'boolean') {
      inLibrary = saved['spotify:episode:' + cleanId];
    }
  } catch (_) {}
  return {
    in_library: inLibrary,
    is_finished: !!context.is_finished,
    is_video_only: isVideoOnly,
    can_save_to_library: !inLibrary,
    can_remove_from_library: inLibrary,
    can_play: !isVideoOnly,
    can_mark_played: true,
    can_add_to_playlist: !isVideoOnly,
    can_share: true
  };
}

async function folderPermissions(folderId, context = {}) {
  const isRemote = !!context.is_remote || String(folderId || '').indexOf(':folder:') >= 0;
  return {
    is_remote: isRemote,
    is_pinned: !!context.is_pinned,
    can_rename: true,
    can_delete: true,
    can_pin: true,
    can_change_thumbnail: true,
    can_move_items: true
  };
}

async function getEntityPermissions(type, id, context = {}) {
  const t = String(type || '').toLowerCase();
  if (t === 'playlist') return await playlistPermissions(id, context);
  if (t === 'album') return await albumPermissions(id, context);
  if (t === 'artist') return await artistPermissions(id, context);
  if (t === 'user') return await userPermissions(id, context);
  if (t === 'track' || t === 'song') return await trackPermissions(id, context);
  if (t === 'show') return await showPermissions(id, context);
  if (t === 'episode') return await episodePermissions(id, context);
  if (t === 'folder') return await folderPermissions(id, context);
  return null;
}

async function getRadioPlaylistId(type, id) {
  const cleanType = String(type || 'track').toLowerCase();
  const cleanId = _cleanSpotifyId(id);
  const seed = 'spotify:' + cleanType + ':' + cleanId;
  const res = await fetchSpClient('/inspiredby-mix/v2/seed_to_playlist/' + seed + '?response-format=json');
  if (res.status !== 200) return null;
  const data = await res.json();
  const items = data && data.mediaItems;
  if (!Array.isArray(items) || items.length === 0) return null;
  const uri = items[0] && items[0].uri ? String(items[0].uri) : '';
  return uri ? _cleanSpotifyId(uri) : null;
}

async function getTrackCredits(trackId) {
  const cleanId = _cleanSpotifyId(trackId);
  const groups = [];
  const groupIndex = Object.create(null);
  const sources = [];
  const seenSources = Object.create(null);

  function addPersonToGroup(groupName, person) {
    if (!person || !person.name) return;
    const key = String(groupName || 'Credits');
    if (groupIndex[key] === undefined) {
      groupIndex[key] = groups.length;
      groups.push({ name: key, people: [] });
    }
    const bucket = groups[groupIndex[key]].people;
    const dup = bucket.some(
      (p) => p.name === person.name && p.role === person.role && p.uri === person.uri
    );
    if (!dup) bucket.push(person);
  }

  function addSourceName(raw) {
    const name = typeof raw === 'string' ? raw.trim() : (raw && typeof raw.name === 'string' ? raw.name.trim() : '');
    if (!name || seenSources[name]) return;
    seenSources[name] = true;
    sources.push(name);
  }

  try {
    const data = await queryGraphQL('queryTrackCreditsGroupedModal', HASH_TRACK_CREDITS, {
      trackUri: 'spotify:track:' + cleanId
    });
    const trait = data && data.data && data.data.trackUnion && data.data.trackUnion.creditsTrait;
    if (trait) {
      const contributorItems = trait.contributors && Array.isArray(trait.contributors.items)
        ? trait.contributors.items
        : null;
      if (contributorItems) {
        for (let i = 0; i < contributorItems.length; i++) {
          const item = contributorItems[i];
          if (!item || !item.name) continue;
          const uri = (typeof item.uri === 'string' && item.uri.length > 0) ? item.uri : null;
          const groupName = (item.roleGroup && typeof item.roleGroup.name === 'string' && item.roleGroup.name)
            ? item.roleGroup.name
            : 'Credits';
          addPersonToGroup(groupName, {
            name: String(item.name),
            role: item.role ? String(item.role) : '',
            uri: uri,
            artist_id: uri && uri.indexOf(':artist:') >= 0 ? _cleanSpotifyId(uri) : null
          });
        }
      } else {
        const rawGroups = trait.roleGroups || trait.groups || [];
        for (let i = 0; i < rawGroups.length; i++) {
          const g = rawGroups[i];
          if (!g) continue;
          const rawPeople = g.contributors || g.people || g.credits || [];
          const groupName = g.name || g.title || 'Credits';
          for (let j = 0; j < rawPeople.length; j++) {
            const p = rawPeople[j];
            if (!p) continue;
            const name = p.name || (p.artist && p.artist.profile && p.artist.profile.name) || '';
            if (!name) continue;
            const uri = p.uri || (p.artist && p.artist.uri) || null;
            addPersonToGroup(groupName, {
              name: String(name),
              role: p.role || p.roleTitle || '',
              uri: uri,
              artist_id: uri && uri.indexOf(':artist:') >= 0 ? _cleanSpotifyId(uri) : null
            });
          }
        }
      }

      if (trait.sources && Array.isArray(trait.sources.items)) {
        for (let i = 0; i < trait.sources.items.length; i++) {
          addSourceName(trait.sources.items[i]);
        }
      } else if (Array.isArray(trait.sources)) {
        for (let i = 0; i < trait.sources.length; i++) {
          addSourceName(trait.sources[i]);
        }
      }
    }
  } catch (e) {
    console.warn('[Spotify/Metadata] queryTrackCreditsGroupedModal failed: ' + e);
  }

  if (groups.length === 0) {
    try {
      const res = await fetchSpClient('/track-credits-view/v0/experimental/' + cleanId + '/credits');
      if (res && res.status === 200) {
        const fallback = await res.json();
        const roleCredits = fallback && Array.isArray(fallback.roleCredits) ? fallback.roleCredits : [];
        for (let i = 0; i < roleCredits.length; i++) {
          const rc = roleCredits[i];
          if (!rc) continue;
          const roleTitle = rc.roleTitle ? String(rc.roleTitle) : 'Credits';
          const artists = Array.isArray(rc.artists) ? rc.artists : [];
          for (let j = 0; j < artists.length; j++) {
            const a = artists[j];
            if (!a || !a.name) continue;
            const uri = (typeof a.uri === 'string' && a.uri.length > 0) ? a.uri : null;
            addPersonToGroup(roleTitle, {
              name: String(a.name),
              role: roleTitle,
              uri: uri,
              artist_id: uri && uri.indexOf(':artist:') >= 0 ? _cleanSpotifyId(uri) : null
            });
          }
        }
        const sourceNames = fallback && Array.isArray(fallback.sourceNames) ? fallback.sourceNames : [];
        for (let i = 0; i < sourceNames.length; i++) {
          addSourceName(sourceNames[i]);
        }
      }
    } catch (e) {
      console.warn('[Spotify/Metadata] track-credits-view fallback failed: ' + e);
    }
  }

  return { groups: groups, sources: sources };
}

const _friendsProfileCache = new Map();
const _friendsTrackCache = new Map();
const _FRIENDS_CACHE_MAX = 512;

function _normalizeSpotifyImageUrl(raw) {
  if (!raw) return '';
  if (typeof raw === 'string') {
    let url = raw.trim();
    if (!url) return '';
    if (url.indexOf('spotify:image:') === 0) {
      url = 'https://i.scdn.co/image/' + url.slice('spotify:image:'.length);
    } else if (url.indexOf('http://') === 0) {
      url = 'https://' + url.slice('http://'.length);
    }
    return url;
  }
  const extracted = extractImageUrl(raw);
  return extracted ? _normalizeSpotifyImageUrl(extracted) : '';
}

function _cacheSetBounded(map, key, val) {
  if (map.size >= _FRIENDS_CACHE_MAX) map.clear();
  map.set(key, val);
}

function _latestPerFriend(items) {
  const map = new Map();
  for (let i = 0; i < items.length; i++) {
    const it = items[i];
    const prev = map.get(it.user_id);
    if (!prev || it.timestamp_ms > prev.timestamp_ms || (it.timestamp_ms === prev.timestamp_ms && it.is_playing && !prev.is_playing)) {
      map.set(it.user_id, it);
    }
  }
  const out = Array.from(map.values());
  out.sort((a, b) => (Number(b.is_playing) - Number(a.is_playing)) || (b.timestamp_ms - a.timestamp_ms));
  return out;
}

async function getFriendsActivity() {
  // Primary: live listening activity feed (raw entries lack names/covers; enrich below like rustify)
  try {
    const res = await fetchSpClient('/listening-activity/v1/feed', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ unused: true, resultLimit: 100 })
    });
    if (res.status === 200) {
      const json = await res.json();
      const entities = Array.isArray(json.entities) ? json.entities : [];
      const entries = [];
      for (let i = 0; i < entities.length; i++) {
        const entity = entities[i] && (entities[i].userEntity || entities[i].followEntity);
        if (!entity || !entity.uri) continue;
        const userUri = String(entity.uri);
        if (userUri.indexOf('spotify:user:') !== 0) continue;
        const activity = entity.activity;
        if (!activity || !activity.entityUri) continue;
        const trackUri = String(activity.entityUri);
        const ts = typeof activity.timestamp === 'number'
          ? activity.timestamp
          : (Date.parse(String(activity.timestamp || '')) || 0);
        const uid = _cleanSpotifyId(userUri);
        const tid = _cleanSpotifyId(trackUri);
        entries.push({
          user_id: uid,
          source: 'spotify',
          user_name: entity.name || '',
          avatar_url: _normalizeSpotifyImageUrl(entity.image || entity.avatar || entity.imageUrl),
          timestamp_ms: ts,
          is_playing: !!activity.isPlaying,
          track_id: tid,
          track_uri: trackUri,
          track_title: activity.name || activity.title || '',
          artist_name: activity.artistName || '',
          artist_id: activity.artistUri ? _cleanSpotifyId(activity.artistUri) : '',
          cover_url: _normalizeSpotifyImageUrl(activity.coverArt || activity.image || activity.imageUrl)
        });
      }

      const latest = _latestPerFriend(entries);
      if (latest.length > 0) {
        // 1. Batch-enrich missing tracks via getTracks (chunks of 50)
        const missingTrackIds = [];
        const seenTrack = new Set();
        for (let i = 0; i < latest.length; i++) {
          const e = latest[i];
          if (e.track_uri.indexOf('spotify:track:') !== 0) continue;
          const cached = _friendsTrackCache.get(e.track_id);
          if (cached) continue;
          if (!e.track_title || !e.cover_url || !e.artist_name) {
            if (!seenTrack.has(e.track_id)) {
              seenTrack.add(e.track_id);
              missingTrackIds.push(e.track_id);
            }
          }
        }
        for (let i = 0; i < missingTrackIds.length; i += 50) {
          const chunk = missingTrackIds.slice(i, i + 50);
          try {
            const tracks = await getTracks(chunk);
            if (Array.isArray(tracks)) {
              for (let j = 0; j < tracks.length; j++) {
                const t = tracks[j];
                if (!t || !t.id) continue;
                const tid = _cleanSpotifyId(t.id);
                const artists = Array.isArray(t.artists) ? t.artists : [];
                const artistName = artists.map(a => a && a.name ? a.name : '').filter(Boolean).join(', ');
                const artistId = (artists[0] && artists[0].id) ? _cleanSpotifyId(artists[0].id) : '';
                const coverUrl = _normalizeSpotifyImageUrl(t.thumbnail_url || t.thumbnailUrl || (t.album && t.album.thumbnail_url));
                _cacheSetBounded(_friendsTrackCache, tid, {
                  title: t.title || '',
                  artistName: artistName,
                  artistId: artistId,
                  coverUrl: coverUrl
                });
              }
            }
          } catch (_) {}
        }

        // 2. Enrich missing user profiles via getUserProfileView (parallel batches of 6)
        const missingUserIds = [];
        const seenUser = new Set();
        for (let i = 0; i < latest.length; i++) {
          const e = latest[i];
          if (_friendsProfileCache.has(e.user_id)) continue;
          if (!e.user_name || e.user_name === e.user_id || !e.avatar_url) {
            if (!seenUser.has(e.user_id)) {
              seenUser.add(e.user_id);
              missingUserIds.push(e.user_id);
            }
          }
        }
        for (let i = 0; i < missingUserIds.length; i += 6) {
          const batch = missingUserIds.slice(i, i + 6);
          await Promise.all(batch.map(async (uid) => {
            try {
              const p = await getUserProfileView(uid, {
                playlistLimit: 0,
                artistLimit: 0,
                episodeLimit: 0
              });
              if (p) {
                _cacheSetBounded(_friendsProfileCache, uid, {
                  name: p.display_name || p.displayName || p.name || '',
                  avatarUrl: _normalizeSpotifyImageUrl(p.avatar_url || p.avatarUrl || p.image)
                });
              }
            } catch (_) {}
          }));
        }

        return latest.map(e => {
          const prof = _friendsProfileCache.get(e.user_id);
          const trk = _friendsTrackCache.get(e.track_id);
          const resolvedName = (e.user_name && e.user_name !== e.user_id)
            ? e.user_name
            : ((prof && prof.name) ? prof.name : e.user_id);
          return {
            user_id: e.user_id,
            source: 'spotify',
            user_name: resolvedName,
            avatar_url: e.avatar_url || (prof && prof.avatarUrl) || '',
            timestamp_ms: e.timestamp_ms,
            is_playing: e.is_playing,
            track_id: e.track_id,
            track_title: e.track_title || (trk && trk.title) || '',
            artist_name: e.artist_name || (trk && trk.artistName) || '',
            artist_id: e.artist_id || (trk && trk.artistId) || '',
            cover_url: e.cover_url || (trk && trk.coverUrl) || ''
          };
        });
      }
    }
  } catch (_) {}

  // Fallback: legacy buddylist endpoint (already carries names, songs, and covers)
  try {
    const res = await fetchSpClient('/presence-view/v1/buddylist');
    if (res.status !== 200) return [];
    const json = await res.json();
    const friends = Array.isArray(json.friends) ? json.friends : [];
    const out = [];
    for (let i = 0; i < friends.length; i++) {
      const f = friends[i];
      if (!f || !f.user || !f.track) continue;
      out.push({
        user_id: _cleanSpotifyId(f.user.uri),
        source: 'spotify',
        user_name: f.user.name || _cleanSpotifyId(f.user.uri),
        avatar_url: _normalizeSpotifyImageUrl(f.user.imageUrl),
        timestamp_ms: Number(f.timestamp) || 0,
        is_playing: false,
        track_id: _cleanSpotifyId(f.track.uri),
        track_title: f.track.name || '',
        artist_name: (f.track.artist && f.track.artist.name) || '',
        artist_id: (f.track.artist && f.track.artist.uri) ? _cleanSpotifyId(f.track.artist.uri) : '',
        cover_url: _normalizeSpotifyImageUrl(f.track.imageUrl)
      });
    }
    return _latestPerFriend(out);
  } catch (_) {
    return [];
  }
}

async function getWhatsNewFeed(options = {}) {
  try {
    const limit = Number(options.limit) || 20;
    const data = await queryGraphQL('queryWhatsNewFeed', HASH_WHATS_NEW, {
      offset: 0,
      limit: limit,
      onlyUnplayedEpisodes: false,
      includedContentTypes: ['ALBUM', 'EPISODE']
    });
    const feed = data && data.data && data.data.whatsNewFeedItems;
    const items = (feed && Array.isArray(feed.items)) ? feed.items : [];
    const out = [];
    for (let i = 0; i < items.length; i++) {
      const wrapper = items[i];
      const entity = wrapper && wrapper.content && wrapper.content.data;
      if (!entity || !entity.uri) continue;
      const typename = String(entity.__typename || '').toLowerCase();
      const type = typename.indexOf('episode') >= 0 ? 'episode' : 'album';
      out.push({
        id: _cleanSpotifyId(entity.uri),
        source: 'spotify',
        type: type,
        title: entity.name || '',
        subtitle: (entity.artists && entity.artists.items && entity.artists.items[0] && entity.artists.items[0].profile && entity.artists.items[0].profile.name) ||
                  (entity.podcastV2 && entity.podcastV2.data && entity.podcastV2.data.name) || '',
        thumbnail_url: extractImageUrl(entity.coverArt || entity.images),
        release_date: (entity.date && entity.date.isoString) || (entity.releaseDate && entity.releaseDate.isoString) || null,
        is_new: wrapper.state === 'UNREAD' || wrapper.state === 'NEW'
      });
    }
    return out;
  } catch (_) {
    return [];
  }
}

async function markWhatsNewSeen(options = {}) {
  try {
    const itemIds = Array.isArray(options.itemIds) ? options.itemIds : [];
    if (itemIds.length === 0) return true;
    await queryGraphQL('SetItemsStateInWhatsNewFeed', HASH_WHATS_NEW, {
      itemUris: itemIds,
      state: 'READ'
    });
    return true;
  } catch (_) {
    return false;
  }
}

function _parseRecentSearchEntry(wrapper) {
  const data = wrapper && (wrapper.data || wrapper.item && wrapper.item.data) || wrapper;
  if (!data || !data.uri || data.__typename === 'NotFound') return null;
  const typename = String(data.__typename || '').toLowerCase();
  let type = 'track';
  if (typename.indexOf('artist') >= 0) type = 'artist';
  else if (typename.indexOf('album') >= 0) type = 'album';
  else if (typename.indexOf('playlist') >= 0) type = 'playlist';
  else if (typename.indexOf('podcast') >= 0 || typename.indexOf('show') >= 0) type = 'show';
  else if (typename.indexOf('episode') >= 0) type = 'episode';
  else if (typename.indexOf('user') >= 0) type = 'user';
  return {
    id: _cleanSpotifyId(data.uri),
    source: 'spotify',
    type: type,
    title: data.name || (data.profile && data.profile.name) || '',
    subtitle: '',
    thumbnail_url: extractImageUrl(data.coverArt || data.images || (data.visuals && data.visuals.avatarImage)),
    timestamp_ms: Date.now()
  };
}

async function getRecentSearches(options = {}) {
  try {
    const limit = Number(options.limit) || 20;
    const data = await queryGraphQL('recentSearches', HASH_RECENT_SEARCHES, { limit: limit });
    const raw = (data && data.data && data.data.me && data.data.me.recentSearches && data.data.me.recentSearches.items) || [];
    const out = [];
    for (let i = 0; i < raw.length; i++) {
      const parsed = _parseRecentSearchEntry(raw[i]);
      if (parsed && parsed.id) out.push(parsed);
    }
    return out;
  } catch (_) {
    return [];
  }
}

async function saveRecentSearch(item) {
  if (!item || item.type === 'query' || !item.id) return false;
  try {
    await queryGraphQL('saveRecentSearches', HASH_RECENT_SEARCHES, {
      uris: ['spotify:' + item.type + ':' + _cleanSpotifyId(item.id)]
    });
    return true;
  } catch (_) {
    return false;
  }
}

async function removeRecentSearch(item) {
  if (!item || item.type === 'query' || !item.id) return false;
  try {
    await queryGraphQL('removeRecentSearches', HASH_RECENT_SEARCHES, {
      uris: ['spotify:' + item.type + ':' + _cleanSpotifyId(item.id)]
    });
    return true;
  } catch (_) {
    return false;
  }
}

async function getSearchSuggestions(query) {
  const q = String(query || '').trim();
  if (!q) return [];
  try {
    const data = await queryGraphQL('searchSuggestions', HASH_SEARCH_SUGGESTIONS, {
      query: q,
      limit: 10
    });
    const raw = (data && data.data && data.data.searchV2 && data.data.searchV2.topResultsV2 && data.data.searchV2.topResultsV2.itemsV2) || [];
    const out = [];
    for (let i = 0; i < raw.length; i++) {
      const parsed = _parseRecentSearchEntry(raw[i]);
      if (parsed && parsed.id) out.push(parsed);
    }
    return out;
  } catch (_) {
    return [];
  }
}

// ---------------------------------------------------------------------------
// Module Exports
// ---------------------------------------------------------------------------
const SpotifyMetadataCartridge = {
  getTrack,
  getTracks,
  getAlbum,
  getMoreAlbumTracks,
  getPlaylist,
  getMorePlaylistTracks,
  getArtist,
  search,
  searchByIsrc,
  getCanvasUrl,
  getShareUrl,
  getUserProfile,
  getUserProfileView,
  getUserFollowers,
  getUserFollowing,
  getRecommended,
  getUserHome,
  getUserPlaylists,
  getUserAlbums,
  getUserFollowedArtists,
  getUserSavedTracks,
  getUserSavedTracksAll,
  getUserLibrary,
  likeTrack,
  unlikeTrack,
  saveAlbum,
  unsaveAlbum,
  followArtist,
  unfollowArtist,
  getCuratedStatus,
  createPlaylist,
  renamePlaylist,
  updatePlaylistDetails,
  deletePlaylist,
  addTracksToPlaylist,
  removeTracksFromPlaylist,
  reorderPlaylistTracks,
  movePlaylistItems,
  savePlaylist,
  unsavePlaylist,
  setPlaylistPublic,
  getEntityPermissions,
  playlistPermissions,
  albumPermissions,
  artistPermissions,
  userPermissions,
  trackPermissions,
  showPermissions,
  episodePermissions,
  folderPermissions,
  getEditablePlaylistIds,
  createFolder,
  renameFolder,
  deleteFolder,
  moveInRootlist,
  followUser,
  unfollowUser,
  isFollowingUsers,
  editUserProfile,
  blockUser,
  unblockUser,
  setUserActivityHidden,
  getIgnoredTrackIds,
  setTrackExcludedFromTaste,
  getRadioPlaylistId,
  getTrackCredits,
  getFriendsActivity,
  getWhatsNewFeed,
  markWhatsNewSeen,
  getRecentSearches,
  saveRecentSearch,
  removeRecentSearch,
  getSearchSuggestions,
  getSimilarTracks,
  addPlaylistToFolder,
  removePlaylistFromFolder,
  pinLibraryItem,
  unpinLibraryItem,
  getTrackGenres,
  getTrackIsrc,
  getShow,
  getShowEpisodes,
  searchEpisodes,
  getEpisode,
  getNpvEpisode,
  getEpisodeTranscript,
  saveShow,
  unsaveShow,
  saveEpisode,
  unsaveEpisode,
  checkEntitiesSaved,
  getDJCapabilities,
  startDJSession,
  nextDJSegment,
  isAuthenticated,
  login: () => authManager.login(),
  logout: () => authManager.logout()
};

if (typeof module !== 'undefined' && module.exports) {
  module.exports = SpotifyMetadataCartridge;
}

