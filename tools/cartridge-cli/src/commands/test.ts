import { existsSync, readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import pc from 'picocolors';
import { ZodError } from 'zod';
import { validateCartridge } from './validate.js';
import {
  ENDPOINT_SCHEMAS,
  validateEntitySources,
} from '../schemas/generic.js';
import { resolveEntryFile } from '../schemas/manifest.js';
import {
  LoadedCartridgeSandbox,
  loadCartridgeInQuickJS,
  MockFixtureFile,
} from '../runtime/quickjs-host.js';

export interface EndpointTestOutcome {
  endpoint: string;
  passed: boolean;
  durationMs: number;
  errors: string[];
  outputPreview?: string;
}

export interface TestCartridgeResult {
  passed: boolean;
  cartridgeKey?: string;
  testedEndpoints: EndpointTestOutcome[];
  errors: string[];
}

export interface TestCartridgeOptions {
  endpoint?: string;
  mockPath?: string;
  authPaths?: string[];
  argsJson?: string;
  live?: boolean;
  timeoutMs?: number;
  json?: boolean;
}

const DISCOVERABLE_TEST_ENDPOINTS: Record<string, string[]> = {
  metadata: [
    'search',
    'getTrack',
    'getAlbum',
    'getArtist',
    'getPlaylist',
    'getUserProfile',
    'getUserLibrary',
    'getUserHome',
    'isAuthenticated',
    'getUserPlaylists',
    'getUserAlbums',
    'getUserFollowedArtists',
    'getUserSavedTracks',
    'getSimilarTracks',
  ],
  audio: ['searchAudio', 'getStreamUrl'],
  lyrics: ['getLyrics'],
  auth: ['isAuthenticated', 'getSession', 'getTokens', 'isPremium'],
  scrobbling: ['isConfigured', 'updateNowPlaying', 'scrobble'],
  handoff: ['isConfigured'],
};

const METADATA_ENDPOINTS_REQUIRING_SOURCE_CHECK = new Set([
  'search',
  'getTrack',
  'getAlbum',
  'getArtist',
  'getPlaylist',
  'getUserProfile',
  'getUserLibrary',
  'getUserPlaylists',
  'getUserAlbums',
  'getUserFollowedArtists',
  'getUserSavedTracks',
  'getSimilarTracks',
]);

function defaultArgsForEndpoint(type: string, endpoint: string): unknown[] {
  if (type === 'metadata') {
    switch (endpoint) {
      case 'search':
        return ['daft punk', { type: 'all', limit: 10 }];
      case 'getTrack':
        return ['track_1'];
      case 'getAlbum':
        return ['album_1'];
      case 'getArtist':
        return ['artist_1'];
      case 'getPlaylist':
        return ['playlist_1', {}];
      case 'getUserProfile':
        return ['user_1'];
      case 'getSimilarTracks':
        return ['track_1'];
      default:
        return [];
    }
  }
  if (type === 'audio') {
    if (endpoint === 'searchAudio') {
      return [{ title: 'Harder Better Faster Stronger', artist: 'Daft Punk', durationSecs: 224 }];
    }
    if (endpoint === 'getStreamUrl') {
      return [{ id: 'audio_track_1', mediaId: 'audio_track_1', title: 'Harder Better Faster Stronger', artist: 'Daft Punk' }];
    }
  }
  if (type === 'lyrics' && endpoint === 'getLyrics') {
    return [{ trackId: 'track_1', title: 'Harder Better Faster Stronger', artist: 'Daft Punk', durationSecs: 224, syncMode: 'word' }];
  }
  if (type === 'scrobbling') {
    const base = {
      trackId: 'track_1',
      source: 'spotify',
      uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
      title: 'Harder Better Faster Stronger',
      artists: [{ id: 'artist_1', name: 'Daft Punk' }],
      album: { id: 'album_1', name: 'Discovery' },
      durationMs: 224000,
      startedAtMs: 1797933662889,
      shuffle: false,
    };
    if (endpoint === 'updateNowPlaying') return [base];
    if (endpoint === 'scrobble') {
      return [{ ...base, listenedMs: 200000, endedAtMs: 1797933862889, reason: 'track_done' }];
    }
  }
  return [];
}

function formatZodIssues(err: ZodError): string[] {
  return err.issues.map((issue) => {
    const loc = issue.path.length > 0 ? issue.path.join('.') : '<root>';
    return `schema(${loc}): ${issue.message}`;
  });
}

export async function runCartridgeTests(
  targetPath: string,
  options: TestCartridgeOptions = {},
): Promise<TestCartridgeResult> {
  const dir = resolve(targetPath);
  const validation = await validateCartridge(dir);
  if (!validation.valid || !validation.manifest) {
    return {
      passed: false,
      testedEndpoints: [],
      errors: validation.errors,
    };
  }

  const manifest = validation.manifest;
  const cartridgeKey = `${manifest.type}/${manifest.id}`;
  let mockFixtures: MockFixtureFile | undefined;
  const candidateMockPath = options.mockPath
    ? resolve(options.mockPath)
    : join(dir, 'fixtures.mock.json');

  if (options.mockPath) {
    if (!existsSync(candidateMockPath)) {
      return {
        passed: false,
        cartridgeKey,
        testedEndpoints: [],
        errors: [`Mock fixture file not found: ${candidateMockPath}`],
      };
    }
    mockFixtures = JSON.parse(readFileSync(candidateMockPath, 'utf8')) as MockFixtureFile;
  } else if (!options.live && existsSync(candidateMockPath)) {
    mockFixtures = JSON.parse(readFileSync(candidateMockPath, 'utf8')) as MockFixtureFile;
  }

  const entryRel = resolveEntryFile(manifest);
  const code = readFileSync(resolve(dir, entryRel), 'utf8');
  const logs: string[] = [];

  const sharedSessionStore = new Map<string, Record<string, unknown>>(
    Object.entries(mockFixtures?.sessions ?? {}).map(([k, v]) => [k.toLowerCase(), v]),
  );

  const authSandboxes = new Map<string, LoadedCartridgeSandbox>();
  try {
    for (const rawAuthPath of options.authPaths ?? []) {
      const authDir = resolve(rawAuthPath);
      const authVal = await validateCartridge(authDir);
      if (!authVal.valid || !authVal.manifest) {
        return {
          passed: false,
          cartridgeKey,
          testedEndpoints: [],
          errors: [
            `Invalid auth cartridge "${rawAuthPath}": ${authVal.errors.join('; ')}`,
          ],
        };
      }
      if (authVal.manifest.type !== 'auth') {
        return {
          passed: false,
          cartridgeKey,
          testedEndpoints: [],
          errors: [
            `Cartridge "${rawAuthPath}" has type "${authVal.manifest.type}", expected "auth".`,
          ],
        };
      }
      const authEntryRel = resolveEntryFile(authVal.manifest);
      const authCode = readFileSync(resolve(authDir, authEntryRel), 'utf8');
      const authSandbox = await loadCartridgeInQuickJS({
        manifest: authVal.manifest,
        code: authCode,
        filename: authEntryRel,
        mockFixtures,
        live: Boolean(options.live),
        timeoutMs: options.timeoutMs ?? 15000,
        strictScoping: true,
        sharedSessionStore,
        logs,
      });
      const svcKey = (authVal.manifest.service ?? authVal.manifest.id).trim().toLowerCase();
      authSandboxes.set(svcKey, authSandbox);
    }

    const authDelegate =
      authSandboxes.size > 0
        ? async (
            serviceId: string,
            forceRefresh: boolean,
          ): Promise<Record<string, unknown> | null | undefined> => {
            const authSandbox = authSandboxes.get(serviceId.toLowerCase());
            if (!authSandbox) return undefined;
            if (authSandbox.exportedKeys.includes('getTokens')) {
              return (await authSandbox.invoke('getTokens', [forceRefresh])) as
                | Record<string, unknown>
                | null;
            }
            if (authSandbox.exportedKeys.includes('getSession')) {
              return (await authSandbox.invoke('getSession', [])) as
                | Record<string, unknown>
                | null;
            }
            return undefined;
          }
        : undefined;

    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: entryRel,
      mockFixtures,
      live: Boolean(options.live),
      timeoutMs: options.timeoutMs ?? 15000,
      strictScoping: true,
      sharedSessionStore,
      authDelegate,
      logs,
    });

    try {
      let targetEndpoints: string[];
      if (options.endpoint) {
        if (!sandbox.exportedKeys.includes(options.endpoint)) {
          return {
            passed: false,
            cartridgeKey,
            testedEndpoints: [],
            errors: [
              `Endpoint "${options.endpoint}" is not exported by ${cartridgeKey}. Available: [${sandbox.exportedKeys.join(', ')}]`,
            ],
          };
        }
        targetEndpoints = [options.endpoint];
      } else {
        const discoverOrder = DISCOVERABLE_TEST_ENDPOINTS[manifest.type] ?? [];
        targetEndpoints = discoverOrder.filter((ep) => sandbox.exportedKeys.includes(ep));
        if (targetEndpoints.length === 0) {
          return {
            passed: false,
            cartridgeKey,
            testedEndpoints: [],
            errors: [`No testable endpoints exported by ${cartridgeKey}.`],
          };
        }
      }

      let parsedExplicitArgs: unknown[] | undefined;
      if (options.argsJson) {
        const raw = JSON.parse(options.argsJson);
        parsedExplicitArgs = Array.isArray(raw) ? raw : [raw];
      }

      const typeSchemas = ENDPOINT_SCHEMAS[manifest.type] ?? {};
      const outcomes: EndpointTestOutcome[] = [];

      for (const endpoint of targetEndpoints) {
        const started = Date.now();
        const errors: string[] = [];
        let outputPreview: string | undefined;

        const args =
          parsedExplicitArgs ??
          mockFixtures?.endpoints?.[endpoint] ??
          defaultArgsForEndpoint(manifest.type, endpoint);

        try {
          const result = await sandbox.invoke(endpoint, args);
          outputPreview = JSON.stringify(result)?.slice(0, 140);

          const schema = typeSchemas[endpoint];
          if (schema) {
            const parsed = schema.safeParse(result);
            if (!parsed.success) {
              errors.push(...formatZodIssues(parsed.error));
            }
          }

          if (
            manifest.type === 'metadata' &&
            METADATA_ENDPOINTS_REQUIRING_SOURCE_CHECK.has(endpoint) &&
            result !== null &&
            result !== undefined
          ) {
            errors.push(...validateEntitySources(result, manifest.id, endpoint));
          }
        } catch (err) {
          errors.push(err instanceof Error ? err.message : String(err));
        }

        outcomes.push({
          endpoint,
          passed: errors.length === 0,
          durationMs: Date.now() - started,
          errors,
          outputPreview,
        });
      }

      const allPassed = outcomes.every((o) => o.passed);
      return {
        passed: allPassed,
        cartridgeKey,
        testedEndpoints: outcomes,
        errors: [],
      };
    } finally {
      sandbox.dispose();
    }
  } finally {
    for (const authSandbox of authSandboxes.values()) {
      authSandbox.dispose();
    }
  }
}

export async function runTestCommand(
  targetPath: string,
  positionalEndpoint: string | undefined,
  options: TestCartridgeOptions = {},
): Promise<number> {
  const endpoint = positionalEndpoint ?? options.endpoint;
  const result = await runCartridgeTests(targetPath, { ...options, endpoint });

  if (options.json) {
    console.log(JSON.stringify(result, null, 2));
    return result.passed ? 0 : 1;
  }

  console.log(pc.bold(`Testing ${result.cartridgeKey ?? targetPath}${endpoint ? ` [${endpoint}]` : ' [all exported endpoints]'}`));
  for (const e of result.errors) {
    console.error(pc.red(`  fail  ${e}`));
  }
  for (const outcome of result.testedEndpoints) {
    if (outcome.passed) {
      console.log(pc.green(`  pass  ${outcome.endpoint} (${outcome.durationMs}ms)`));
    } else {
      console.error(pc.red(`  fail  ${outcome.endpoint} (${outcome.durationMs}ms)`));
      for (const err of outcome.errors) {
        console.error(pc.red(`        - ${err}`));
      }
    }
  }
  return result.passed ? 0 : 1;
}
