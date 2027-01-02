# wisp Cartridges Architecture

wisp is designed around an open, modular cartridge architecture. Cartridges extend the application with custom audio metadata retrieval, synchronized lyrics fetching, and third-party authentication services.

Every cartridge runs inside an isolated, secure JavaScript environment powered by `flutter_js` (QuickJS on Windows, Linux, and Android; JavaScriptCore on macOS and iOS).

---

## Cartridge Categories & Documentation

The cartridge ecosystem is organized into four distinct categories, each with its own specifications and manifest contracts:

| Type | Directory | Documentation | Description |
|---|---|---|---|
| **Audio** | `cartridges/audio/` | [Audio Cartridges Documentation](audio/README.md) | Supplies direct audio stream candidates and playable stream URLs (e.g. Qobuz, YouTube, SoundCloud). |
| **Auth** | `cartridges/auth/` | [Auth Cartridges Documentation](auth/README.md) | Manages authentication, session vaults, and token renewal. Appears under **Settings -> ACCOUNTS**. |
| **Metadata** | `cartridges/metadata/` | [Metadata Cartridges Documentation](metadata/README.md) | Supplies tracks, albums, artist catalogs, search, user libraries, home feed trays, and canvas visuals. |
| **Lyrics** | `cartridges/lyrics/` | [Lyrics Cartridges Documentation](lyrics/README.md) | Normalizes lyrics into the universal **wisp Lyrics Format (WLF v1.0)** across word, line, and unsynced precision. |
| **Scrobbling** | `cartridges/scrobbling/` | [Scrobbling Cartridges Documentation](scrobbling/README.md) | Reports listening history, now-playing activity, and presence concurrently to services like Spotify and ListenBrainz. |
| **Handoff** | `cartridges/handoff/` | [Handoff Cartridges Documentation](handoff/README.md) | Integrates external remote playback clusters (such as Spotify Connect) into wisp's Handoff device picker and playback controls. |

---

## 1. Cartridge Discovery & Directory Layout

### Discovery
wisp discovers cartridges through two complementary mechanisms:
1. **Local Workspace**: Scans `cartridges/` recursively across `audio/`, `metadata/`, `lyrics/`, and `auth/` subdirectories.
2. **Remote Repository**: Fetches the directory tree from the official GitHub repository (`wizeshi/wisp`).

Installed cartridges reside in the application support directory:
```
<ApplicationSupportDirectory>/cartridges/
  ├── audio/
  │   └── qobuz/
  ├── auth/
  │   ├── spicylyrics/
  │   └── spotify/
  ├── lyrics/
  │   ├── betterlyrics/
  │   ├── lrclib/
  │   ├── spicy-lyrics/
  │   └── spotify/
  └── metadata/
      └── spotify/
  └── scrobbling/
      ├── listenbrainz/
      └── spotify/
  └── handoff/
      └── spotify/
```

Each package folder contains:
- `manifest.json`: Metadata, capabilities, dependencies, and entrypoint definition.
- `index.js`: The JavaScript implementation.
- `icon.png` or `icon.svg` (optional): Branded icon rendered across the marketplace and settings.

---

## 2. Common Manifest Specification (`manifest.json`)

All cartridge manifests share these common fields:

| Field | Type | Description |
|---|---|---|
| `id` | `string` | Unique identifier (e.g. `spotify`, `spicylyrics`). |
| `name` | `string` | Human-readable name. |
| `version` | `string` | Semantic version string (`MAJOR.MINOR.PATCH`). |
| `type` | `string` | Cartridge category: `"auth"`, `"metadata"`, or `"lyrics"`. |
| `entry` | `string` | Main JavaScript script (default: `index.js`). |
| `author` | `string` | Author name or handle. |
| `description` | `string` | Brief description of cartridge functionality. |
| `priority` | `number` | Ordering weight when resolving track metadata or lyrics. |
| `service` | `string?` | Optional service realm identifier for token and session storage. |
| `dependencies` | `string[]?` | List of package identifiers that must be installed/enabled. |
| `homepage` | `string?` | URL for documentation or developer website. |

### Type-Exclusive Manifest Fields

Each category defines exclusive properties in its manifest:

- **Auth Cartridges**:
  - `service` (`string`): **Required** for auth cartridges. Declares the service realm namespace in the session vault for dependent cartridges to link to.
- **Metadata Cartridges**:
  - `capabilities` (`string[]`): **Exclusive to metadata**. Declares discrete features supported: `"search"`, `"home"`, `"canvas"`, `"npv"`, `"library"`, `"playlist_management"`, `"recommendations"`, `"user_profile"`.
- **Lyrics Cartridges**:
  - `supportedSyncModes` (`string[]`): **Exclusive to lyrics**. Array declaring supported precision levels: `"word"`, `"line"`, and/or `"unsynced"`.

---

## 3. Sandbox Runtime APIs (`wisp.*`)

All JavaScript execution takes place within a sandboxed worker. Communication with native Dart subsystems occurs via the injected `wisp` global namespace.

