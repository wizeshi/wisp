import { existsSync, mkdirSync, writeFileSync } from 'node:fs';
import { basename, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import pc from 'picocolors';
import { CartridgeTypeSchema } from '../schemas/manifest.js';

export interface InitCartridgeOptions {
  type?: string;
  ts?: boolean;
  js?: boolean;
  id?: string;
  name?: string;
  author?: string;
  sdkPath?: string;
}

function toTitleCase(slug: string): string {
  return slug
    .split(/[-_\s]+/)
    .filter(Boolean)
    .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
    .join(' ');
}

function buildMetadataSource(id: string, isTs: boolean): string {
  const typesImport = isTs
    ? `import type { MetadataCartridgeModule, SearchResults, GenericSong } from '@wisp/cartridge-sdk';\n\n`
    : '';
  const typeAnnotSearch = isTs ? `(query: string): Promise<SearchResults>` : `(query)`;
  const typeAnnotTrack = isTs ? `(trackId: string): Promise<GenericSong>` : `(trackId)`;
  const exportDecl = isTs
    ? `const cartridge: MetadataCartridgeModule = { search, getTrack };\nexport = cartridge;\n`
    : `module.exports = { search, getTrack };\n`;

  return `${typesImport}const SOURCE_ID = ${JSON.stringify(id)};

async function search${typeAnnotSearch} {
  const res = await wisp.fetch('https://api.example.com/search?q=' + encodeURIComponent(query));
  if (!res.ok) throw new Error('Search request failed: ' + res.status);
  const data = res.json${isTs ? '<any>' : ''}();
  return {
    tracks: (data.tracks || []).map((t${isTs ? ': any' : ''}) => ({
      id: String(t.id),
      source: SOURCE_ID,
      title: String(t.title),
      artists: [{ id: String(t.artistId || 'art_1'), source: SOURCE_ID, name: String(t.artist || 'Unknown'), thumbnail_url: '' }],
      thumbnail_url: String(t.thumbnail_url || ''),
      explicit: Boolean(t.explicit),
      duration_secs: Number(t.duration_secs || 180),
    })),
    artists: [],
    albums: [],
    playlists: [],
    best_match: null,
  };
}

async function getTrack${typeAnnotTrack} {
  const res = await wisp.fetch('https://api.example.com/tracks/' + encodeURIComponent(trackId));
  if (!res.ok) throw new Error('Track request failed: ' + res.status);
  const t = res.json${isTs ? '<any>' : ''}();
  return {
    id: String(t.id || trackId),
    source: SOURCE_ID,
    title: String(t.title || 'Sample Track'),
    artists: [{ id: String(t.artistId || 'art_1'), source: SOURCE_ID, name: String(t.artist || 'Unknown'), thumbnail_url: '' }],
    thumbnail_url: String(t.thumbnail_url || ''),
    explicit: Boolean(t.explicit),
    duration_secs: Number(t.duration_secs || 180),
  };
}

${exportDecl}`;
}

function buildAudioSource(isTs: boolean): string {
  const typesImport = isTs
    ? `import type { AudioCartridge, AudioSearchQuery, AudioTrackCandidate, AudioStreamResult } from '@wisp/cartridge-sdk';\n\n`
    : '';
  const searchSig = isTs
    ? `(query: AudioSearchQuery | string): Promise<AudioTrackCandidate[]>`
    : `(query)`;
  const streamSig = isTs
    ? `(candidate: AudioTrackCandidate | string): Promise<AudioStreamResult>`
    : `(candidate)`;
  const exportDecl = isTs
    ? `const cartridge: AudioCartridge = { searchAudio, getStreamUrl };\nexport = cartridge;\n`
    : `module.exports = { searchAudio, getStreamUrl };\n`;

  return `${typesImport}async function searchAudio${searchSig} {
  const title = typeof query === 'string' ? query : query.title;
  const res = await wisp.fetch('https://api.example.com/audio/search?q=' + encodeURIComponent(title));
  if (!res.ok) throw new Error('Audio search failed: ' + res.status);
  const data = res.json${isTs ? '<any>' : ''}();
  return (data.items || []).map((item${isTs ? ': any' : ''}) => ({
    id: String(item.id),
    mediaId: String(item.id),
    title: String(item.title),
    artist: String(item.artist || 'Unknown'),
    durationSecs: Number(item.durationSecs || 180),
    qualityLabel: String(item.qualityLabel || '320kbps AAC'),
  }));
}

async function getStreamUrl${streamSig} {
  const id = typeof candidate === 'string' ? candidate : (candidate.mediaId || candidate.id || '');
  const res = await wisp.fetch('https://api.example.com/audio/stream/' + encodeURIComponent(id));
  if (!res.ok) throw new Error('Stream resolve failed: ' + res.status);
  const data = res.json${isTs ? '<any>' : ''}();
  return {
    url: String(data.url),
    format: String(data.format || 'flac'),
    bitrate: Number(data.bitrate || 960),
    headers: {},
  };
}

${exportDecl}`;
}

function buildLyricsSource(id: string, isTs: boolean): string {
  const typesImport = isTs
    ? `import type { LyricsCartridgeModule, WlfLyricsPayload } from '@wisp/cartridge-sdk';\n\n`
    : '';
  const sig = isTs
    ? `(query: { title: string; artist: string; durationSecs?: number }): Promise<WlfLyricsPayload>`
    : `(query)`;
  const exportDecl = isTs
    ? `const cartridge: LyricsCartridgeModule = { getLyrics };\nexport = cartridge;\n`
    : `module.exports = { getLyrics };\n`;

  return `${typesImport}async function getLyrics${sig} {
  const res = await wisp.fetch(
    'https://api.example.com/lyrics?title=' + encodeURIComponent(query.title) + '&artist=' + encodeURIComponent(query.artist),
  );
  if (!res.ok) throw new Error('Lyrics request failed: ' + res.status);
  const data = res.json${isTs ? '<any>' : ''}();
  return {
    format: 'wlf',
    version: '1.0',
    syncType: 'word',
    metadata: { cartridge: ${JSON.stringify(id)} },
    lines: data.lines || [
      {
        startTimeMs: 0,
        endTimeMs: 2500,
        content: 'Sample lyric line',
        words: [{ startTimeMs: 0, endTimeMs: 2500, text: 'Sample lyric line' }],
      },
    ],
  };
}

${exportDecl}`;
}

function buildAuthSource(id: string, isTs: boolean): string {
  const typesImport = isTs
    ? `import type { AuthCartridge, AuthSession } from '@wisp/cartridge-sdk';\n\n`
    : '';
  const exportDecl = isTs
    ? `const cartridge: AuthCartridge = { login, logout, getSession, isAuthenticated, getTokens };\nexport = cartridge;\n`
    : `module.exports = { login, logout, getSession, isAuthenticated, getTokens };\n`;

  return `${typesImport}const SERVICE_ID = ${JSON.stringify(id)};

async function getSession()${isTs ? ': Promise<AuthSession | null>' : ''} {
  return await wisp.service.getSession(SERVICE_ID);
}

async function isAuthenticated()${isTs ? ': Promise<boolean>' : ''} {
  const s = await getSession();
  return Boolean(s && s.accessToken);
}

async function getTokens()${isTs ? ': Promise<AuthSession | null>' : ''} {
  return await getSession();
}

async function login()${isTs ? ': Promise<boolean>' : ''} {
  const input = await wisp.auth.promptInput({
    title: 'Connect account',
    fields: [{ key: 'token', label: 'API Token', obscure: true, required: true }],
  });
  if (!input || !input.token) return false;
  await wisp.service.setSession(SERVICE_ID, { accessToken: input.token });
  return true;
}

async function logout()${isTs ? ': Promise<boolean>' : ''} {
  await wisp.service.clearSession(SERVICE_ID);
  return true;
}

${exportDecl}`;
}

function buildScrobblingSource(id: string, isTs: boolean): string {
  const exportDecl = isTs
    ? `export = { isConfigured, updateNowPlaying, scrobble };\n`
    : `module.exports = { isConfigured, updateNowPlaying, scrobble };\n`;

  return `async function isConfigured()${isTs ? ': Promise<boolean>' : ''} {
  const session = await wisp.auth.getTokens({ serviceId: ${JSON.stringify(id)} });
  return Boolean(session && session.accessToken);
}

async function updateNowPlaying(_payload${isTs ? ': Record<string, unknown>' : ''}) {
  return { ok: true };
}

async function scrobble(_payload${isTs ? ': Record<string, unknown>' : ''}) {
  return { ok: true };
}

${exportDecl}`;
}

function buildHandoffSource(id: string, isTs: boolean): string {
  const exportDecl = isTs
    ? `export = { isConfigured, start, stop, refresh, publishLocalState, transferTo, sendCommand, setVolume };\n`
    : `module.exports = { isConfigured, start, stop, refresh, publishLocalState, transferTo, sendCommand, setVolume };\n`;

  return `async function isConfigured()${isTs ? ': Promise<boolean>' : ''} {
  const session = await wisp.auth.getTokens({ serviceId: ${JSON.stringify(id)} });
  return Boolean(session && session.accessToken);
}

async function start() {
  wisp.handoff.emit({ type: 'status', data: { state: 'connected' } });
  return { ok: true };
}

async function stop() {
  wisp.handoff.emit({ type: 'status', data: { state: 'disconnected' } });
  return { ok: true };
}

async function refresh() {
  return { ok: true };
}

async function publishLocalState(_state${isTs ? ': Record<string, unknown>' : ''}) {
  return { ok: true };
}

async function transferTo(_deviceId${isTs ? ': string' : ''}, _opts${isTs ? '?: Record<string, unknown>' : ''}) {
  return { ok: true };
}

async function sendCommand(_cmd${isTs ? ': Record<string, unknown>' : ''}) {
  return { ok: true };
}

async function setVolume(_deviceId${isTs ? ': string' : ''}, _volume01${isTs ? ': number' : ''}) {
  return { ok: true };
}

${exportDecl}`;
}

function buildMockFixture(type: string, id: string): Record<string, unknown> {
  if (type === 'metadata') {
    return {
      mockFetch: [
        {
          url: 'https://api.example.com/search',
          body: {
            tracks: [
              {
                id: 'track_1',
                title: 'Harder Better Faster Stronger',
                artistId: 'artist_1',
                artist: 'Daft Punk',
                thumbnail_url: 'https://example.com/cover.jpg',
                explicit: false,
                duration_secs: 224,
              },
            ],
          },
        },
        {
          url: 'https://api.example.com/tracks/track_1',
          body: {
            id: 'track_1',
            title: 'Harder Better Faster Stronger',
            artistId: 'artist_1',
            artist: 'Daft Punk',
            thumbnail_url: 'https://example.com/cover.jpg',
            explicit: false,
            duration_secs: 224,
          },
        },
      ],
      endpoints: {
        search: ['daft punk'],
        getTrack: ['track_1'],
      },
    };
  }
  if (type === 'audio') {
    return {
      mockFetch: [
        {
          url: 'https://api.example.com/audio/search',
          body: {
            items: [
              {
                id: 'stream_1',
                title: 'Harder Better Faster Stronger',
                artist: 'Daft Punk',
                durationSecs: 224,
                qualityLabel: '24-bit / 96kHz FLAC',
              },
            ],
          },
        },
        {
          url: 'https://api.example.com/audio/stream/stream_1',
          body: {
            url: 'https://cdn.example.com/audio/stream_1.flac',
            format: 'flac',
            bitrate: 1411,
          },
        },
      ],
      endpoints: {
        searchAudio: [{ title: 'Harder Better Faster Stronger', artist: 'Daft Punk' }],
        getStreamUrl: [{ id: 'stream_1', mediaId: 'stream_1', title: 'Harder Better Faster Stronger', artist: 'Daft Punk' }],
      },
    };
  }
  if (type === 'lyrics') {
    return {
      mockFetch: [
        {
          url: 'https://api.example.com/lyrics',
          body: {
            lines: [
              {
                startTimeMs: 0,
                endTimeMs: 3000,
                content: 'Work it harder make it better',
                words: [
                  { startTimeMs: 0, endTimeMs: 1200, text: 'Work it harder ' },
                  { startTimeMs: 1200, endTimeMs: 3000, text: 'make it better' },
                ],
              },
            ],
          },
        },
      ],
      endpoints: {
        getLyrics: [{ trackId: 'track_1', title: 'Harder Better Faster Stronger', artist: 'Daft Punk' }],
      },
    };
  }
  if (type === 'scrobbling') {
    return {
      sessions: {
        [id]: { accessToken: 'mock_token_123' },
      },
      endpoints: {
        isConfigured: [],
        updateNowPlaying: [
          {
            trackId: 'track_1',
            source: 'spotify',
            uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
            title: 'Harder Better Faster Stronger',
            artists: [{ id: 'artist_1', name: 'Daft Punk' }],
            durationMs: 224000,
            startedAtMs: 1797933662889,
            shuffle: false,
          },
        ],
        scrobble: [
          {
            trackId: 'track_1',
            source: 'spotify',
            uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
            title: 'Harder Better Faster Stronger',
            artists: [{ id: 'artist_1', name: 'Daft Punk' }],
            durationMs: 224000,
            startedAtMs: 1797933662889,
            listenedMs: 200000,
            endedAtMs: 1797933862889,
            reason: 'track_done',
            shuffle: false,
          },
        ],
      },
    };
  }
  return {
    sessions: {
      [id]: { accessToken: 'mock_token_123' },
    },
    endpoints: {
      isAuthenticated: [],
      getSession: [],
      getTokens: [],
    },
  };
}

export async function initCartridge(
  targetDir: string,
  options: InitCartridgeOptions = {},
): Promise<{ path: string; type: string; id: string; isTs: boolean }> {
  const dir = resolve(targetDir);
  const typeResult = CartridgeTypeSchema.safeParse(options.type ?? 'metadata');
  if (!typeResult.success) {
    throw new Error(`Invalid --type "${options.type}". Must be one of: metadata, audio, lyrics, auth, scrobbling, handoff`);
  }
  const type = typeResult.data;
  const id = (options.id ?? basename(dir)).toLowerCase().replace(/[^a-z0-9-_]/g, '-');
  const name = options.name ?? toTitleCase(id);
  const author = options.author ?? 'community';
  const isTs = options.js ? false : options.ts ?? true;

  if (!existsSync(dir)) {
    mkdirSync(dir, { recursive: true });
  }

  const capabilitiesByType: Record<string, string[]> = {
    metadata: ['search'],
    audio: ['searchAudio', 'getStreamUrl'],
    lyrics: ['word'],
    auth: [],
    scrobbling: ['scrobble', 'now_playing'],
    handoff: ['two_way_control', 'transfer', 'remote_volume', 'device_discovery'],
  };

  const manifest: Record<string, unknown> = {
    id,
    name,
    type,
    version: '1.0.0',
    description: `${name} ${type} cartridge for wisp.`,
    author,
    entry: 'index.js',
    service: id,
    capabilities: capabilitiesByType[type],
    minAppVersion: 'pre-26.12.1',
  };
  writeFileSync(join(dir, 'manifest.json'), JSON.stringify(manifest, null, 2) + '\n', 'utf8');

  let sourceCode: string;
  if (type === 'metadata') sourceCode = buildMetadataSource(id, isTs);
  else if (type === 'audio') sourceCode = buildAudioSource(isTs);
  else if (type === 'lyrics') sourceCode = buildLyricsSource(id, isTs);
  else if (type === 'scrobbling') sourceCode = buildScrobblingSource(id, isTs);
  else if (type === 'handoff') sourceCode = buildHandoffSource(id, isTs);
  else sourceCode = buildAuthSource(id, isTs);

  if (isTs) {
    const srcDir = join(dir, 'src');
    mkdirSync(srcDir, { recursive: true });
    writeFileSync(join(srcDir, 'index.ts'), sourceCode, 'utf8');

    const sdkTypesTarget =
      options.sdkPath ??
      fileURLToPath(new URL('../../sdk/wisp.d.ts', import.meta.url));

    const tsconfig = {
      compilerOptions: {
        target: 'ES2020',
        module: 'CommonJS',
        moduleResolution: 'Node',
        strict: true,
        esModuleInterop: true,
        skipLibCheck: true,
        noEmit: true,
        baseUrl: '.',
        paths: {
          '@wisp/cartridge-sdk': [sdkTypesTarget],
        },
      },
      include: ['src/**/*.ts'],
    };
    writeFileSync(join(dir, 'tsconfig.json'), JSON.stringify(tsconfig, null, 2) + '\n', 'utf8');
  } else {
    writeFileSync(join(dir, 'index.js'), sourceCode, 'utf8');
  }

  writeFileSync(
    join(dir, 'fixtures.mock.json'),
    JSON.stringify(buildMockFixture(type, id), null, 2) + '\n',
    'utf8',
  );

  writeFileSync(
    join(dir, 'README.md'),
    `# ${name}\n\nWisp \`${type}\` cartridge (\`${type}/${id}\`).\n\n## Development\n\n\`\`\`bash\n${isTs ? 'cartridge build .\n' : ''}cartridge validate .\ncartridge test . --mock fixtures.mock.json\n\`\`\`\n`,
    'utf8',
  );

  return { path: dir, type, id, isTs };
}

export async function runInitCommand(
  targetDir: string,
  options: InitCartridgeOptions = {},
): Promise<number> {
  const res = await initCartridge(targetDir, options);
  console.log(
    pc.green(
      `Scaffolded ${res.isTs ? 'TypeScript' : 'JavaScript'} ${res.type} cartridge "${res.type}/${res.id}" in ${res.path}`,
    ),
  );
  return 0;
}
