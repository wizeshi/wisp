// Copyright © 2026 wizeshi
// TypeScript SDK & Host Bridge types for wisp Cartridges.

export type CartridgeType = 'metadata' | 'audio' | 'lyrics' | 'auth';

export type SyncMode = 'unsynced' | 'line' | 'word';

export interface CartridgeDependencyObject {
  id: string;
  repo?: string;
  minVersion?: string;
}

export type CartridgeDependencySpec = string | CartridgeDependencyObject;

export interface CartridgeManifest {
  id: string;
  name: string;
  type: CartridgeType;
  version: string;
  description?: string;
  localizedDescriptions?: Record<string, string>;
  author?: string;
  entry?: string;
  service?: string;
  icon?: string;
  homepage?: string;
  license?: string;
  minAppVersion?: string;
  capabilities?: string[];
  permissions?: string[];
  dependencies?: CartridgeDependencySpec[];
  supportsIsrcSearch?: boolean;
}

export interface GenericSimpleArtist {
  id: string;
  source: string;
  name: string;
  thumbnail_url: string;
  is_pinned?: boolean;
}

export interface GenericSimpleAlbum {
  id: string;
  source: string;
  title: string;
  thumbnail_url: string;
  artists: GenericSimpleArtist[];
  label?: string;
  release_date?: string;
  is_pinned?: boolean;
}

export interface GenericSong {
  id: string;
  source?: string;
  title: string;
  artists: GenericSimpleArtist[];
  thumbnail_url: string;
  explicit: boolean;
  album?: GenericSimpleAlbum | null;
  duration_secs?: number;
  languages?: string[];
}

export interface GenericAlbum {
  id: string;
  source?: string;
  title: string;
  thumbnail_url: string;
  artists: GenericSimpleArtist[];
  label?: string;
  release_date?: string;
  explicit: boolean;
  songs?: GenericSong[] | null;
  duration_secs?: number;
  total?: number;
  has_more?: boolean;
  is_pinned?: boolean;
}

export interface GenericSimpleUser {
  id: string;
  source?: string;
  display_name: string;
  avatar_url?: string;
  follower_count?: number;
  is_following?: boolean;
  is_followed?: boolean;
  color?: number | string | null;
  profile_url?: string | null;
}

export interface GenericSimplePlaylist {
  id: string;
  source?: string;
  title: string;
  thumbnail_url?: string | null;
  owner?: GenericSimpleUser | null;
  follower_count?: number;
  profile_url?: string | null;
}

export interface GenericUser {
  id: string;
  source?: string;
  display_name: string;
  avatar_url?: string;
  follower_count?: number;
  following_count?: number;
  recent_artists?: GenericSimpleArtist[];
  public_playlists?: GenericSimplePlaylist[];
  followers?: GenericSimpleUser[];
  following?: GenericSimpleUser[];
}

export interface PlaylistItem extends GenericSong {
  uid?: string | null;
  added_at?: string | null;
  track_number: number;
}

export interface GenericPlaylist {
  id: string;
  source?: string;
  title: string;
  description?: string;
  thumbnail_url: string;
  author: GenericSimpleUser;
  songs?: PlaylistItem[] | null;
  duration_secs: number;
  total?: number;
  has_more?: boolean;
  is_pinned?: boolean;
}

export interface GenericArtist {
  id: string;
  source?: string;
  name: string;
  thumbnail_url: string;
  monthly_listeners?: number | null;
  followers: number;
  top_songs: GenericSong[];
  albums: GenericSimpleAlbum[];
  description?: string;
  is_pinned?: boolean;
}

export type SearchBestMatchKind = 'track' | 'artist' | 'album' | 'playlist';

export interface SearchBestMatch {
  kind: SearchBestMatchKind;
  track?: GenericSong | null;
  artist?: GenericSimpleArtist | null;
  album?: GenericAlbum | null;
  playlist?: GenericPlaylist | null;
}

export interface SearchResults {
  tracks: GenericSong[];
  artists: GenericSimpleArtist[];
  albums: GenericAlbum[];
  playlists: GenericPlaylist[];
  best_match?: SearchBestMatch | null;
}

