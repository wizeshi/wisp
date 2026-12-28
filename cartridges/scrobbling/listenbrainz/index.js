// ListenBrainz Scrobbling Cartridge for wisp
// Submits `playing_now` and `single` listens across all music sources.

const SUBMIT_LISTENS_URL = 'https://api.listenbrainz.org/1/submit-listens';

function _buildTrackMetadata(payload) {
  const artists = Array.isArray(payload && payload.artists) ? payload.artists : [];
  const artistName = artists
    .map((a) => (a && a.name ? String(a.name).trim() : ''))
    .filter(Boolean)
    .join(', ');

  const metadata = {
    artist_name: artistName || 'Unknown Artist',
    track_name: String((payload && payload.title) || 'Unknown Track'),
    additional_info: {
      media_player: 'wisp',
      submission_client: 'wisp',
    },
  };

  if (payload && payload.album && payload.album.name) {
    metadata.release_name = String(payload.album.name);
  }
  const durationMs = Math.floor(Number(payload && payload.durationMs) || 0);
  if (durationMs > 0) {
    metadata.additional_info.duration_ms = durationMs;
  }
  return metadata;
}

function _isRetryableStatus(status) {
  return status === 0 || status === 429 || (status >= 500 && status <= 599);
}

async function _submit(body) {
  const tokens = await wisp.auth.getTokens({ serviceId: 'listenbrainz' });
  const userToken = tokens && (tokens.userToken || tokens.accessToken);
  if (!userToken) {
    return { ok: false, retryable: false, status: 401, error: 'Not authenticated' };
  }

  try {
    const res = await wisp.fetch(SUBMIT_LISTENS_URL, {
      method: 'POST',
      headers: {
        Authorization: 'Token ' + userToken,
        'Content-Type': 'application/json',
        Accept: 'application/json',
      },
      body: JSON.stringify(body),
      label: 'ListenBrainz submit-listens',
    });
    const status = (res && res.status) || 0;
    if (status >= 200 && status < 300) {
      return { ok: true, status };
    }
    return {
      ok: false,
      retryable: _isRetryableStatus(status),
      status,
      error: 'ListenBrainz HTTP ' + status,
    };
  } catch (e) {
    return { ok: false, retryable: true, error: String(e) };
  }
}

async function isConfigured() {
  const tokens = await wisp.auth.getTokens({ serviceId: 'listenbrainz' });
  return Boolean(tokens && (tokens.userToken || tokens.accessToken));
}

async function updateNowPlaying(payload) {
  return await _submit({
    listen_type: 'playing_now',
    payload: [
      {
        track_metadata: _buildTrackMetadata(payload),
      },
    ],
  });
}

async function scrobble(payload) {
  const startedAtMs = Math.floor(Number((payload && payload.startedAtMs) || Date.now()));
  const listenedAt = Math.max(0, Math.floor(startedAtMs / 1000));
  return await _submit({
    listen_type: 'single',
    payload: [
      {
        listened_at: listenedAt,
        track_metadata: _buildTrackMetadata(payload),
      },
    ],
  });
}

if (typeof module !== 'undefined' && module.exports) {
  module.exports = {
    isConfigured,
    updateNowPlaying,
    scrobble,
  };
}
