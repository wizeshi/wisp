// SoundCloud Audio Cartridge for wisp
// Zero-auth fallback cartridge with dynamic client_id extraction, Go+ SNIP filtering,
// and HLS AAC / legacy Opus / progressive MP3 stream resolution.

const USER_AGENT = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
const SOUNDCLOUD_WEB = 'https://soundcloud.com';
const SOUNDCLOUD_API = 'https://api-v2.soundcloud.com';
const CLIENT_ID_STORAGE_KEY = 'client_id_cache';
const CLIENT_ID_TTL_MS = 24 * 60 * 60 * 1000;
const MAX_CACHED_TRACKS = 100;

const cachedTracks = new Map();

function cacheTrack(track) {
  if (!track || !track.id) return;
  const key = String(track.id);
  if (cachedTracks.has(key)) {
    cachedTracks.delete(key);
  } else if (cachedTracks.size >= MAX_CACHED_TRACKS) {
    const oldestKey = cachedTracks.keys().next().value;
    if (oldestKey !== undefined) {
      cachedTracks.delete(oldestKey);
    }
  }
  cachedTracks.set(key, track);
}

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

function isSnippedOrPreview(track) {
  if (!track || !track.id) return true;
  if (String(track.policy || '').toUpperCase() === 'SNIP') return true;
  if (
    track.full_duration &&
    track.duration &&
    Number(track.duration) < Number(track.full_duration) * 0.5
  ) {
    return true;
  }
  const transcodings = track.media && track.media.transcodings;
  if (!Array.isArray(transcodings) || transcodings.length === 0) return true;
  return transcodings.every((tr) => tr && tr.snipped === true);
}

function scoreSoundCloudTrack(track, query) {
  const expectedTitle = query.title || '';
  const actualTitle = track.title || '';
  const expectedArtist = Array.isArray(query.artists)
    ? query.artists.join(' ')
    : (query.artist || '');
  const actualArtist = (track.user && track.user.username) || '';

  const titleScore = tokenOverlapScore(expectedTitle, actualTitle);
  const artistInTitleOrUser = Math.max(
    tokenOverlapScore(expectedArtist, actualArtist),
    tokenOverlapScore(expectedArtist, actualTitle)
  );

  let score = titleScore * 0.5 + artistInTitleOrUser * 0.3;

  if (query.durationSecs && track.duration) {
    const actualSecs = Number(track.duration) / 1000;
    const diff = Math.abs(actualSecs - Number(query.durationSecs));
    if (diff <= 3) score += 0.2;
    else if (diff <= 5) score += 0.14;
    else if (diff <= 10) score += 0.05;
    else score -= 0.25;
  } else {
    score += 0.1;
  }

  const lowerExpected = expectedTitle.toLowerCase();
  const lowerActual = actualTitle.toLowerCase();
  const penaltyTerms = [
    'cover',
    'remix',
    'slowed',
    'reverb',
    'nightcore',
    'karaoke',
    'instrumental',
    'sped up'
  ];
  for (let i = 0; i < penaltyTerms.length; i++) {
    const term = penaltyTerms[i];
    if (lowerActual.includes(term) && !lowerExpected.includes(term)) {
      score -= 0.35;
    }
  }

  return Math.max(0, Math.min(0.99, score));
}

