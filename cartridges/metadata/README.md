# wisp Metadata Cartridges Specification

Metadata cartridges (`type: "metadata"`) supply musical data across wisp, including track metadata, catalog searches, albums, artist top tracks, discographies, playlists, recommendations, and animated canvas visuals.

---

## 1. Directory Structure

```
cartridges/metadata/{id}/
  ├── manifest.json
  ├── index.js
  └── icon.png (or icon.svg)
```

---

## 2. Manifest Specification (`manifest.json`)

### Common Fields
- `id` (`string`): Unique cartridge ID (e.g. `spotify`).
- `name` (`string`): Display name.
- `version` (`string`): SemVer version string.
- `type` (`string`): Must be `"metadata"`.
- `entry` (`string`): Main JavaScript entrypoint (default: `index.js`).
- `author` (`string`): Author name.
- `description` (`string`): Description of cartridge features.
- `priority` (`number`): Resolution precedence when aggregating metadata sources.
- `homepage` (`string?`): Documentation or service homepage.

### Exclusive Metadata Manifest Fields
| Field | Type | Description |
|---|---|---|
| `capabilities` | `string[]` | **Exclusive to metadata**. List of discrete features supported by this metadata cartridge. Used by wisp to conditionally display UI features (like home feed tabs, canvas video backgrounds, recommendation rows, or playlist editor buttons). |
| `service` | `string?` | Optional service realm identifier for token retrieval from the session vault. |
| `dependencies` | `string[]?` | Package dependencies (e.g. `["auth/spotify"]`). |

### Supported Metadata Capabilities
wisp recognizes the following capability flags in `manifest.json`:

| Capability Flag | Identifier in Code | Description |
|---|---|---|
| `"search"` | `MetadataCapability.search` | General search across tracks, albums, artists, and playlists. |
| `"home"` | `MetadataCapability.home` | Populates the Home feed (`getUserHome()` returning section trays and shelves). |
| `"canvas"` | `MetadataCapability.canvas` | Provides looped video canvas URLs (`getCanvasUrl(trackId)`). |
| `"npv"` | `MetadataCapability.npv` | Now-playing view extra metadata (release notes, extended artist credits). |
| `"library"` | `MetadataCapability.library` | Reads user's saved albums, playlists, and artists (`getUserLibrary()`). |
| `"library_write"` | `MetadataCapability.libraryWrite` | Mutates library membership (save/unsave albums, playlists, shows, episodes; follow artists; like tracks). Treated as supported when `"library"` is declared for backwards compatibility. |
| `"playlist_management"` | `MetadataCapability.playlistManagement` | Creates, renames, deletes, and edits tracks in playlists. |
| `"folder_management"` | `MetadataCapability.folderManagement` | Remote folder CRUD (`createFolder`, `renameFolder`, `deleteFolder`, `moveInRootlist`). |
| `"recommendations"` | `MetadataCapability.recommendations` | Provides radio and track recommendations (`getRecommended()`, `getSimilarTracks()`). |
| `"radio"` | `MetadataCapability.radio` | Provides seed-based radio playlists (`getRadioPlaylistId(type, id)`). Treated as supported when `"recommendations"` is declared. |
| `"user_profile"` | `MetadataCapability.userProfile` | User profile avatar, following, and followers metadata. |
| `"user_social"` | `MetadataCapability.userSocial` | Follow/unfollow users, block/unblock, hide listening activity, edit own profile name, friends activity feed. |
| `"track_credits"` | `MetadataCapability.trackCredits` | Grouped track credits (`getTrackCredits(trackId)`). |
| `"taste_profile"` | `MetadataCapability.tasteProfile` | Read/write recommendation exclusions (`getIgnoredTrackIds()`, `setTrackExcludedFromTaste()`). |
| `"dj"` | `MetadataCapability.dj` | Overrides wisp's built-in DJ with a cartridge-backed DJ session (`getDJCapabilities()`, `startDJSession()`, `nextDJSegment()`). |
| `"podcasts"` | `MetadataCapability.podcasts` | Podcast shows, episodes, transcripts, and show/episode saving. |

### Example Manifest
```json
{
  "id": "spotify",
  "name": "Spotify",
  "version": "1.1.4",
  "type": "metadata",
  "entry": "index.js",
  "author": "wizeshi",
  "description": "Spotify catalog, search, albums, artists, playlists, user library, and canvas metadata cartridge.",
  "service": "spotify",
  "dependencies": ["auth/spotify"],
  "capabilities": [
    "search",
    "home",
    "canvas",
    "npv",
    "library",
    "playlist_management",
    "recommendations",
    "user_profile"
  ],
  "priority": 100,
  "homepage": "https://spotify.com"
}
```