### HTTP Client (`wisp.fetch`)
Executes asynchronous HTTP requests through the native Dart network layer (bypassing browser CORS restrictions and supporting custom TLS options).

```javascript
const response = await wisp.fetch(url, {
  method: 'GET', // 'GET', 'POST', 'PUT', 'DELETE', etc.
  headers: {
    'Accept': 'application/json',
    'Authorization': 'Bearer ' + token
  },
  body: JSON.stringify({ trackId: '...' }), // Optional string or Uint8Array
  label: 'ColorLyrics API'                  // Optional debugging label
});

const status = response.status;     // e.g. 200
const isOk = response.ok;           // Boolean (status in 200..299)
const data = await response.json(); // Parses JSON response
const text = await response.text(); // Raw response text
```

### Service Vault (`wisp.service`)
Persistent encrypted storage for service sessions and credentials.

- `wisp.service.getSession(serviceId)`: Retrieves stored session object for the given service.
- `wisp.service.setSession(serviceId, sessionData)`: Persists session data.
- `wisp.service.clearSession(serviceId)`: Clears stored credentials upon logout.
- `wisp.service.withRefreshLock(serviceId, async () => { ... })`: Acquires a host-level mutex across cartridges to prevent duplicate concurrent token refresh requests.

```javascript
// Saving an API key into the service vault
await wisp.service.setSession('spicylyrics', { apiKey: 'sl_sk_...' });

// Reading credentials
const session = await wisp.service.getSession('spicylyrics');
console.log(session.apiKey);
```

### Authentication Bridge (`wisp.auth`)
Native UI interactions for user login and token acquisition.

#### Interactive Input Dialog (`wisp.auth.promptInput`)
Displays a native Material 3 modal prompting the user for text or secret input (e.g. an API key or token):

```javascript
const result = await wisp.auth.promptInput({
  title: 'SpicyLyrics API Key',
  description: 'Enter your developer API key.',
  label: 'API Key',
  hint: 'sl_sk_...',
  isSecret: true,
  link: 'https://developers.spicylyrics.org',
  linkText: 'Get API Key'
});

if (result && !result.cancelled && result.value) {
  const apiKey = result.value.trim();
  await wisp.service.setSession('spicylyrics', { apiKey: apiKey });
}
```

#### In-App Webview Login (`wisp.auth.openLogin`)
Opens an embedded webview to capture authorization cookies or OAuth redirect tokens:

```javascript
const result = await wisp.auth.openLogin({
  url: 'https://accounts.spotify.com/en/login',
  title: 'Log in to Spotify',
  captureCookies: ['sp_dc', 'sp_key'],
  redirectUrlPrefix: 'https://open.spotify.com'
});
```

#### Token Acquisition (`wisp.auth.getTokens`)
Retrieves active access tokens from an auth cartridge:

```javascript
const tokens = await wisp.auth.getTokens({
  serviceId: 'spotify',
  forceRefresh: false
});

console.log(tokens.accessToken);
```

### Locale & Timezone Context (`wisp.locale`)
Exposes the user's resolved language, region/market override, RFC 9110 `Accept-Language` header, and canonical IANA timezone ID (replacing broken `Intl.DateTimeFormat()` lookups inside QuickJS):

- `wisp.locale.tag`: Normalized BCP-47 tag (e.g. `'pt-PT'`, `'en-US'`, `'en-GB'`).
- `wisp.locale.language`: ISO 639-1 primary language subtag (e.g. `'pt'`, `'en'`).
- `wisp.locale.region`: ISO 3166-1 alpha-2 region from override or OS locale (e.g. `'PT'`).
- `wisp.locale.market`: Explicit user market override (`''` when automatic).
- `wisp.locale.timezone`: Canonical IANA timezone ID (e.g. `'Europe/Lisbon'`, `'UTC'`).
- `wisp.locale.acceptLanguage`: Ready-to-send `Accept-Language` header (e.g. `'pt-PT,pt;q=0.9,en;q=0.5'`).
- `wisp.locale.systemTag`: Raw OS locale BCP-47 tag.
- `wisp.locale.isRtl`: Boolean RTL direction hint.
- `wisp.locale.get()`: Returns a shallow copy of the current locale snapshot.
- `wisp.locale.onChange(listener)`: Subscribes to live locale/region changes and returns an unsubscribe function.

### Cryptographic Utilities (`wisp.crypto`)
High-performance native cryptography primitives:
- `wisp.crypto.totp(base32Secret, { digits, interval })`: Generates RFC 6238 TOTP codes.
- `wisp.crypto.hmacSha1(key, data)`: Computes HMAC-SHA1 signature.
- `wisp.crypto.sha256(text)`: Computes SHA-256 digest.
- `wisp.crypto.randomHex(length)`: Cryptographically secure random hex string generator.

---

## 4. Standard Built-in Cartridges

