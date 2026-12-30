// Deezer Audio Cartridge for wisp
// Searches Deezer catalog (ISRC-first, fuzzy fallback) and resolves BF_CBC_STRIPE
// encrypted streams via gw-light.php + media.deezer.com/v1/get_url.

const USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
const DEEZER_API = 'https://api.deezer.com';
const GW_LIGHT_URL = 'https://www.deezer.com/ajax/gw-light.php';
const MEDIA_URL_ENDPOINT = 'https://media.deezer.com/v1/get_url';
const BF_KEY_SECRET = 'g4el58wc0zvf9na1';
const BF_IV_HEX = '0001020304050607';

function normalizeText(value) {
  return String(value || '')
    .toLowerCase()
    .replace(/[\(\[\{].*?[\)\]\}]/g, ' ')
    .replace(/[^a-z0-9\s]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim();
}

function tokenOverlapScore(expected, actual) {
  const aTokens = normalizeText(expected).split(' ').filter(Boolean);
  const bSet = new Set(normalizeText(actual).split(' ').filter(Boolean));
  if (aTokens.length === 0 || bSet.size === 0) return 0;
  let hits = 0;
  for (let i = 0; i < aTokens.length; i++) {
    if (bSet.has(aTokens[i])) hits++;
  }
  return hits / aTokens.length;
}

function scoreDeezerTrack(track, query) {
  let score = 0.0;
  const expectedTitle = query.title || '';
  const actualTitle = track.title || track.title_short || '';
  const expectedArtist = Array.isArray(query.artists)
    ? query.artists.join(' ')
    : (query.artist || '');
  const actualArtist = (track.artist && track.artist.name) || '';

  const titleScore = tokenOverlapScore(expectedTitle, actualTitle);
  const artistScore = tokenOverlapScore(expectedArtist, actualArtist);
  score += titleScore * 0.5 + artistScore * 0.3;

  if (query.durationSecs && track.duration) {
    const diff = Math.abs(Number(track.duration) - Number(query.durationSecs));
    if (diff <= 2) score += 0.2;
    else if (diff <= 4) score += 0.14;
    else if (diff <= 8) score += 0.05;
    else score -= 0.2;
  } else {
    score += 0.1;
  }

  const lowerExpected = expectedTitle.toLowerCase();
  const lowerActual = actualTitle.toLowerCase();
  const penaltyWords = ['karaoke', 'instrumental', 'tribute', 'cover', 'live'];
  for (let i = 0; i < penaltyWords.length; i++) {
    const w = penaltyWords[i];
    if (lowerActual.includes(w) && !lowerExpected.includes(w)) {
      score -= 0.35;
    }
  }

  return Math.max(0, Math.min(0.99, score));
}

function toCandidate(track, score, qualityLabel) {
  return {
    mediaId: String(track.id),
    title: track.title || '',
    artist: (track.artist && track.artist.name) || '',
    album: (track.album && track.album.title) || null,
    durationMs: (Number(track.duration) || 0) * 1000,
    thumbnailUrl: (track.album && (track.album.cover_big || track.album.cover_medium || track.album.cover)) || null,
    qualityLabel: qualityLabel,
    score: score
  };
}

async function hasDeezerSession() {
  if (!wisp.service || typeof wisp.service.getSession !== 'function') {
    return false;
  }
  const session = await wisp.service.getSession('deezer');
  return !!(session && session.cookies && session.cookies.arl);
}

function qualityLabelForSession(session) {
  if (session && session.canStreamLossless) return 'Lossless FLAC';
  if (session && session.canStreamHq) return '320 kbps MP3';
  return '128 kbps MP3';
}

async function searchAudio(query) {
  try {
    if (!await hasDeezerSession()) {
      return [];
    }

    const session = await wisp.service.getSession('deezer');
    const qLabel = qualityLabelForSession(session);

    // 1. Deterministic ISRC lookup
    if (query.isrc && String(query.isrc).trim().length > 0) {
      const isrc = encodeURIComponent(String(query.isrc).trim());
      const isrcRes = await wisp.fetch(DEEZER_API + '/track/isrc:' + isrc, {
        headers: {
          'User-Agent': USER_AGENT,
          'Accept': 'application/json',
          'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
        }
      });
      if (isrcRes.status === 200) {
        const track = await isrcRes.json();
        if (track && track.id && !track.error && track.readable !== false) {
          return [toCandidate(track, 1.0, qLabel)];
        }
      }
    }

    // 2. Fuzzy search fallback
    const artistPart = Array.isArray(query.artists) && query.artists.length > 0
      ? query.artists[0]
      : (query.artist || '');
    const searchTerm = (artistPart ? artistPart + ' ' : '') + (query.title || '');
    const searchUrl = DEEZER_API + '/search/track?q=' + encodeURIComponent(searchTerm.trim()) + '&limit=10';
    const searchRes = await wisp.fetch(searchUrl, {
      headers: {
        'User-Agent': USER_AGENT,
        'Accept': 'application/json',
        'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
      }
    });
    if (searchRes.status !== 200) {
      return [];
    }

    const payload = await searchRes.json();
    const items = Array.isArray(payload && payload.data) ? payload.data : [];
    const candidates = [];

    for (let i = 0; i < items.length; i++) {
      const item = items[i];
      if (!item || !item.id || item.readable === false) continue;
      const score = scoreDeezerTrack(item, query);
      if (score < 0.45) continue;
      candidates.push(toCandidate(item, score, qLabel));
    }

    candidates.sort((a, b) => b.score - a.score);
    return candidates;
  } catch (err) {
    console.warn('[Deezer/Audio] searchAudio error: ' + err);
    return [];
  }
}

async function fetchSongData(mediaId, tokens) {
  const arl = tokens.cookies && tokens.cookies.arl;
  const sid = tokens.cookies && tokens.cookies.sid;
  const cookieHeader = 'arl=' + arl + (sid ? '; sid=' + sid : '');
  const apiToken = tokens.apiToken || 'null';
  const url = GW_LIGHT_URL + '?method=song.getData&input=3&api_version=1.0&api_token=' + encodeURIComponent(apiToken);

  const res = await wisp.fetch(url, {
    method: 'POST',
    headers: {
      'Cookie': cookieHeader,
      'User-Agent': USER_AGENT,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Origin': 'https://www.deezer.com',
      'Referer': 'https://www.deezer.com/',
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    },
    body: JSON.stringify({ sng_id: String(mediaId) })
  });

  if (res.status !== 200) {
    throw new Error('Deezer song.getData failed with HTTP ' + res.status);
  }
  return await res.json();
}

function buildRequestedFormats(preferredQuality, tokens) {
  const canLossless = Boolean(tokens && tokens.canStreamLossless);
  const canHq = Boolean(tokens && tokens.canStreamHq);
  const tier = String(preferredQuality || 'auto').toLowerCase();

  if (tier === 'standard') {
    return ['MP3_128'];
  }
  if (tier === 'high') {
    return canHq ? ['MP3_320', 'MP3_128'] : ['MP3_128'];
  }
  const formats = [];
  if (canLossless) formats.push('FLAC');
  if (canHq) formats.push('MP3_320');
  formats.push('MP3_128');
  return formats;
}

async function deriveBlowfishKeyHex(trackId) {
  const md5Hash = await wisp.crypto.md5(String(trackId));
  if (!md5Hash || md5Hash.length < 32) {
    throw new Error('Invalid MD5 hash returned for Blowfish key derivation');
  }
  let keyHex = '';
  for (let i = 0; i < 16; i++) {
    const byteVal =
      md5Hash.charCodeAt(i) ^
      md5Hash.charCodeAt(i + 16) ^
      BF_KEY_SECRET.charCodeAt(i);
    keyHex += (byteVal & 0xff).toString(16).padStart(2, '0');
  }
  return keyHex;
}

async function getStreamUrl(mediaIdOrCandidate, options = {}) {
  const mediaId =
    mediaIdOrCandidate && typeof mediaIdOrCandidate === 'object'
      ? String(mediaIdOrCandidate.mediaId || mediaIdOrCandidate.id || '')
      : String(mediaIdOrCandidate || '');
  let tokens = await wisp.auth.getTokens({ serviceId: 'deezer' });
  if (!tokens || !(tokens.cookies && tokens.cookies.arl) || !tokens.licenseToken) {
    throw new Error('NOT_AUTHENTICATED: Deezer account session required');
  }

  let songJson = await fetchSongData(mediaId, tokens);
  const hasGatewayError =
    !songJson ||
    (songJson.error && Object.keys(songJson.error).length > 0) ||
    !songJson.results;

  if (hasGatewayError) {
    tokens = await wisp.auth.getTokens({ serviceId: 'deezer', forceRefresh: true });
    if (!tokens || !(tokens.cookies && tokens.cookies.arl) || !tokens.licenseToken) {
      throw new Error('NOT_AUTHENTICATED: Failed to refresh Deezer session');
    }
    songJson = await fetchSongData(mediaId, tokens);
  }

  const results = songJson && songJson.results;
  if (!results) {
    throw new Error('Deezer track metadata unavailable for ' + mediaId);
  }

  const useFallback = !results.TRACK_TOKEN && results.FALLBACK && results.FALLBACK.TRACK_TOKEN;
  const trackToken = useFallback ? results.FALLBACK.TRACK_TOKEN : results.TRACK_TOKEN;
  const effectiveTrackId = useFallback
    ? String(results.FALLBACK.SNG_ID || mediaId)
    : String(results.SNG_ID || mediaId);

  if (!trackToken) {
    throw new Error('No TRACK_TOKEN available for Deezer track ' + mediaId);
  }

  const formats = buildRequestedFormats(options.preferredQuality, tokens);
  const mediaRes = await wisp.fetch(MEDIA_URL_ENDPOINT, {
    method: 'POST',
    headers: {
      'User-Agent': USER_AGENT,
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Origin': 'https://www.deezer.com',
      'Referer': 'https://www.deezer.com/',
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    },
    body: JSON.stringify({
      license_token: tokens.licenseToken,
      media: [
        {
          type: 'FULL',
          formats: formats.map((f) => ({ cipher: 'BF_CBC_STRIPE', format: f }))
        }
      ],
      track_tokens: [trackToken]
    })
  });

  if (mediaRes.status !== 200) {
    throw new Error('Deezer media.get_url failed with HTTP ' + mediaRes.status);
  }

  const mediaPayload = await mediaRes.json();
  const entry = mediaPayload && Array.isArray(mediaPayload.data) ? mediaPayload.data[0] : null;
  const mediaObj = entry && Array.isArray(entry.media) ? entry.media[0] : null;
  const sourceObj = mediaObj && Array.isArray(mediaObj.sources) ? mediaObj.sources[0] : null;

  if (!mediaObj || !sourceObj || !sourceObj.url) {
    const errMsg = entry && Array.isArray(entry.errors) && entry.errors[0]
      ? JSON.stringify(entry.errors[0])
      : 'No stream URL returned';
    throw new Error('Deezer stream unavailable: ' + errMsg);
  }

  const resolvedFmt = String(mediaObj.format || 'MP3_128').toUpperCase();
  const isFlac = resolvedFmt === 'FLAC';
  const is320 = resolvedFmt === 'MP3_320';
  const format = isFlac ? 'flac' : 'mp3';
  const bitrate = isFlac ? 1411 : (is320 ? 320 : 128);
  const keyHex = await deriveBlowfishKeyHex(effectiveTrackId);

  return {
    url: sourceObj.url,
    format: format,
    bitrate: bitrate,
    sampleRate: 44100,
    ...(isFlac ? { bitDepth: 16 } : {}),
    ...(mediaObj.exp ? { expiresAt: new Date(Number(mediaObj.exp) * 1000).toISOString() } : {}),
    headers: {
      'User-Agent': USER_AGENT
    },
    customData: {
      cipher: {
        algorithm: 'wasm-cipher',
        wasmModule: 'deezer.wasm',
        configHex: keyHex + BF_IV_HEX + '0000080000000003',
        format: format,
        alignMod: 2048,
        alignRem: 0,
        validateAudioMagic: isFlac
      }
    }
  };
}

module.exports = { searchAudio, getStreamUrl };
