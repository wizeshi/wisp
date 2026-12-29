import { existsSync, readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { gzipSync } from 'node:zlib';
import { describe, expect, it } from 'vitest';
import { loadCartridgeInQuickJS, type CapturedFetchCall, type CapturedWsSent } from '../src/runtime/quickjs-host.js';
import { CartridgeManifestSchema } from '../src/schemas/manifest.js';

function encodeVarint(val: number): number[] {
  const out: number[] = [];
  let v = Math.floor(val);
  if (v === 0) return [0];
  while (v >= 128) {
    out.push((v % 128) | 0x80);
    v = Math.floor(v / 128);
  }
  out.push(v);
  return out;
}

function tag(field: number, wire: number): number[] {
  return encodeVarint(field * 8 + wire);
}

function pbBool(field: number, val: boolean): number[] {
  return val ? [...tag(field, 0), 1] : [];
}

function pbUint(field: number, val: number): number[] {
  return val === 0 ? [] : [...tag(field, 0), ...encodeVarint(val)];
}

function pbBytes(field: number, bytes: number[] | Uint8Array): number[] {
  const arr = Array.from(bytes);
  return arr.length === 0 ? [] : [...tag(field, 2), ...encodeVarint(arr.length), ...arr];
}

function pbString(field: number, str: string): number[] {
  return pbBytes(field, Buffer.from(str, 'utf8'));
}

function buildDeviceAlias(id: number, displayName: string, isGroup = false): number[] {
  return [
    ...pbUint(1, id),
    ...pbString(2, displayName),
    ...pbBool(3, isGroup),
  ];
}

function buildMapEntry(field: number, key: string, valBytes: number[]): number[] {
  return pbBytes(field, [...pbString(1, key), ...pbBytes(2, valBytes)]);
}

function buildClusterUpdateBytes(): Buffer {
  const caps = [...pbBool(16, true)]; // is_controllable
  const aliasGroup = buildDeviceAlias(1, 'Whole Home Group', true);
  const aliasSelected = buildDeviceAlias(2, 'Living Room Speaker', false);
  const aliasOther = buildDeviceAlias(3, 'Other Alias', false);
  const devInfo = [
    ...pbBool(1, true), // can_play
    ...pbUint(2, 32768), // volume ~50%
    ...pbString(3, 'speaker-raw-id'), // fallback name (should lose to selected alias)
    ...pbBytes(4, caps),
    ...pbUint(7, 4), // SPEAKER
    ...pbString(10, 'speaker-1'),
    ...pbString(14, 'Sonos'),
    ...pbString(15, 'Era 100'),
    ...pbUint(19, 2), // selected_alias_id = 2
    ...buildMapEntry(20, '1', aliasGroup),
    ...buildMapEntry(20, '2', aliasSelected),
    ...buildMapEntry(20, '3', aliasOther),
  ];
  const track = [
    ...pbString(1, 'spotify:track:3FZoov0ORtnr8TznSNI1y2'),
    ...pbString(2, 'context:0'),
    ...pbBytes(3, [...pbString(1, 'title'), ...pbString(2, 'Test Song')]),
    ...pbBytes(3, [...pbString(1, 'artist_name'), ...pbString(2, 'Test Artist')]),
    ...pbBytes(3, [...pbString(1, 'duration'), ...pbString(2, '200000')]),
    ...pbBytes(3, [...pbString(1, 'image_url'), ...pbString(2, 'spotify:image:ab67616d0000b273test')]),
  ];
  const playerState = [
    ...pbUint(1, 1700000000000),
    ...pbString(2, 'spotify:album:abc'),
    ...pbBytes(7, track),
    ...pbUint(10, 12345),
    ...pbUint(11, 200000),
    ...pbBool(12, true),
  ];
  const cluster = [
    ...pbUint(1, 1700000001000),
    ...pbString(2, 'speaker-1'),
    ...pbBytes(3, playerState),
    ...buildMapEntry(4, 'speaker-1', devInfo),
  ];
  return Buffer.from([...pbBytes(1, cluster), ...pbUint(2, 2)]);
}

function buildTransferCommandBytes(): Buffer {
  // 16-byte big-endian GID for 1 -> spotify:track:0000000000000000000001
  const gid = new Uint8Array(16);
  gid[15] = 1;
  const ctxTrack = [...pbBytes(3, gid)];
  const playback = [
    ...pbUint(1, 1700000000000),
    ...pbUint(2, 5000),
    ...pbBool(4, false),
    ...pbBytes(5, ctxTrack),
  ];
  const tsBytes = Buffer.from(pbBytes(2, playback));
  return Buffer.from(
    JSON.stringify({
      sent_by_device_id: 'phone-1',
      message_id: 7,
      command: {
        endpoint: 'transfer',
        data: tsBytes.toString('base64'),
        options: { restore_paused: 'resume', restore_position: 'last_known' },
      },
    }),
    'utf8',
  );
}

describe('Spotify Connect handoff cartridge', () => {
  it('handles Dealer hello, registration, gzipped cluster + aliases, gzipped transfer GID, replies, and outbound commands', async () => {
    const dir = resolve(import.meta.dirname, '../../../cartridges/handoff/spotify');
    const manifest = CartridgeManifestSchema.parse(
      JSON.parse(readFileSync(resolve(dir, 'manifest.json'), 'utf8')),
    );
    const code = readFileSync(resolve(dir, 'index.js'), 'utf8');
    expect(existsSync(resolve(dir, 'icon.svg'))).toBe(true);
    // Ensure zero BigInt literals or calls for flutter_js QuickJS compatibility
    const codeWithoutComments = code.replace(/\/\/.*$/gm, '');
    expect(codeWithoutComments).not.toMatch(/\bBigInt\s*\(/);
    expect(codeWithoutComments).not.toMatch(/\b\d+n\b/);

    const fetchCalls: CapturedFetchCall[] = [];
    const wsSent: CapturedWsSent[] = [];
    const wsClosed: Array<{ wsId: number; code?: number }> = [];
    const events: Array<{ type: string; data?: any; reason?: string }> = [];
    let connectedWsId = -1;
    let connectedUrl = '';

    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      mockFixtures: {
        sessions: {
          spotify: {
            accessToken: 'tok_connect_123',
            deviceId: 'wisp-dev-1',
            deviceName: 'wisp Desktop',
          },
        },
        mockFetch: [
          {
            url: 'spclient.wg.spotify.com/connect-state/v1/devices/wisp-dev-1',
            method: 'PUT',
            status: 200,
            body: '',
          },
          {
            url: 'spclient.wg.spotify.com/connect-state/v1/connect/transfer/',
            method: 'POST',
            status: 200,
            body: '',
          },
          {
            url: 'spclient.wg.spotify.com/connect-state/v1/player/command/',
            method: 'POST',
            status: 200,
            body: '',
          },
          {
            url: 'spclient.wg.spotify.com/connect-state/v1/connect/volume/',
            method: 'PUT',
            status: 200,
            body: '',
          },
          {
            url: 'spclient.wg.spotify.com/connect-state/v1/devices/wisp-dev-1',
            method: 'DELETE',
            status: 200,
            body: '',
          },
        ],
      },
      onFetch: (call) => fetchCalls.push(call),
      onWsConnect: (url, _headers, wsId) => {
        connectedUrl = url;
        connectedWsId = wsId;
      },
      onWsSend: (sent) => wsSent.push(sent),
      onWsClose: (wsId, c) => wsClosed.push({ wsId, code: c }),
      onHandoffEvent: (evt) => events.push(evt as any),
    });

    try {
      expect(await sandbox.invoke('isConfigured')).toBe(true);
      const startRes = (await sandbox.invoke('start', [
        { deviceName: 'wisp | Pixel 8a', deviceKind: 'smartphone' },
      ])) as { ok: boolean };
      expect(startRes.ok).toBe(true);
      expect(connectedUrl).toContain('wss://dealer.g2.spotify.com:443/?access_token=tok_connect_123');
      expect(connectedWsId).toBeGreaterThan(0);

      // 1. Dealer hello -> triggers PUT registration
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          headers: { 'Spotify-Connection-Id': 'conn-abc' },
        }),
      });
      await new Promise((r) => setTimeout(r, 40));

      const regPut = fetchCalls.find((c) => c.method === 'PUT' && c.url.endsWith('/devices/wisp-dev-1'));
      expect(regPut).toBeDefined();
      expect(regPut!.headers['X-Spotify-Connection-Id']).toBe('conn-abc');
      expect(regPut!.bodyBase64).toBeTruthy();
      const regBytes = Buffer.from(regPut!.bodyBase64!, 'base64');
      const regText = regBytes.toString('utf8');
      expect(regText).toContain('wisp | Pixel 8a');
      expect(regText).not.toContain('wisp Desktop');
      expect(regText).toContain('Mobile');
      // DeviceInfo field 7 (device_type) varint tag = (7 << 3) | 0 = 0x38, value = 3 (SMARTPHONE)
      expect(regBytes.includes(Buffer.from([0x38, 0x03]))).toBe(true);

      // 2. Gzipped ClusterUpdate with DeviceAlias priority
      const gzCluster = gzipSync(buildClusterUpdateBytes()).toString('base64');
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          type: 'message',
          uri: 'hm://connect-state/v1/cluster',
          payloads: [gzCluster],
        }),
      });
      await new Promise((r) => setTimeout(r, 40));

      const clusterEvt = events.find((e) => e.type === 'cluster');
      expect(clusterEvt).toBeDefined();
      expect(clusterEvt!.data.activeDeviceId).toBe('speaker-1');
      expect(clusterEvt!.data.devices[0].name).toBe('Living Room Speaker');
      expect(clusterEvt!.data.devices[0].kind).toBe('speaker');
      expect(clusterEvt!.data.remotePlayer.track.thumbnailUrl).toBe(
        'https://i.scdn.co/image/ab67616d0000b273test',
      );

      // 3. Gzipped incoming transfer command with 16-byte GID -> base62 decode + Dealer reply
      const gzTransfer = gzipSync(buildTransferCommandBytes()).toString('base64');
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          type: 'request',
          key: 'req-key-1',
          message_ident: 'hm://connect-state/v1/player/command',
          payload: { compressed: gzTransfer },
        }),
      });
      await new Promise((r) => setTimeout(r, 40));

      const cmdEvt = events.find((e) => e.type === 'command');
      expect(cmdEvt).toBeDefined();
      expect(cmdEvt!.data.action).toBe('transfer');
      expect(cmdEvt!.data.payload.tracks).toEqual(['spotify:track:0000000000000000000001']);
      expect(cmdEvt!.data.payload.positionMs).toBe(5000);
      expect(cmdEvt!.data.payload.play).toBe(true);

      const replyFrame = wsSent
        .map((s) => (s.data ? JSON.parse(s.data) : null))
        .find((m) => m && m.type === 'reply' && m.key === 'req-key-1');
      expect(replyFrame).toEqual({
        type: 'reply',
        key: 'req-key-1',
        payload: { success: true },
      });

      // 3b. Incoming play command with only context.uri + skip_to.track_uri + player_options_override
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          type: 'request',
          key: 'req-key-play',
          message_ident: 'hm://connect-state/v1/player/command',
          payload: {
            sent_by_device_id: 'phone-1',
            message_id: 8,
            command: {
              endpoint: 'play',
              context: { uri: 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M' },
              options: {
                skip_to: { track_uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2', track_index: 2 },
                player_options_override: { shuffling_context: true, repeating_context: true },
              },
            },
          },
        }),
      });
      await new Promise((r) => setTimeout(r, 40));
      const playEvt = events.find((e) => e.type === 'command' && e.data.action === 'play');
      expect(playEvt).toBeDefined();
      expect(playEvt!.data.payload.contextUri).toBe('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
      expect(playEvt!.data.payload.trackUri).toBe('spotify:track:3FZoov0ORtnr8TznSNI1y2');
      expect(playEvt!.data.payload.options).toEqual({ shuffle: true, repeatMode: 'context' });

      // 3c. Incoming set_queue & skip_next with track.uri
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          type: 'request',
          key: 'req-key-queue',
          message_ident: 'hm://connect-state/v1/player/command',
          payload: {
            sent_by_device_id: 'phone-1',
            message_id: 9,
            command: {
              endpoint: 'set_queue',
              next_tracks: [{ uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2' }],
            },
          },
        }),
      });
      sandbox.emitWsEvent(connectedWsId, {
        type: 'message',
        isBinary: false,
        data: JSON.stringify({
          type: 'request',
          key: 'req-key-skip',
          message_ident: 'hm://connect-state/v1/player/command',
          payload: {
            sent_by_device_id: 'phone-1',
            message_id: 10,
            command: {
              endpoint: 'skip_next',
              track: { uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2' },
            },
          },
        }),
      });
      await new Promise((r) => setTimeout(r, 40));
      const setQueueEvt = events.find((e) => e.type === 'command' && e.data.action === 'set_queue');
      expect(setQueueEvt).toBeDefined();
      expect(setQueueEvt!.data.payload.nextTracks).toEqual(['spotify:track:3FZoov0ORtnr8TznSNI1y2']);
      const skipEvt = events.find((e) => e.type === 'command' && e.data.action === 'skip_next');
      expect(skipEvt).toBeDefined();
      expect(skipEvt!.data.payload.trackUri).toBe('spotify:track:3FZoov0ORtnr8TznSNI1y2');

      // 4. Outbound transferTo, sendCommand, setVolume, publishLocalState (with context metadata)
      expect(((await sandbox.invoke('transferTo', ['speaker-1', { play: true }])) as any).ok).toBe(true);
      expect(
        ((await sandbox.invoke('sendCommand', [{ action: 'seek', payload: { positionMs: 42000 }, targetDeviceId: 'speaker-1' }])) as any).ok,
      ).toBe(true);
      expect(((await sandbox.invoke('setVolume', ['speaker-1', 0.5])) as any).ok).toBe(true);
      const putsBefore = fetchCalls.filter((c) => c.method === 'PUT' && c.url.endsWith('/devices/wisp-dev-1')).length;
      expect(
        ((await sandbox.invoke('publishLocalState', [
          {
            isPlaying: true,
            isPaused: false,
            positionMs: 1000,
            durationMs: 200000,
            shuffle: false,
            repeatMode: 'off',
            volume: 0.75,
            contextUri: 'spotify:playlist:37i9dQZF1DXcBWIGoYBM5M',
            contextName: 'Today Top Hits',
            contextIndex: 3,
            track: {
              id: '3FZoov0ORtnr8TznSNI1y2',
              source: 'spotify',
              uri: 'spotify:track:3FZoov0ORtnr8TznSNI1y2',
              title: 'Test Song',
              artists: [{ id: 'a1', name: 'Test Artist' }],
              durationMs: 200000,
            },
            prevTracks: [],
            nextTracks: [],
          },
        ])) as any).ok,
      ).toBe(true);
      const statePuts = fetchCalls.filter((c) => c.method === 'PUT' && c.url.endsWith('/devices/wisp-dev-1'));
      expect(statePuts.length).toBe(putsBefore + 1);
      const statePutBytes = Buffer.from(statePuts[statePuts.length - 1].bodyBase64!, 'base64');
      const wireText = statePutBytes.toString('latin1');
      expect(wireText).toContain('spotify:playlist:37i9dQZF1DXcBWIGoYBM5M');
      expect(wireText).toContain('Today Top Hits');
      expect(wireText).toContain('context_description');
      expect(wireText).toContain('play_source');
      expect(wireText).toContain('partner_api_client');
      expect(wireText).toContain('app_integration');

      const volCall = fetchCalls.find((c) => c.url.includes('/connect/volume/from/wisp-dev-1/to/speaker-1'));
      expect(volCall).toBeDefined();
      expect(JSON.parse(volCall!.body!).volume).toBe(32768);

      // 5. Stop -> DELETE device + close WS
      expect(((await sandbox.invoke('stop')) as any).ok).toBe(true);
      expect(fetchCalls.some((c) => c.method === 'DELETE' && c.url.endsWith('/devices/wisp-dev-1'))).toBe(true);
      expect(wsClosed.some((c) => c.wsId === connectedWsId)).toBe(true);
    } finally {
      sandbox.dispose();
    }
  });
});
