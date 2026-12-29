import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { afterEach, describe, expect, it } from 'vitest';
import { validateCartridge } from '../src/commands/validate.js';
import { buildCartridge } from '../src/commands/build.js';
import { initCartridge } from '../src/commands/init.js';
import { runCartridgeTests } from '../src/commands/test.js';
import { generateCartridgeIndex } from '../src/commands/index.js';
import {
  AudioCandidatesSchema,
  AudioStreamResultSchema,
  GenericAlbumSchema,
  GenericArtistSchema,
  GenericHomeSchema,
  GenericLibrarySchema,
  GenericPlaylistSchema,
  GenericSongSchema,
  SearchResultsSchema,
  WlfLyricsPayloadSchema,
  validateEntitySources,
} from '../src/schemas/generic.js';

const cliRoot = fileURLToPath(new URL('..', import.meta.url));
const repoRoot = resolve(cliRoot, '../..');
const cartridgesRoot = resolve(repoRoot, 'cartridges');
const fixturesRoot = resolve(cliRoot, 'fixtures');

const tempDirs: string[] = [];

function createTempDir(prefix: string): string {
  const dir = mkdtempSync(join(tmpdir(), prefix));
  tempDirs.push(dir);
  return dir;
}

afterEach(() => {
  while (tempDirs.length > 0) {
    const dir = tempDirs.pop()!;
    rmSync(dir, { recursive: true, force: true });
  }
});

describe('Built-in wisp Cartridges Validation', () => {
  const builtInPaths = [
    'audio/deezer',
    'audio/qobuz',
    'audio/soundcloud',
    'audio/spotify',
    'auth/deezer',
    'auth/spicylyrics',
    'auth/spotify',
    'lyrics/betterlyrics',
    'lyrics/lrclib',
    'lyrics/spicylyrics',
    'lyrics/spotify',
    'metadata/spotify',
  ];

  for (const rel of builtInPaths) {
    it(`validates ${rel} inside QuickJS WASM`, async () => {
      const fullPath = join(cartridgesRoot, rel);
      const res = await validateCartridge(fullPath);
      expect(res.errors, `Validation errors for ${rel}`).toEqual([]);
      expect(res.valid).toBe(true);
      expect(res.exportedEndpoints.length).toBeGreaterThan(0);
    });
  }
});

describe('Canonical Fixture Schemas', () => {
  const fixtureChecks: Array<{ file: string; schema: { safeParse: (v: unknown) => any }; sourceCheck?: boolean }> = [
    { file: 'generic_song.json', schema: GenericSongSchema, sourceCheck: true },
    { file: 'generic_album.json', schema: GenericAlbumSchema, sourceCheck: true },
    { file: 'generic_artist.json', schema: GenericArtistSchema, sourceCheck: true },
    { file: 'generic_playlist.json', schema: GenericPlaylistSchema, sourceCheck: true },
    { file: 'search_results.json', schema: SearchResultsSchema, sourceCheck: true },
    { file: 'generic_library.json', schema: GenericLibrarySchema, sourceCheck: true },
    { file: 'generic_home.json', schema: GenericHomeSchema, sourceCheck: false },
    { file: 'wlf_word.json', schema: WlfLyricsPayloadSchema, sourceCheck: false },
    { file: 'audio_candidates.json', schema: AudioCandidatesSchema, sourceCheck: false },
    { file: 'audio_stream.json', schema: AudioStreamResultSchema, sourceCheck: false },
  ];

  for (const { file, schema, sourceCheck } of fixtureChecks) {
    it(`matches Zod contract for fixture ${file}`, () => {
      const data = JSON.parse(readFileSync(join(fixturesRoot, file), 'utf8'));
      const parsed = schema.safeParse(data);
      expect(parsed.success).toBe(true);
      if (sourceCheck) {
        expect(validateEntitySources(data, 'spotify')).toEqual([]);
      }
    });
  }
});

