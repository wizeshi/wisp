import { z } from 'zod';

// Matches apps/wisp_app/lib/data/models/metadata_models.dart
export const GenericSimpleArtistSchema = z.object({
  id: z.string(),
  source: z.string().min(1),
  name: z.string(),
  thumbnail_url: z.string().optional().default(''),
  is_pinned: z.boolean().optional(),
});

export const GenericSimpleAlbumSchema = z.object({
  id: z.string(),
  source: z.string().min(1),
  title: z.string(),
  thumbnail_url: z.string().optional().default(''),
  artists: z.array(GenericSimpleArtistSchema).default([]),
  label: z.string().optional(),
  release_date: z.string().optional(),
  is_pinned: z.boolean().optional(),
});

export const GenericSongSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  title: z.string(),
  artists: z.array(GenericSimpleArtistSchema),
  thumbnail_url: z.string(),
  explicit: z.boolean(),
  album: GenericSimpleAlbumSchema.nullable().optional(),
  duration_secs: z.number().int().nonnegative().optional(),
  languages: z.array(z.string()).optional(),
});

export const GenericAlbumSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  title: z.string(),
  thumbnail_url: z.string().nullable().optional().default(''),
  artists: z.array(GenericSimpleArtistSchema).default([]),
  label: z.string().nullable().optional().default(''),
  release_date: z.string().nullable().optional(),
  explicit: z.boolean().nullable().optional().default(false),
  songs: z.array(GenericSongSchema).nullable().optional(),
  duration_secs: z.number().int().nonnegative().nullable().optional().default(0),
  total: z.number().int().nonnegative().nullable().optional(),
  has_more: z.boolean().nullable().optional(),
  is_pinned: z.boolean().nullable().optional(),
});

export const GenericSimpleUserSchema = z.object({
  id: z.string(),
  source: z.string().min(1),
  display_name: z.string(),
  avatar_url: z.string().nullable().optional(),
  follower_count: z.number().int().nonnegative().nullable().optional(),
  is_following: z.boolean().nullable().optional(),
  is_followed: z.boolean().nullable().optional(),
  color: z.union([z.number().int(), z.string()]).nullable().optional(),
  profile_url: z.string().nullable().optional(),
});

export const GenericSimplePlaylistSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  title: z.string(),
  thumbnail_url: z.string().nullable().optional(),
  owner: GenericSimpleUserSchema.nullable().optional(),
  follower_count: z.number().int().nonnegative().nullable().optional(),
  profile_url: z.string().nullable().optional(),
});

export const GenericUserSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  display_name: z.string(),
  avatar_url: z.string().nullable().optional(),
  follower_count: z.number().int().nonnegative().optional(),
  following_count: z.number().int().nonnegative().optional(),
  recent_artists: z.array(GenericSimpleArtistSchema).optional(),
  public_playlists: z.array(GenericSimplePlaylistSchema).optional(),
  followers: z.array(GenericSimpleUserSchema).optional(),
  following: z.array(GenericSimpleUserSchema).optional(),
});

export const PlaylistItemSchema = GenericSongSchema.extend({
  uid: z.string().nullable().optional(),
  added_at: z.string().nullable().optional(),
  track_number: z.number().int().nonnegative().optional().default(0),
});

export const GenericPlaylistSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  title: z.string(),
  description: z.string().nullable().optional(),
  thumbnail_url: z.string(),
  author: GenericSimpleUserSchema,
  songs: z.array(PlaylistItemSchema).nullable().optional(),
  duration_secs: z.number().int().nonnegative(),
  total: z.number().int().nonnegative().nullable().optional(),
  has_more: z.boolean().nullable().optional(),
  is_pinned: z.boolean().nullable().optional(),
  isPinned: z.boolean().nullable().optional(),
});

export const GenericArtistSchema = z.object({
  id: z.string().min(1),
  source: z.string().min(1),
  name: z.string(),
  thumbnail_url: z.string().nullable().optional().default(''),
  monthly_listeners: z.number().int().nonnegative().nullable().optional(),
  followers: z.number().int().nonnegative().nullable().optional().default(0),
  top_songs: z.array(GenericSongSchema).optional().default([]),
  albums: z.array(GenericSimpleAlbumSchema).optional().default([]),
  description: z.string().nullable().optional(),
  is_pinned: z.boolean().nullable().optional(),
});

export const SearchBestMatchSchema = z.object({
  kind: z.enum(['track', 'artist', 'album', 'playlist', 'show', 'episode']),
  track: GenericSongSchema.nullable().optional(),
  artist: GenericSimpleArtistSchema.nullable().optional(),
  album: GenericAlbumSchema.nullable().optional(),
  playlist: GenericPlaylistSchema.nullable().optional(),
  show: z.record(z.unknown()).nullable().optional(),
  episode: z.record(z.unknown()).nullable().optional(),
});