async function getClientId(forceRefresh = false) {
  if (!forceRefresh && wisp.storage && typeof wisp.storage.get === 'function') {
    try {
      const raw = await wisp.storage.get(CLIENT_ID_STORAGE_KEY);
      if (raw) {
        const parsed = typeof raw === 'string' ? JSON.parse(raw) : raw;
        if (
          parsed &&
          parsed.clientId &&
          parsed.fetchedAt &&
          Date.now() - Number(parsed.fetchedAt) < CLIENT_ID_TTL_MS
        ) {
          return String(parsed.clientId);
        }
      }
    } catch (_) {}
  }

  const pageRes = await wisp.fetch(SOUNDCLOUD_WEB, {
    headers: {
      'User-Agent': USER_AGENT,
      'Accept': 'text/html',
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    }
  });
  if (pageRes.status !== 200) {
    throw new Error('Failed to load SoundCloud home page: HTTP ' + pageRes.status);
  }
  const html = await pageRes.text();
  const scriptMatches = html.match(/https:\/\/a-v2\.sndcdn\.com\/assets\/[^"'\s]+\.js/g) || [];
  let clientId = null;

  for (let i = scriptMatches.length - 1; i >= 0; i--) {
    try {
      const jsRes = await wisp.fetch(scriptMatches[i], {
        headers: { 'User-Agent': USER_AGENT, 'Accept': 'application/javascript, text/javascript, */*' }
      });
      if (jsRes.status !== 200) continue;
      const jsText = await jsRes.text();
      const cidMatch = jsText.match(/client_id\s*:\s*["']([a-zA-Z0-9]{32})["']/);
      if (cidMatch && cidMatch[1]) {
        clientId = cidMatch[1];
        break;
      }
    } catch (_) {}
  }

  if (!clientId) {
    throw new Error('Could not extract SoundCloud client_id from web assets');
  }

  if (wisp.storage && typeof wisp.storage.set === 'function') {
    try {
      await wisp.storage.set(
        CLIENT_ID_STORAGE_KEY,
        JSON.stringify({ clientId: clientId, fetchedAt: Date.now() })
      );
    } catch (_) {}
  }

  return clientId;
}

async function invalidateClientId() {
  if (wisp.storage && typeof wisp.storage.delete === 'function') {
    try {
      await wisp.storage.delete(CLIENT_ID_STORAGE_KEY);
    } catch (_) {}
  }
}

async function apiFetch(buildUrl) {
  let clientId = await getClientId(false);
  let res = await wisp.fetch(buildUrl(clientId), {
    headers: {
      'User-Agent': USER_AGENT,
      'Accept': 'application/json',
      'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
    }
  });

  if (res.status === 401 || res.status === 403) {
    await invalidateClientId();
    clientId = await getClientId(true);
    res = await wisp.fetch(buildUrl(clientId), {
      headers: {
        'User-Agent': USER_AGENT,
        'Accept': 'application/json',
        'Accept-Language': (typeof wisp !== 'undefined' && wisp && wisp.locale && wisp.locale.acceptLanguage) || 'en-US,en;q=0.9'
      }
    });
  }

  return { res, clientId };
}

function selectTranscoding(transcodings, preferredQuality) {
  const playable = (transcodings || []).filter((tr) => tr && !tr.snipped && tr.url);
  if (playable.length === 0) return null;

  const isHls = (tr) => tr.format && tr.format.protocol === 'hls';
  const isProg = (tr) => tr.format && tr.format.protocol === 'progressive';
  const mimeOf = (tr) => String((tr.format && tr.format.mime_type) || '').toLowerCase();
  const presetOf = (tr) => String(tr.preset || '').toLowerCase();
  const isAac = (tr) => mimeOf(tr).includes('mp4a') || mimeOf(tr).includes('aac') || presetOf(tr).includes('aac');
  const isOpus = (tr) => mimeOf(tr).includes('opus') || presetOf(tr).includes('opus');
  const isMp3 = (tr) => mimeOf(tr).includes('mpeg') || presetOf(tr).includes('mp3');

  if (String(preferredQuality || '').toLowerCase() === 'standard') {
    return (
      playable.find((tr) => isHls(tr) && isAac(tr) && presetOf(tr).includes('96')) ||
      playable.find((tr) => isProg(tr) && isMp3(tr)) ||
      playable.find((tr) => isHls(tr) && isAac(tr)) ||
      playable[0]
    );
  }

  return (
    playable.find((tr) => isHls(tr) && isAac(tr) && (presetOf(tr).includes('160') || tr.quality === 'sq')) ||
    playable.find((tr) => isHls(tr) && isOpus(tr)) ||
    playable.find((tr) => isHls(tr) && isAac(tr)) ||
    playable.find((tr) => isProg(tr) && isMp3(tr)) ||
    playable[0]
  );
}

async function searchAudio(query) {
  try {
    const artistPart = Array.isArray(query.artists) && query.artists.length > 0
      ? query.artists[0]
      : (query.artist || '');
    const searchTerm = ((artistPart ? artistPart + ' ' : '') + (query.title || '')).trim();
    if (!searchTerm) return [];

    const { res } = await apiFetch(
      (cid) => SOUNDCLOUD_API + '/search/tracks?q=' + encodeURIComponent(searchTerm) + '&client_id=' + encodeURIComponent(cid) + '&limit=10'
    );

    if (res.status !== 200) {
      return [];
    }

    const payload = await res.json();
    const collection = Array.isArray(payload && payload.collection) ? payload.collection : [];
    const candidates = [];

    for (let i = 0; i < collection.length; i++) {
      const track = collection[i];
      if (isSnippedOrPreview(track)) continue;

      const score = scoreSoundCloudTrack(track, query);
      if (score < 0.55) continue;

      cacheTrack(track);
      const selected = selectTranscoding(track.media && track.media.transcodings, 'high');
      const preset = String((selected && selected.preset) || '').toLowerCase();
      const mime = String((selected && selected.format && selected.format.mime_type) || '').toLowerCase();
      const qualityLabel = mime.includes('opus')
        ? 'Opus'
        : (preset.includes('160') || (selected && selected.quality === 'sq') ? 'AAC 160 kbps' : 'MP3 128 kbps');

      candidates.push({
        mediaId: String(track.id),
        title: track.title || '',
        artist: (track.user && track.user.username) || '',
        album: null,
        durationMs: Number(track.duration) || 0,
        thumbnailUrl: track.artwork_url ? String(track.artwork_url).replace('-large', '-t500x500') : null,
        qualityLabel: qualityLabel,
        score: score
      });
    }

    candidates.sort((a, b) => b.score - a.score);
    return candidates;
  } catch (err) {
    console.warn('[SoundCloud/Audio] searchAudio error: ' + err);
    return [];
  }
}

async function getStreamUrl(mediaIdOrCandidate, options = {}) {
  const mediaId =
    mediaIdOrCandidate && typeof mediaIdOrCandidate === 'object'
      ? String(mediaIdOrCandidate.mediaId || mediaIdOrCandidate.id || '')
      : String(mediaIdOrCandidate || '');
  let track = cachedTracks.get(mediaId);
  if (!track) {
    const { res } = await apiFetch(
      (cid) => SOUNDCLOUD_API + '/tracks/' + encodeURIComponent(mediaId) + '?client_id=' + encodeURIComponent(cid)
    );
    if (res.status !== 200) {
      throw new Error('SoundCloud track lookup failed with HTTP ' + res.status);
    }
    track = await res.json();
    cacheTrack(track);
  }

  if (isSnippedOrPreview(track)) {
    throw new Error('SoundCloud track ' + mediaId + ' is preview-only (SNIP)');
  }

  const transcoding = selectTranscoding(
    track.media && track.media.transcodings,
    options.preferredQuality
  );
  if (!transcoding || !transcoding.url) {
    throw new Error('No playable transcoding found for SoundCloud track ' + mediaId);
  }

  const trackAuth = track.track_authorization || '';
  const { res: streamRes } = await apiFetch((cid) => {
    const sep = transcoding.url.includes('?') ? '&' : '?';
    return (
      transcoding.url +
      sep +
      'client_id=' +
      encodeURIComponent(cid) +
      (trackAuth ? '&track_authorization=' + encodeURIComponent(trackAuth) : '')
    );
  });

  if (streamRes.status !== 200) {
    throw new Error('SoundCloud transcoding resolve failed with HTTP ' + streamRes.status);
  }

  const streamData = await streamRes.json();
  if (!streamData || !streamData.url) {
    throw new Error('SoundCloud transcoding response missing url');
  }

  const isHls = transcoding.format && transcoding.format.protocol === 'hls';
  const mime = String((transcoding.format && transcoding.format.mime_type) || '').toLowerCase();
  const preset = String(transcoding.preset || '').toLowerCase();
  const isOpus = mime.includes('opus') || preset.includes('opus');
  const isAac = mime.includes('mp4a') || mime.includes('aac') || preset.includes('aac');
  const isAac160 = isAac && (preset.includes('160') || transcoding.quality === 'sq');
  const isAac96 = isAac && preset.includes('96');

  const format = isHls ? (isOpus ? 'ogg' : (isAac ? 'm4a' : 'mp3')) : 'mp3';
  const bitrate = isAac160 ? 160 : (isOpus ? 64 : (isAac96 ? 96 : 128));
  const container = isOpus ? 'ogg' : (isAac ? 'mp4' : 'mp3');

  return {
    url: streamData.url,
    format: format,
    bitrate: bitrate,
    sampleRate: 44100,
    headers: {
      'User-Agent': USER_AGENT
    },
    ...(isHls
      ? {
          customData: {
            protocol: 'hls',
            container: container
          }
        }
      : {})
  };
}

module.exports = { searchAudio, getStreamUrl };