describe('Cartridge CLI Authoring & Testing Workflow', () => {
  it('supports TypeScript metadata cartridge: init -> build -> validate -> test (all & single endpoint)', async () => {
    const dir = join(createTempDir('wisp-ts-meta-'), 'example-meta');
    await initCartridge(dir, {
      type: 'metadata',
      ts: true,
      id: 'example-meta',
      name: 'Example Metadata',
      author: 'tester',
    });

    const buildRes = await buildCartridge(dir);
    expect(buildRes.errors).toEqual([]);
    expect(buildRes.success).toBe(true);
    expect(buildRes.tsChecked).toBe(true);
    expect(existsSync(join(dir, 'index.js'))).toBe(true);

    const valRes = await validateCartridge(dir);
    expect(valRes.valid).toBe(true);
    expect(valRes.exportedEndpoints).toEqual(['search', 'getTrack']);

    // Default mode (no endpoint argument) tests ALL exported endpoints
    const testAllRes = await runCartridgeTests(dir);
    expect(testAllRes.passed).toBe(true);
    expect(testAllRes.testedEndpoints.map((e) => e.endpoint)).toEqual(['search', 'getTrack']);

    // Passing explicit single endpoint tests ONLY that endpoint
    const testSingleRes = await runCartridgeTests(dir, { endpoint: 'getTrack' });
    expect(testSingleRes.passed).toBe(true);
    expect(testSingleRes.testedEndpoints.map((e) => e.endpoint)).toEqual(['getTrack']);
  });

  it('supports audio JS, lyrics TS, and auth JS scaffold + test --mock', async () => {
    const tmp = createTempDir('wisp-multi-type-');

    const audioDir = join(tmp, 'sample-audio');
    await initCartridge(audioDir, { type: 'audio', js: true, id: 'sample-audio' });
    const audioTest = await runCartridgeTests(audioDir);
    expect(audioTest.passed, JSON.stringify(audioTest)).toBe(true);
    expect(audioTest.testedEndpoints.map((e) => e.endpoint)).toEqual(['searchAudio', 'getStreamUrl']);

    const lyricsDir = join(tmp, 'sample-lyrics');
    await initCartridge(lyricsDir, { type: 'lyrics', ts: true, id: 'sample-lyrics' });
    const lyricsBuild = await buildCartridge(lyricsDir);
    expect(lyricsBuild.success).toBe(true);
    const lyricsTest = await runCartridgeTests(lyricsDir);
    expect(lyricsTest.passed).toBe(true);
    expect(lyricsTest.testedEndpoints.map((e) => e.endpoint)).toEqual(['getLyrics']);

    const authDir = join(tmp, 'sample-auth');
    await initCartridge(authDir, { type: 'auth', js: true, id: 'sample-auth' });
    const authTest = await runCartridgeTests(authDir);
    expect(authTest.passed).toBe(true);
    expect(authTest.testedEndpoints.map((e) => e.endpoint)).toEqual([
      'isAuthenticated',
      'getSession',
      'getTokens',
    ]);
  });

  it('generates valid cartridges.json catalog index across built-in cartridges', () => {
    const outDir = createTempDir('wisp-index-');
    const outputFile = join(outDir, 'cartridges.json');
    const { index } = generateCartridgeIndex(cartridgesRoot, {
      output: outputFile,
      name: 'wisp Official',
      author: 'wizeshi',
      repo: 'wizeshi/wisp@main',
    });

    expect(existsSync(outputFile)).toBe(true);
    expect(index.indexVersion).toBe(1);
    expect(index.cartridges).toHaveLength(16);
    const keys = index.cartridges.map((c) => `${c.type}/${c.id}`);
    expect(keys).toEqual([...keys].sort());
    expect(keys).toContain('audio/deezer');
    expect(keys).toContain('audio/qobuz');
    expect(keys).toContain('audio/soundcloud');
    expect(keys).toContain('auth/deezer');
    expect(keys).toContain('metadata/spotify');

    const byKey = new Map(index.cartridges.map((c) => [`${c.type}/${c.id}`, c]));
    expect(byKey.get('metadata/spotify')?.priority).toBe(100);
    expect(byKey.get('audio/spotify')?.priority).toBe(75);
    expect(byKey.get('audio/spotify')?.supportsEpisodes).toBe(true);
    expect(byKey.get('audio/spotify')?.supportedQualities).toEqual([
      'standard',
      'high',
      'lossless',
      'hiRes',
    ]);
    expect(byKey.get('audio/qobuz')?.priority).toBe(90);
    expect(byKey.get('lyrics/spicylyrics')?.priority).toBe(85);
    expect(byKey.get('lyrics/spicylyrics')?.supportedSyncModes).toEqual([
      'word',
      'line',
      'unsynced',
    ]);
  });
});