export interface GenericLibrary {
  saved_albums: GenericAlbum[];
  saved_playlists: GenericPlaylist[];
  saved_artists: GenericArtist[];
  all_organized?: Array<Record<string, unknown>>;
  folderAssignments?: Record<string, string>;
}

export interface GenericHome {
  sections: Record<string, unknown[]>;
}

export interface LyricSpeaker {
  id?: string;
  name?: string;
  part?: string;
  isOpposite?: boolean;
  isGroup?: boolean;
}

export interface LyricsWord {
  startTimeMs: number;
  endTimeMs: number;
  text: string;
  part?: string;
  isBackground?: boolean;
}

export interface BackgroundVocalLine {
  content?: string;
  text?: string;
  words?: LyricsWord[];
  startTimeMs?: number;
  endTimeMs?: number | null;
}

export interface LyricsLine {
  startTimeMs: number;
  endTimeMs?: number | null;
  content: string;
  words?: LyricsWord[];
  background?: BackgroundVocalLine[];
  backgroundVocals?: BackgroundVocalLine[];
  speaker?: 'left' | 'right' | LyricSpeaker;
  oppositeAligned?: boolean;
  romanizedContent?: string;
  translatedContent?: string;
}

export interface WlfLyricsPayload {
  format: 'wlf';
  version?: string;
  syncType: SyncMode;
  metadata?: {
    cartridge?: string;
    customCartridgeName?: string;
    isRtl?: boolean;
    [key: string]: unknown;
  };
  lines: LyricsLine[];
}

export type LyricsEndpointOutput =
  | WlfLyricsPayload
  | { format: 'ttml'; ttml: string; metadata?: Record<string, unknown> }
  | string
  | null;

export interface AudioSearchQuery {
  title: string;
  artist?: string;
  artists?: string[];
  album?: string;
  durationSecs?: number;
  durationMs?: number;
  isrc?: string;
  sourceTrackId?: string;
  [key: string]: unknown;
}

export interface AudioTrackCandidate {
  id?: string;
  mediaId?: string;
  title: string;
  artist: string;
  album?: string | null;
  durationSecs?: number | null;
  durationMs?: number | null;
  thumbnailUrl?: string | null;
  thumbnail_url?: string | null;
  quality?: string | null;
  qualityLabel?: string | null;
  score?: number;
}

export interface AudioStreamResult {
  url: string;
  headers?: Record<string, string>;
  format?: string;
  bitrate?: number;
  sampleRate?: number;
  bitDepth?: number;
  expiresAt?: string | number | null;
  segmented?: boolean;
  customData?: Record<string, unknown>;
}

export interface AuthSession {
  accessToken?: string;
  refreshToken?: string;
  clientToken?: string;
  cookies?: string | Record<string, string>;
  expiresAt?: number;
  expiresAtMs?: number;
  isPremium?: boolean;
  userId?: string;
  [key: string]: unknown;
}

export interface WispHttpResponse<T = unknown> {
  status: number;
  ok: boolean;
  headers: Record<string, string>;
  body: string;
  text(): string;
  json<R = T>(): R;
}

export interface WispFetchOptions {
  method?: string;
  headers?: Record<string, string>;
  body?: string;
  timeoutMs?: number;
}

export interface WispPromptField {
  key: string;
  label: string;
  hint?: string;
  obscure?: boolean;
  required?: boolean;
  defaultValue?: string;
}

export interface WispLocaleInfo {
  tag: string;
  language: string;
  region: string;
  market: string;
  timezone: string;
  acceptLanguage: string;
  systemTag: string;
  isRtl: boolean;
}

export interface WispLocaleApi extends Readonly<WispLocaleInfo> {
  get(): WispLocaleInfo;
  onChange(listener: (locale: WispLocaleInfo) => void): () => void;
}