| Cartridge | Type | Priority | Description |
|---|---|---|---|
| **Spicy Lyrics** (`lyrics/spicy-lyrics`) | `lyrics` | 85 | Word-synced, syllable-synced, duet, and background lyrics via SpicyLyrics Public v1 API. |
| **SpicyLyrics Auth** (`auth/spicylyrics`) | `auth` | 100 | Secure API key input and storage via `wisp.auth.promptInput`. |
| **BetterLyrics** (`lyrics/betterlyrics`) | `lyrics` | 70 | Word-synced and line-synced lyrics via BetterLyrics TTML API. |
| **Spotify** (`lyrics/spotify`) | `lyrics` | 60 | Line-synced and unsynced lyrics via Spotify Color Lyrics API. Sourced using Musixmatch. |
| **Spotify Auth** (`auth/spotify`) | `auth` | 100 | WebPlayer session credentials and token management. |
| **Spotify Metadata** (`metadata/spotify`) | `metadata` | 100 | Track, album, and artist metadata search and catalogs. |
| **LRCLIB** (`lyrics/lrclib`) | `lyrics` | 50 | Line-synced and plain lyrics from the open LRCLIB database. |
---

## 5. Manifest v2 Fields & Cross-Repository Dependencies

Cartridge manifests (`manifest.json`) support:
- `entry`: Bundle entry file relative to the cartridge directory (default `"index.js"`).
- `minAppVersion`: Minimum compatible wisp app version (e.g. `"pre-26.12.1"`).
- `dependencies`: Array containing string shorthands (`"auth/spotify"`) or structured cross-repo objects:

```json
{
  "dependencies": [
    "auth/spotify",
    {
      "id": "auth/apple-music",
      "repo": "alice/cartridges@main",
      "minVersion": "1.0.0"
    }
  ]
}
```

---

## 6. Remote Repositories & `cartridges.json`

Users can add external cartridge repositories in **Settings -> Marketplace -> Manage Repositories** using:
- GitHub shorthand: `owner/repo`, `owner/repo@branch`, or `owner/repo@branch/subpath`
- Full GitHub repository URL (`https://github.com/owner/repo`)
- Direct HTTPS catalog URL (`https://example.com/cartridges.json`)

Repository catalogs publish a `cartridges.json` index (generated with `cartridge index`) listing `id`, `name`, `type`, `version`, `entry`, `path`, `files`, `dependencies`, and `minAppVersion`. When installing cartridges or adding external repositories, wisp displays security trust disclaimers since cartridges execute actual JavaScript code inside wisp.

---

## 7. Security & Capability Scoping

wisp enforces host-side capability-token scoping in `JsCartridgeBridge`:
- `wisp.service`, `wisp.auth`, and `wisp.spotify` access is restricted to the cartridge's declared `service` and any `auth/*` entries in `dependencies`.
- `wisp.storage` keys are isolated per cartridge namespace (`<type>/<id>`).

---

## 8. Cartridge CLI & TypeScript Workflow (`tools/cartridge-cli`)

Author, build, validate, index, and test cartridges locally using QuickJS WASM:

```bash
cd tools/cartridge-cli
npm install && npm run build

# Scaffold a new TypeScript cartridge (default) or --js
node dist/cli.js init ./my-cartridge --type metadata --ts

# Type-check with tsc, bundle to ES2020 CommonJS (index.js), and smoke-load in QuickJS
node dist/cli.js build ./my-cartridge

# Validate manifest.json & QuickJS exports
node dist/cli.js validate ./my-cartridge

# Test ALL exported endpoints against wisp schemas (or pass a single endpoint name)
node dist/cli.js test ./my-cartridge --mock ./my-cartridge/fixtures.mock.json
node dist/cli.js test ./my-cartridge getTrack --mock ./my-cartridge/fixtures.mock.json

# Test with a companion auth cartridge so wisp.auth.getTokens delegates to it
node dist/cli.js test ../cartridges/metadata/spotify search --auth ../cartridges/auth/spotify --mock ./spotify.mock.json --live

# Generate cartridges.json catalog index for a repository
node dist/cli.js index ./cartridges --name "My Cartridges" --author "you"
```

---

## 9. Licensing

Official cartridges in this repository are licensed under the **GNU General Public License v3.0 or later** (`GPL-3.0-or-later`) unless otherwise specified inside the cartridge directory's own `NOTICE.md` or `LICENSE` file.

Notably:
- **`cartridges/audio/spotify`**: Incorporates PlayPlay clean-room resources and WASM ports from `SpotiRip-Lossless` under **CC BY-NC-SA 4.0** (see `cartridges/audio/spotify/NOTICE.md`).
- Cartridges that adapt third-party MIT-licensed code (such as `auth/spotify`, `handoff/spotify`, `metadata/spotify`, and `scrobbling/spotify`) include their required upstream notices in a `NOTICE.md` file inside each cartridge directory.

Third-party service icons (`icon.svg` / `icon.png`) and brand names remain the trademarks of their respective owners and do not imply endorsement or affiliation with wisp.