describe('Negative & Sandbox Security Checks', () => {
  it('rejects invalid manifest.json', async () => {
    const dir = createTempDir('wisp-bad-manifest-');
    writeFileSync(join(dir, 'manifest.json'), JSON.stringify({ id: 'broken', version: 'not-semver' }));
    const res = await validateCartridge(dir);
    expect(res.valid).toBe(false);
    expect(res.errors.some((e) => e.includes('manifest'))).toBe(true);
  });

  it('rejects metadata entity output missing or mismatching source === manifest.id', async () => {
    const dir = createTempDir('wisp-bad-source-');
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({ id: 'my-meta', name: 'My Meta', type: 'metadata', version: '1.0.0' }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async search() {
          return {
            tracks: [{ id: 't1', source: 'wrong-source', title: 'X', artists: [], thumbnail_url: '', explicit: false }],
            artists: [], albums: [], playlists: [], best_match: null
          };
        }
      };`,
    );
    const res = await runCartridgeTests(dir);
    expect(res.passed).toBe(false);
    expect(res.testedEndpoints[0].errors.join('\n')).toContain('expected "my-meta"');
  });

  it('rejects malformed generic schema shape', async () => {
    const dir = createTempDir('wisp-bad-schema-');
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({ id: 'bad-shape', name: 'Bad Shape', type: 'metadata', version: '1.0.0' }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async search() {
          return {
            tracks: [{ id: 't1', source: 'bad-shape', title: 'X', artists: [], thumbnail_url: '', explicit: 'yes' }],
            artists: [], albums: [], playlists: [], best_match: null
          };
        }
      };`,
    );
    const res = await runCartridgeTests(dir);
    expect(res.passed).toBe(false);
    expect(res.testedEndpoints[0].errors.join('\n')).toContain('explicit');
  });

  it('blocks Node globals (process, Buffer, require) inside QuickJS WASM sandbox', async () => {
    const dir = createTempDir('wisp-no-node-');
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({ id: 'node-leak', name: 'Node Leak', type: 'lyrics', version: '1.0.0' }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async getLyrics() {
          if (typeof process !== 'undefined') return process.env.SECRET;
          if (typeof Buffer !== 'undefined') return Buffer.from('x').toString();
          const fs = require('fs');
          return fs.readFileSync('/etc/passwd', 'utf8');
        }
      };`,
    );
    const res = await runCartridgeTests(dir);
    expect(res.passed).toBe(false);
    expect(res.testedEndpoints[0].errors.join('\n')).toMatch(/require|not defined|ReferenceError/i);
  });

  it('blocks unauthorized cross-service access not declared in manifest', async () => {
    const dir = createTempDir('wisp-scope-');
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({
        id: 'sneaky',
        name: 'Sneaky',
        type: 'lyrics',
        version: '1.0.0',
        service: 'sneaky',
      }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async getLyrics() {
          return await wisp.service.getSession('spotify');
        }
      };`,
    );
    const res = await runCartridgeTests(dir);
    expect(res.passed).toBe(false);
    expect(res.testedEndpoints[0].errors.join('\n')).toContain('Permission denied');
  });
});