export interface WispBridge {
  locale: WispLocaleApi;
  fetch<T = unknown>(url: string, options?: WispFetchOptions): Promise<WispHttpResponse<T>>;
  storage: {
    get<T = unknown>(key: string): Promise<T | null>;
    set(key: string, value: unknown): Promise<boolean>;
    delete(key: string): Promise<boolean>;
  };
  service: {
    getSession(serviceId: string): Promise<AuthSession | null>;
    setSession(serviceId: string, session: AuthSession): Promise<boolean>;
    clearSession(serviceId: string): Promise<boolean>;
    withRefreshLock<T>(serviceId: string, fn: () => Promise<T>): Promise<T>;
  };
  auth: {
    getTokens(options: { serviceId: string; forceRefresh?: boolean }): Promise<AuthSession | null>;
    openLogin(options: Record<string, unknown>): Promise<Record<string, unknown> | null>;
    promptInput(options: {
      title: string;
      message?: string;
      fields: WispPromptField[];
    }): Promise<Record<string, string> | null>;
    login?(serviceId: string): Promise<boolean>;
    logout?(serviceId: string): Promise<boolean>;
  };
  spotify: {
    getTokens(forceRefresh?: boolean): Promise<AuthSession | null>;
  };
  crypto: {
    randomHex(byteLength: number): Promise<string>;
    totp(base32Secret: string, options?: { stepSeconds?: number; digits?: number }): Promise<string>;
    md5(input: string): Promise<string>;
    sha1(input: string): Promise<string>;
    sha256(input: string): Promise<string>;
    hmacSha256(key: string, data: string): Promise<string>;
    generateP256KeyPair(): Promise<{ publicKeyHex: string; privateKeyHex: string; publicKeySpkiB64?: string }>;
    decryptEcdhAesGcm(params: {
      clientPrivHex: string;
      serverPubKey: string;
      bodyB64: string;
      salt?: string;
      info?: string;
      aad?: string;
      gunzip?: boolean;
      parseJson?: boolean;
    }): Promise<unknown>;
    decryptJumoPayload(params: Record<string, unknown>): Promise<unknown>;
  };
  audio: {
    resolveKey(params: Record<string, unknown>): Promise<{ keyHex: string; [key: string]: unknown }>;
  };
}

export interface AuthCartridge {
  login(): Promise<boolean | AuthSession | null>;
  logout(): Promise<boolean>;
  getSession(): Promise<AuthSession | null>;
  isAuthenticated(): Promise<boolean>;
  getTokens?(forceRefresh?: boolean): Promise<AuthSession | null>;
  isPremium?(): Promise<boolean>;
}

export interface AudioCartridge {
  searchAudio(query: AudioSearchQuery | string, opts?: Record<string, unknown>): Promise<AudioTrackCandidate[]>;
  getStreamUrl(candidate: AudioTrackCandidate | string, opts?: Record<string, unknown>): Promise<AudioStreamResult>;
}

export interface LyricsCartridgeModule {
  getLyrics(query: {
    trackId?: string;
    title: string;
    artist: string;
    artists?: string[];
    album?: string;
    durationSecs?: number;
    durationMs?: number;
    syncMode?: SyncMode;
    isrc?: string;
  }): Promise<LyricsEndpointOutput>;
}

export interface MetadataCartridgeModule {
  search?(query: string, opts?: Record<string, unknown>): Promise<SearchResults>;
  getTrack?(id: string): Promise<GenericSong>;
  getAlbum?(id: string): Promise<GenericAlbum>;
  getArtist?(id: string): Promise<GenericArtist>;
  getPlaylist?(id: string, opts?: Record<string, unknown>): Promise<GenericPlaylist>;
  getUserProfile?(id: string): Promise<GenericUser>;
  getUserHome?(opts?: Record<string, unknown>): Promise<GenericHome>;
  getUserLibrary?(opts?: Record<string, unknown>): Promise<GenericLibrary>;
  isAuthenticated?(): Promise<boolean>;
  login?(): Promise<boolean>;
  logout?(): Promise<boolean>;
  [endpoint: string]: ((...args: any[]) => Promise<unknown>) | unknown;
}

declare global {
  const wisp: WispBridge;
}