export const SearchResultsSchema = z.object({
  tracks: z.array(GenericSongSchema),
  artists: z.array(GenericSimpleArtistSchema),
  albums: z.array(GenericAlbumSchema),
  playlists: z.array(GenericPlaylistSchema),
  shows: z.array(z.record(z.unknown())).optional(),
  episodes: z.array(z.record(z.unknown())).optional(),
  best_match: SearchBestMatchSchema.nullable().optional(),
});

export const GenericLibrarySchema = z.object({
  saved_albums: z.array(GenericAlbumSchema),
  saved_playlists: z.array(GenericPlaylistSchema),
  saved_artists: z.array(GenericArtistSchema),
  saved_shows: z.array(z.record(z.unknown())).optional(),
  all_organized: z.array(z.record(z.unknown())).optional(),
  folderAssignments: z.record(z.string()).optional(),
});

export const GenericHomeSchema = z.object({
  sections: z.record(z.array(z.unknown())),
});

// Matches WLF v1.0 in metadata_models.dart & js_lyrics_source.dart
export const LyricSpeakerSchema = z.object({
  id: z.string().optional(),
  name: z.string().optional(),
  part: z.string().optional(),
  isOpposite: z.boolean().optional(),
  isGroup: z.boolean().optional(),
});

export const LyricsWordSchema = z.object({
  startTimeMs: z.number().int().nonnegative(),
  endTimeMs: z.number().int().nonnegative(),
  text: z.string(),
  part: z.string().optional(),
  isBackground: z.boolean().optional(),
});

export const BackgroundVocalLineSchema = z.object({
  content: z.string().optional(),
  text: z.string().optional(),
  words: z.array(LyricsWordSchema).optional(),
  startTimeMs: z.number().int().nonnegative().optional(),
  endTimeMs: z.number().int().nonnegative().nullable().optional(),
});

export const LyricsLineSchema = z.object({
  startTimeMs: z.number().int().nonnegative(),
  endTimeMs: z.number().int().nonnegative().nullable().optional(),
  content: z.string(),
  words: z.array(LyricsWordSchema).optional(),
  background: z.array(BackgroundVocalLineSchema).optional(),
  backgroundVocals: z.array(BackgroundVocalLineSchema).optional(),
  speaker: z.union([z.enum(['left', 'right']), LyricSpeakerSchema]).optional(),
  oppositeAligned: z.boolean().optional(),
  romanizedContent: z.string().optional(),
  translatedContent: z.string().optional(),
});

export const WlfLyricsPayloadSchema = z
  .object({
    format: z.literal('wlf').optional(),
    version: z.string().optional(),
    cartridge: z.string().optional(),
    customCartridgeName: z.string().optional(),
    syncMode: z.enum(['unsynced', 'line', 'word']).optional(),
    syncType: z.enum(['unsynced', 'line', 'word']).optional(),
    attribution: z.string().optional(),
    metadata: z
      .object({
        cartridge: z.string().optional(),
        customCartridgeName: z.string().optional(),
        isRtl: z.boolean().optional(),
      })
      .passthrough()
      .optional(),
    lines: z.array(LyricsLineSchema),
  })
  .refine((v) => Boolean(v.syncMode || v.syncType), {
    message: 'WLF payload must define "syncMode" or "syncType"',
  });

export const LyricsEndpointResultSchema = z.union([
  z.null(),
  z.string().min(1),
  WlfLyricsPayloadSchema,
  z.object({
    format: z.literal('ttml'),
    ttml: z.string().min(1),
    metadata: z.record(z.unknown()).optional(),
  }),
]);

// Matches audio_source.dart AudioTrackCandidate & AudioStreamResult
export const AudioTrackCandidateSchema = z
  .object({
    id: z.string().min(1).optional(),
    mediaId: z.string().min(1).optional(),
    title: z.string().min(1),
    artist: z.string(),
    album: z.string().nullable().optional(),
    durationSecs: z.number().nonnegative().nullable().optional(),
    durationMs: z.number().nonnegative().nullable().optional(),
    thumbnailUrl: z.string().nullable().optional(),
    thumbnail_url: z.string().nullable().optional(),
    quality: z.string().nullable().optional(),
    qualityLabel: z.string().nullable().optional(),
    score: z.number().optional(),
  })
  .refine((v) => Boolean(v.id || v.mediaId), {
    message: 'Candidate must include non-empty "id" or "mediaId"',
  });

