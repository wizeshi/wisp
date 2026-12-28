import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import { validateCartridge } from '../src/commands/validate.js';
import {
  CapturedFetchCall,
  loadCartridgeInQuickJS,
} from '../src/runtime/quickjs-host.js';
import { CartridgeManifestSchema } from '../src/schemas/manifest.js';

const ROOT = resolve(process.cwd(), '../..');
const SPOTIFY_SCROBBLE_DIR = resolve(ROOT, 'cartridges/scrobbling/spotify');
const LB_AUTH_DIR = resolve(ROOT, 'cartridges/auth/listenbrainz');
const LB_SCROBBLE_DIR = resolve(ROOT, 'cartridges/scrobbling/listenbrainz');

const RUSTIFY_RESUME_VECTOR =
  '121c73706f746966793a6c6973743a706c61792d686973746f72793a763122361226322473706f746966793a747261636b3a33465a6f6f76304f52746e7238547a6e534e493179321a0c08a696a9d90610c0a0f4a703';

describe('Scrobbling cartridges', () => {
  it('validates spotify scrobbling, listenbrainz auth, and listenbrainz scrobbling manifests', async () => {
    for (const dir of [SPOTIFY_SCROBBLE_DIR, LB_AUTH_DIR, LB_SCROBBLE_DIR]) {
      const res = await validateCartridge(dir);
      expect(res.valid, `Expected ${dir} valid, got: ${res.errors.join('; ')}`).toBe(true);
    }
  });

  it('matches Rustify resume_body protobuf vector, sends gabo + presence2, and advances sequence', async () => {
    const manifest = CartridgeManifestSchema.parse(
      JSON.parse(readFileSync(resolve(SPOTIFY_SCROBBLE_DIR, 'manifest.json'), 'utf8')),
    );
    const code = readFileSync(resolve(SPOTIFY_SCROBBLE_DIR, 'index.js'), 'utf8');
    const calls: CapturedFetchCall[] = [];
    let refreshCount = 0;

    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      authDelegate: async (_serviceId, forceRefresh) => {
        if (forceRefresh) {
          refreshCount += 1;
          return { accessToken: 'fresh_token', username: 'alice', deviceId: 'dev-1' };
        }
        return { accessToken: 'stale_token', username: 'alice', deviceId: 'dev-1' };
      },
      onFetch: (call) => calls.push(call),
      mockFixtures: {
        mockFetch: [
          { url: 'gabo-receiver-service/v3/events/', method: 'POST', status: 200, body: '' },
          { url: 'presence2/publish/user/', method: 'PUT', status: 200, body: '' },
          { url: 'ResumePointRevisionService/CreateResumePointRevision', method: 'POST', status: 200, body: '' },
        ],
      },
    });

    try {
      const configured = await sandbox.invoke('isConfigured', []);
      expect(configured).toBe(true);

      const res = await sandbox.invoke('scrobble', [
        {
          trackId: '3FZoov0ORtnr8TznSNI1y2',
          source: 'spotify',
          uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
          title: 'Test Track',
          artists: [{ id: 'a1', name: 'Test Artist' }],
          durationMs: 198840,
          listenedMs: 198840,
          startedAtMs: 1797933862889 - 198840,
          endedAtMs: 1797933862889,
          contextUri: 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M',
          contextIndex: 4,
          shuffle: false,
          reason: 'track_done',
        },
      ]);
      expect(res).toEqual({ ok: true, status: 200 });

      const resumeCall = calls.find((c) => c.url.includes('CreateResumePointRevision'));
      expect(resumeCall?.bodyBase64).toBeTruthy();
      const resumeHex = Buffer.from(resumeCall!.bodyBase64!, 'base64').toString('hex');
      expect(resumeHex).toBe(RUSTIFY_RESUME_VECTOR);

      const presenceCall = calls.find((c) => c.url.includes('presence2/publish/user/alice'));
      expect(presenceCall?.bodyBase64).toBeTruthy();
      const presenceBuf = Buffer.from(presenceCall!.bodyBase64!, 'base64');
      expect(presenceBuf.includes(Buffer.from('spotify:track:3FZoov0ORtnr8TznSNI1y2'))).toBe(true);
      expect(presenceBuf.includes(Buffer.from('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M'))).toBe(true);

      const gaboCall = calls.find((c) => c.url.includes('gabo-receiver-service/v3/events/'));
      expect(gaboCall?.bodyBase64).toBeTruthy();
      const gaboBuf = Buffer.from(gaboCall!.bodyBase64!, 'base64');
      expect(gaboBuf.includes(Buffer.from('RawCoreStreamSegment'))).toBe(true);
      expect(gaboBuf.includes(Buffer.from('RawCoreStream'))).toBe(true);
      expect(gaboBuf.includes(Buffer.from('dev-1'))).toBe(true);

      // Second scrobble advances sequence monotonically (seq1=1 -> seq1=3)
      calls.length = 0;
      const res2 = await sandbox.invoke('scrobble', [
        {
          trackId: '3FZoov0ORtnr8TznSNI1y2',
          source: 'spotify',
          uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
          title: 'Test Track',
          artists: [{ id: 'a1', name: 'Test Artist' }],
          durationMs: 198840,
          listenedMs: 50000,
          startedAtMs: 1797933962889 - 50000,
          endedAtMs: 1797933962889,
          shuffle: true,
          reason: 'skipped',
        },
      ]);
      expect(res2).toEqual({ ok: true, status: 200 });
      const gabo2 = calls.find((c) => c.url.includes('gabo-receiver-service/v3/events/'));
      expect(gabo2?.bodyBase64).toBeTruthy();
      expect(gabo2!.bodyBase64).not.toBe(gaboCall!.bodyBase64);
      expect(refreshCount).toBe(0);
    } finally {
      sandbox.dispose();
    }
  });

  it('retries Spotify updateNowPlaying once with forceRefresh on HTTP 401', async () => {
    const manifest = CartridgeManifestSchema.parse(
      JSON.parse(readFileSync(resolve(SPOTIFY_SCROBBLE_DIR, 'manifest.json'), 'utf8')),
    );
    const code = readFileSync(resolve(SPOTIFY_SCROBBLE_DIR, 'index.js'), 'utf8');
    let forceRefreshes = 0;
    const calls: CapturedFetchCall[] = [];

    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      authDelegate: async (_serviceId, forceRefresh) => {
        if (forceRefresh) {
          forceRefreshes += 1;
          return { accessToken: 'new_token', username: 'alice', deviceId: 'dev-1' };
        }
        return { accessToken: 'old_token', username: 'alice', deviceId: 'dev-1' };
      },
      onFetch: (call) => calls.push(call),
      mockFixtures: {
        mockFetch: [
          { url: 'presence2/publish/user/', method: 'PUT', status: 401, body: '' },
        ],
      },
    });

    try {
      const res = (await sandbox.invoke('updateNowPlaying', [
        {
          trackId: '3FZoov0ORtnr8TznSNI1y2',
          source: 'spotify',
          uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
          title: 'Test Track',
          artists: [{ id: 'a1', name: 'Test Artist' }],
          durationMs: 198840,
          startedAtMs: 1797933664049,
          shuffle: false,
        },
      ])) as { ok: boolean; status?: number; retryable?: boolean };
      expect(res.ok).toBe(false);
      expect(res.status).toBe(401);
      expect(res.retryable).toBe(false);
      expect(forceRefreshes).toBe(1);
      expect(calls).toHaveLength(2);
      expect(calls[0].headers.Authorization).toBe('Bearer old_token');
      expect(calls[1].headers.Authorization).toBe('Bearer new_token');
    } finally {
      sandbox.dispose();
    }
  });

  it('submits ListenBrainz playing_now and single listens and flags 5xx as retryable', async () => {
    const manifest = CartridgeManifestSchema.parse(
      JSON.parse(readFileSync(resolve(LB_SCROBBLE_DIR, 'manifest.json'), 'utf8')),
    );
    const code = readFileSync(resolve(LB_SCROBBLE_DIR, 'index.js'), 'utf8');
    const calls: CapturedFetchCall[] = [];

    const sandboxOk = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      mockFixtures: {
        sessions: { listenbrainz: { userToken: 'lb-tok-1' } },
        mockFetch: [
          { url: 'api.listenbrainz.org/1/submit-listens', method: 'POST', status: 200, body: { status: 'ok' } },
        ],
      },
      onFetch: (call) => calls.push(call),
    });

    try {
      const npRes = await sandboxOk.invoke('updateNowPlaying', [
        {
          trackId: 'yt_123',
          source: 'youtube',
          title: 'Digital Love',
          artists: [{ id: 'a1', name: 'Daft Punk' }],
          album: { id: 'alb1', name: 'Discovery' },
          durationMs: 301000,
          startedAtMs: 1700000000000,
          shuffle: false,
        },
      ]);
      expect(npRes).toEqual({ ok: true, status: 200 });
      const npBody = JSON.parse(calls[0].body ?? '{}');
      expect(npBody.listen_type).toBe('playing_now');
      expect(calls[0].headers.Authorization).toBe('Token lb-tok-1');
      expect(npBody.payload[0].track_metadata.artist_name).toBe('Daft Punk');
      expect(npBody.payload[0].track_metadata.track_name).toBe('Digital Love');

      const scRes = await sandboxOk.invoke('scrobble', [
        {
          trackId: 'yt_123',
          source: 'youtube',
          title: 'Digital Love',
          artists: [{ id: 'a1', name: 'Daft Punk' }],
          album: { id: 'alb1', name: 'Discovery' },
          durationMs: 301000,
          listenedMs: 200000,
          startedAtMs: 1700000000000,
          endedAtMs: 1700000200000,
          reason: 'track_done',
          shuffle: false,
        },
      ]);
      expect(scRes).toEqual({ ok: true, status: 200 });
      const scBody = JSON.parse(calls[1].body ?? '{}');
      expect(scBody.listen_type).toBe('single');
      expect(scBody.payload[0].listened_at).toBe(1700000000);
    } finally {
      sandboxOk.dispose();
    }

    const sandbox503 = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      mockFixtures: {
        sessions: { listenbrainz: { userToken: 'lb-tok-1' } },
        mockFetch: [
          { url: 'api.listenbrainz.org/1/submit-listens', method: 'POST', status: 503, body: { error: 'unavailable' } },
        ],
      },
    });
    try {
      const failRes = (await sandbox503.invoke('scrobble', [
        {
          trackId: 'yt_123',
          source: 'youtube',
          title: 'Digital Love',
          artists: [{ id: 'a1', name: 'Daft Punk' }],
          durationMs: 301000,
          listenedMs: 200000,
          startedAtMs: 1700000000000,
          endedAtMs: 1700000200000,
          reason: 'track_done',
          shuffle: false,
        },
      ])) as { ok: boolean; retryable?: boolean; status?: number };
      expect(failRes.ok).toBe(false);
      expect(failRes.retryable).toBe(true);
      expect(failRes.status).toBe(503);
    } finally {
      sandbox503.dispose();
    }
  });
});
