// BetterLyrics Cartridge for wisp
// Extracts word-synced and line-synced lyrics using BetterLyrics TTML API.

async function getLyrics(query) {
  const artist = query.artist || '';
  const song = query.title || '';
  const mode = query.mode || 'word';

  console.log('[BetterLyrics] getLyrics called: song="' + song + '", artist="' + artist + '", mode=' + mode);

  const url = 'https://lyrics-api.boidu.dev/getLyrics?artist=' + encodeURIComponent(artist) + '&song=' + encodeURIComponent(song);
  console.log('[BetterLyrics] Requesting: ' + url);
  const res = await wisp.fetch(url, {
    headers: {
      'Accept': 'application/json',
      'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) wisp'
    }
  });

  if (res.status === 401 || res.status !== 200) {
    console.warn('[BetterLyrics] API returned status: ' + res.status);
    return null;
  }
  const data = await res.json();
  const rawTtml = data.ttml;
  if (!rawTtml || typeof rawTtml !== 'string' || !rawTtml.trim()) {
    console.warn('[BetterLyrics] Response JSON had no valid ttml payload');
    return null;
  }

  const ttml = rawTtml.replace(/\\"/g, '"').replace(/\\n/g, '\n').replace(/\\r/g, '\r');

  return {
    format: 'ttml',
    ttml: ttml,
    cartridge: 'betterlyrics',
    cartridgeName: 'BetterLyrics'
  };
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = { getLyrics };
}