export const AudioCandidatesSchema = z.array(AudioTrackCandidateSchema);

export const AudioStreamResultSchema = z.object({
  url: z.string().url(),
  headers: z.record(z.string()).optional(),
  format: z.string().optional(),
  bitrate: z.number().int().nonnegative().optional(),
  sampleRate: z.number().int().nonnegative().optional(),
  bitDepth: z.number().int().nonnegative().optional(),
  expiresAt: z.union([z.string(), z.number(), z.null()]).optional(),
  segmented: z.boolean().optional(),
  customData: z.record(z.unknown()).optional(),
});

export const AuthSessionSchema = z
  .object({
    accessToken: z.string().optional(),
    refreshToken: z.string().optional(),
    clientToken: z.string().optional(),
    cookies: z.union([z.string(), z.record(z.string())]).optional(),
    expiresAt: z.number().optional(),
    expiresAtMs: z.number().optional(),
    isPremium: z.boolean().optional(),
    userId: z.string().optional(),
  })
  .passthrough()
  .nullable();

export const ScrobbleResultSchema = z.object({
  ok: z.boolean(),
  retryable: z.boolean().optional(),
  status: z.number().optional(),
  error: z.string().optional(),
});

export const HandoffResultSchema = z.object({
  ok: z.boolean(),
  status: z.number().optional(),
  error: z.string().optional(),
}).passthrough();

export const ENDPOINT_SCHEMAS: Record<string, Record<string, z.ZodTypeAny>> = {
  metadata: {
    search: SearchResultsSchema,
    getTrack: GenericSongSchema,
    getAlbum: GenericAlbumSchema,
    getArtist: GenericArtistSchema,
    getPlaylist: GenericPlaylistSchema,
    getUserProfile: GenericUserSchema,
    getUserLibrary: GenericLibrarySchema,
    getUserHome: GenericHomeSchema,
    isAuthenticated: z.boolean(),
    getUserPlaylists: z.array(GenericPlaylistSchema),
    getUserAlbums: z.array(GenericSimpleAlbumSchema),
    getUserFollowedArtists: z.array(GenericSimpleArtistSchema),
    getUserSavedTracks: z.array(GenericSongSchema),
    getSimilarTracks: z.array(GenericSongSchema),
  },
  audio: {
    searchAudio: AudioCandidatesSchema,
    getStreamUrl: AudioStreamResultSchema,
  },
  lyrics: {
    getLyrics: LyricsEndpointResultSchema,
  },
  auth: {
    isAuthenticated: z.boolean(),
    getSession: AuthSessionSchema,
    getTokens: AuthSessionSchema,
    isPremium: z.boolean(),
    logout: z.boolean(),
  },
  scrobbling: {
    isConfigured: z.boolean(),
    updateNowPlaying: ScrobbleResultSchema,
    scrobble: ScrobbleResultSchema,
  },
  handoff: {
    isConfigured: z.boolean(),
    start: HandoffResultSchema,
    stop: HandoffResultSchema,
    refresh: HandoffResultSchema,
    publishLocalState: HandoffResultSchema,
    transferTo: HandoffResultSchema,
    sendCommand: HandoffResultSchema,
    setVolume: HandoffResultSchema,
  },
};

const SOURCE_KEY_EXEMPT_NESTED = new Set(['sections', 'all_organized', 'folderAssignments', 'customData']);

export function validateEntitySources(
  payload: unknown,
  expectedSourceId: string,
  path = 'root',
): string[] {
  const errors: string[] = [];
  if (payload === null || payload === undefined || typeof payload !== 'object') {
    return errors;
  }
  if (Array.isArray(payload)) {
    payload.forEach((item, idx) => {
      errors.push(...validateEntitySources(item, expectedSourceId, `${path}[${idx}]`));
    });
    return errors;
  }

  const record = payload as Record<string, unknown>;
  if ('source' in record && typeof record.source === 'string') {
    if (record.source !== expectedSourceId) {
      errors.push(
        `${path}.source expected "${expectedSourceId}", got "${record.source}"`,
      );
    }
  } else if (
    'id' in record &&
    ('title' in record || 'name' in record || 'display_name' in record) &&
    !SOURCE_KEY_EXEMPT_NESTED.has(path)
  ) {
    errors.push(`${path} is missing required "source" field matching "${expectedSourceId}"`);
  }

  for (const [key, val] of Object.entries(record)) {
    if (SOURCE_KEY_EXEMPT_NESTED.has(key)) continue;
    if (val && typeof val === 'object') {
      errors.push(...validateEntitySources(val, expectedSourceId, `${path}.${key}`));
    }
  }
  return errors;
}