---

## 3. JavaScript Interface Methods

A metadata cartridge implements or exports methods depending on its declared capabilities:

### Core Catalog Methods
```javascript
// Search catalog
async function search(query, types = ['track', 'album', 'artist', 'playlist'], limit = 20) {
  // Returns: { tracks: [...], albums: [...], artists: [...], playlists: [...] }
}

// Search track by International Standard Recording Code (ISRC)
async function searchByIsrc(isrc) {
  // Returns: GenericSong or null
}

// Track details
async function getTrack(id) {
  // Returns: GenericSong
}

// Batch track details (chunked to 50 items)
async function getTracks(ids) {
  // Returns: Array of GenericSong
}

// Album details and tracklist
async function getAlbum(id) {
  // Returns: GenericAlbum
}

// Artist bio, top tracks, and albums
async function getArtist(id) {
  // Returns: GenericArtist
}

// Playlist details and tracks
async function getPlaylist(id) {
  // Returns: GenericPlaylist
}

// Shareable Web URL for any entity
async function getShareUrl(type, id) {
  // type: 'track' | 'album' | 'artist' | 'playlist'
  // Returns: string URL or null
}
```

### Capability-Specific Methods
```javascript
// Capability: "canvas"
async function getCanvasUrl(trackId) {
  // Returns: string URL of canvas MP4 video, or null
}

// Capability: "home"
async function getUserHome() {
  // Returns: { sections: { 'Recently Played': [...], 'Featured': [...] } }
}

// Capability: "library"
async function getUserLibrary(options = {}) {
  // options: { sortMode: 'recent' | 'alphabetical' | 'recentlyAdded' }
  // Returns: { saved_albums: [...], saved_playlists: [...], saved_artists: [...] }
}

async function getUserPlaylists() {
  // Returns: List of GenericPlaylist
}

// Capability: "playlist_management"
async function createPlaylist(options) { ... }
async function renamePlaylist(playlistId, name) { ... }
async function updatePlaylistDetails(playlistId, { name, description, isPublic }) { ... }
async function deletePlaylist(playlistId) { ... }
async function addTracksToPlaylist(playlistId, trackIds) { ... }
async function removeTracksFromPlaylist(playlistId, trackIds) { ... }
async function reorderPlaylistTracks(playlistId, oldIndex, newIndex) { ... }

// Capability: "recommendations"
async function getRecommended({ seedTracks, seedArtists, limit }) { ... }
async function getSimilarTracks(trackId, limit) { ... }

// Capability: "dj"
async function getDJCapabilities(options = {}) {
  // Returns: {
  //   available: boolean,
  //   providerId: string,
  //   displayName: string,
  //   supportsPrompts: boolean,
  //   supportsVibeSwitch: boolean,
  //   supportsCommentary: boolean,
  //   suggestions: string[],
  //   transientError?: boolean,
  //   unavailableReason?: string
  // }
}

async function startDJSession({ prompt, language, market } = {}) {
  // Returns DJSessionPage: {
  //   sessionId: string,
  //   providerId: string,
  //   tracks: GenericSong[], // may include narration clips (is_narration: true)
  //   nextCursor: object | null,
  //   message?: string,
  //   missedVoice?: boolean,
  //   hasMore: boolean
  // }
}

async function nextDJSegment({ sessionId, cursor, reason, prompt, language, market }) {
  // reason: 'continue' | 'switch_vibe' | 'prompt'
  // Returns DJSessionPage
}

// Track favorites & library mutations
async function likeTrack(id) { ... }
async function unlikeTrack(id) { ... }
async function savePlaylist(playlistId) { ... }
async function unsavePlaylist(playlistId) { ... }
async function setPlaylistPublic(playlistId, isPublic) { ... }
async function movePlaylistItems(playlistId, uids, position) { ... }
async function getCuratedStatus(trackIds) {
  // Returns: Array of booleans or Map indicating saved/liked status
}

// Optional Entity Permissions API
// Option A: unified dispatcher
async function getEntityPermissions(type, id, context = {}) {
  // type: 'playlist' | 'album' | 'artist' | 'user' | 'track' | 'show' | 'episode' | 'folder'
  // Returns the matching snake_case permission object (e.g. is_owner, can_save_to_library, can_delete).
}

// Option B: granular overrides (optional)
async function playlistPermissions(playlistId, context = {}) { ... }
async function albumPermissions(albumId, context = {}) { ... }
async function artistPermissions(artistId, context = {}) { ... }
async function userPermissions(userId, context = {}) { ... }
async function trackPermissions(trackId, context = {}) { ... }
async function showPermissions(showId, context = {}) { ... }
async function episodePermissions(episodeId, context = {}) { ... }
async function folderPermissions(folderId, context = {}) { ... }
async function getEditablePlaylistIds() { return []; }

// Optional remote folder management (capability: "folder_management")
async function createFolder({ name, position }) { ... }
async function renameFolder(folderId, newName) { ... }
async function deleteFolder(folderId) { ... }
async function moveInRootlist(uris, position) { ... }

// Optional social & discovery (capabilities: "user_social", "track_credits", "taste_profile", "radio")
async function followUser(userId) { ... }
async function unfollowUser(userId) { ... }
async function editUserProfile({ displayName }) { ... }
async function blockUser(userId) { ... }
async function unblockUser(userId) { ... }
async function setUserActivityHidden(userId, hidden) { ... }
async function getIgnoredTrackIds() { return []; }
async function setTrackExcludedFromTaste(trackId, excluded) { ... }
async function getTrackCredits(trackId) { ... }
async function getRadioPlaylistId(type, id) { ... }
async function getFriendsActivity() { return []; }
async function getWhatsNewFeed({ limit } = {}) { return []; }
async function markWhatsNewSeen({ itemIds } = {}) { ... }
async function getRecentSearches({ limit } = {}) { return []; }
async function saveRecentSearch(item) { ... }
async function removeRecentSearch(item) { ... }
async function getSearchSuggestions(query) { return []; }
```