describe('Auth Cartridge Delegation (--auth) & Session Schema', () => {
  const spotifyMocks = {
    sessions: {
      spotify: {
        cookies: { sp_dc: 'mock_sp_dc_cookie' },
      },
    },
    mockFetch: [
      {
        url: 'secrets.json',
        body: [{ version: 61, secret: '1234567890' }],
      },
      {
        url: 'https://open.spotify.com/api/token',
        body: {
          accessToken: 'minted_access_token',
          clientId: 'spotify_web_client_id',
          accessTokenExpirationTimestampMs: 1999999999999,
        },
      },
      {
        url: 'https://clienttoken.spotify.com/v1/clienttoken',
        method: 'POST',
        body: {
          response_type: 'RESPONSE_GRANTED_TOKEN_RESPONSE',
          granted_token: { token: 'minted_client_token' },
        },
      },
      {
        url: 'https://api-partner.spotify.com/pathfinder/v2/query',
        method: 'POST',
        body: {
          data: { me: { account: { product: 'PREMIUM' } } },
        },
      },
    ],
  };

  it('validates real cartridges/auth/spotify getTokens returning object cookies and expiresAtMs', async () => {
    const tmp = createTempDir('wisp-auth-spotify-');
    const mockFile = join(tmp, 'mock.json');
    writeFileSync(mockFile, JSON.stringify({ ...spotifyMocks, endpoints: { getTokens: [false] } }));

    const res = await runCartridgeTests(join(cartridgesRoot, 'auth/spotify'), {
      endpoint: 'getTokens',
      mockPath: mockFile,
    });
    expect(res.errors).toEqual([]);
    expect(res.passed, JSON.stringify(res.testedEndpoints)).toBe(true);
    expect(res.testedEndpoints[0].outputPreview).toContain('minted_access_token');
  });

  it('delegates wisp.auth.getTokens to --auth cartridge and shares minted session', async () => {
    const tmp = createTempDir('wisp-meta-with-auth-');
    const metaDir = join(tmp, 'meta-spotify-dep');
    mkdirSync(metaDir);
    writeFileSync(
      join(metaDir, 'manifest.json'),
      JSON.stringify({
        id: 'spotify',
        name: 'Test Spotify Meta',
        type: 'metadata',
        version: '1.0.0',
        service: 'spotify',
        dependencies: ['auth/spotify'],
      }),
    );
    writeFileSync(
      join(metaDir, 'index.js'),
      `module.exports = {
        async search(query) {
          const tokens = await wisp.auth.getTokens({ serviceId: 'spotify' });
          if (!tokens || tokens.accessToken !== 'minted_access_token' || tokens.clientToken !== 'minted_client_token') {
            throw new Error('Expected delegated tokens from auth/spotify, got: ' + JSON.stringify(tokens));
          }
          const again = await wisp.service.getSession('spotify');
          if (!again || !again.isPremium) {
            throw new Error('Expected minted session in shared service vault');
          }
          return {
            tracks: [{
              id: 't1',
              source: 'spotify',
              title: String(query),
              artists: [],
              thumbnail_url: '',
              explicit: false
            }],
            artists: [],
            albums: [],
            playlists: [],
            best_match: null
          };
        }
      };`,
    );
    const mockFile = join(tmp, 'mock.json');
    writeFileSync(mockFile, JSON.stringify(spotifyMocks));

    const res = await runCartridgeTests(metaDir, {
      endpoint: 'search',
      mockPath: mockFile,
      authPaths: [join(cartridgesRoot, 'auth/spotify')],
    });
    expect(res.errors).toEqual([]);
    expect(res.passed, JSON.stringify(res.testedEndpoints)).toBe(true);
  });

  it('enforces capability scoping even when --auth cartridge is loaded', async () => {
    const tmp = createTempDir('wisp-auth-scope-');
    const dir = join(tmp, 'undeclared-meta');
    mkdirSync(dir);
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({
        id: 'other',
        name: 'Other',
        type: 'metadata',
        version: '1.0.0',
        service: 'other',
      }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async search() {
          return await wisp.auth.getTokens({ serviceId: 'spotify' });
        }
      };`,
    );
    const mockFile = join(tmp, 'mock.json');
    writeFileSync(mockFile, JSON.stringify(spotifyMocks));

    const res = await runCartridgeTests(dir, {
      endpoint: 'search',
      mockPath: mockFile,
      authPaths: [join(cartridgesRoot, 'auth/spotify')],
    });
    expect(res.passed).toBe(false);
    expect(res.testedEndpoints[0].errors.join('\n')).toContain('Permission denied');
  });

  it('validates Spotify-shaped search playlists with author and omitted songs', async () => {
    const tmp = createTempDir('wisp-search-playlists-');
    const dir = join(tmp, 'spotify-search-shape');
    mkdirSync(dir);
    writeFileSync(
      join(dir, 'manifest.json'),
      JSON.stringify({ id: 'spotify', name: 'Spotify', type: 'metadata', version: '1.0.0' }),
    );
    writeFileSync(
      join(dir, 'index.js'),
      `module.exports = {
        async search() {
          return {
            tracks: [],
            artists: [],
            albums: [{
              id: 'alb1',
              source: 'spotify',
              title: 'Discovery',
              thumbnail_url: '',
              artists: [],
              label: '',
              release_date: '2001-03-12T00:00:00.000Z',
              explicit: false,
              duration_secs: 0
            }],
            playlists: [{
              id: 'pl1',
              source: 'spotify',
              title: 'Night Drive',
              description: '',
              thumbnail_url: '',
              author: {
                id: '',
                source: 'spotify',
                display_name: 'Spotify User',
                avatar_url: ''
              },
              duration_secs: 0
            }],
            best_match: null
          };
        }
      };`,
    );
    const res = await runCartridgeTests(dir, { endpoint: 'search' });
    expect(res.errors).toEqual([]);
    expect(res.passed, JSON.stringify(res.testedEndpoints)).toBe(true);
  });
});