---

## 4. Entity Schemas

### `GenericSong`
```json
{
  "id": "track_id",
  "source": "spotify",
  "title": "Song Title",
  "artist": "Lead Artist",
  "album": "Album Name",
  "album_id": "album_id",
  "thumbnail_url": "https://...",
  "duration_secs": 215,
  "explicit": false,
  "artists": [
    { "id": "artist_id", "name": "Artist Name", "thumbnail_url": "https://..." }
  ],
  "is_narration": false,
  "narration_text": "Optional stripped transcript when is_narration is true",
  "direct_stream_url": "Optional unauthenticated MP3/audio URL for narration",
  "narration_audio_base64": "Optional base64 audio fallback for narration"
}
```

### `GenericAlbum`
```json
{
  "id": "album_id",
  "source": "spotify",
  "title": "Album Title",
  "thumbnail_url": "https://...",
  "artists": [...],
  "tracks": [ /* GenericSong objects */ ],
  "release_date": "2024-05-10T00:00:00.000Z",
  "label": "Record Label",
  "explicit": false
}
```

---

## 5. Source Linking Contract & Cartridge Icons

### The `source` Linking Contract
Every entity returned by a metadata cartridge (`GenericSong`, `GenericAlbum`, `GenericArtist`, `GenericPlaylist`, `GenericSimpleUser`) **MUST** set its `"source"` property to match the canonical cartridge `id` declared in its `manifest.json` (e.g., `"source": "spotify"`):

- **Origin-First Resolution**: When navigating to an album, playlist, or artist detail view, wisp reads the entity's `source` and directs initial fetches and cache lookups to that specific cartridge first.
- **Heterogeneous Playlists & Queues**: wisp supports playlists and playback queues composed of tracks from multiple cartridges. The `source` property on each track item allows `MetadataManager.getTracksForItems` to segment items by origin, query the corresponding metadata cartridges concurrently, and preserve original ordering.
- **Audio Matching & Fallback**: Playback coordinators use `source` to identify which metadata catalog owns the track ID and ISRC, ensuring accurate stream resolution against audio cartridges.

### Cartridge Icons
Each cartridge directory should include an icon asset in its root directory:
```
cartridges/metadata/{id}/
  ├── manifest.json
  ├── index.js
  └── icon.svg (or icon.png)
```
- **Vector Preferred**: `icon.svg` is strongly recommended for clean scaling across high-DPI desktop and mobile screens.
- **Dynamic Resolution**: wisp automatically discovers and displays cartridge icons via `CartridgeIcon(cartridgeId: entity.source, type: 'metadata')` across search bars, source filters, and detail badges. If no icon asset is provided, wisp gracefully falls back to default category icons.



---

## CLI Validation & Testing

Verify manifest and endpoint outputs against wisp generic templates using the Cartridge CLI:

```bash
cartridge build .       # if authoring in TypeScript (using @wisp/cartridge-sdk)
cartridge validate .
cartridge test . --mock ./fixtures.mock.json
```