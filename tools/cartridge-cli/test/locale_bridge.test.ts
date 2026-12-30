import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { describe, expect, it } from 'vitest';
import {
  CapturedFetchCall,
  loadCartridgeInQuickJS,
} from '../src/runtime/quickjs-host.js';
import { CartridgeManifestSchema } from '../src/schemas/manifest.js';

const ROOT = resolve(process.cwd(), '../..');
const SPOTIFY_METADATA_DIR = resolve(ROOT, 'cartridges/metadata/spotify');

describe('wisp.locale sandbox bridge & Spotify localization', () => {
  it('exposes live wisp.locale properties and fires onChange listeners', async () => {
    const manifest = CartridgeManifestSchema.parse({
      id: 'locale-probe',
      name: 'Locale Probe',
      type: 'metadata',
      version: '1.0.0',
      entry: 'index.js',
    });
    const code = `
      const events = [];
      const unsubscribe = wisp.locale.onChange((next) => events.push(next.tag + ':' + next.market));
      module.exports = {
        snapshot: () => wisp.locale.get(),
        events: () => events,
        stop: () => unsubscribe()
      };
    `;
    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      mockFixtures: {
        locale: {
          tag: 'pt-PT',
          language: 'pt',
          region: 'PT',
          market: 'PT',
          timezone: 'Europe/Lisbon',
          acceptLanguage: 'pt-PT,pt;q=0.9,en;q=0.5',
          systemTag: 'pt-PT',
          isRtl: false,
        },
      },
    });
    try {
      const initial = (await sandbox.invoke('snapshot')) as Record<string, unknown>;
      expect(initial.tag).toBe('pt-PT');
      expect(initial.timezone).toBe('Europe/Lisbon');
      expect(initial.acceptLanguage).toBe('pt-PT,pt;q=0.9,en;q=0.5');

      sandbox.setLocale({
        tag: 'en-GB',
        language: 'en',
        region: 'GB',
        market: 'GB',
        timezone: 'Europe/London',
        acceptLanguage: 'en-GB,en;q=0.9',
      });
      const updated = (await sandbox.invoke('snapshot')) as Record<string, unknown>;
      expect(updated.tag).toBe('en-GB');
      expect(updated.timezone).toBe('Europe/London');

      const events = (await sandbox.invoke('events')) as string[];
      expect(events).toEqual(['en-GB:GB']);

      await sandbox.invoke('stop');
      sandbox.setLocale({ tag: 'pt-PT', market: 'PT' });
      const eventsAfterUnsub = (await sandbox.invoke('events')) as string[];
      expect(eventsAfterUnsub).toEqual(['en-GB:GB']);
    } finally {
      sandbox.dispose();
    }
  });

  it('sends Accept-Language, locale, and IANA timeZone on Spotify metadata requests', async () => {
    const manifest = CartridgeManifestSchema.parse(
      JSON.parse(readFileSync(resolve(SPOTIFY_METADATA_DIR, 'manifest.json'), 'utf8')),
    );
    const code = readFileSync(resolve(SPOTIFY_METADATA_DIR, 'index.js'), 'utf8');
    const calls: CapturedFetchCall[] = [];

    const sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: 'index.js',
      authDelegate: async () => ({
        accessToken: 'tok_test',
        clientToken: 'ctok_test',
      }),
      mockFixtures: {
        locale: {
          tag: 'pt-PT',
          language: 'pt',
          region: 'PT',
          market: 'PT',
          timezone: 'Europe/Lisbon',
          acceptLanguage: 'pt-PT,pt;q=0.9,en;q=0.5',
          systemTag: 'pt-PT',
          isRtl: false,
        },
        mockFetch: [
          {
            url: 'https://api-partner.spotify.com/pathfinder/v2/query',
            method: 'POST',
            match: 'exact',
            status: 200,
            body: {
              data: {
                home: {
                  sectionContainer: {
                    sections: { items: [] },
                  },
                },
              },
            },
          },
        ],
      },
      onFetch: (call) => calls.push(call),
    });

    try {
      await sandbox.invoke('getUserHome', [{}]);
      expect(calls.length).toBeGreaterThanOrEqual(1);
      const homeCall = calls.find((c) => (c.body ?? '').includes('"operationName":"home"'));
      expect(homeCall).toBeDefined();
      expect(homeCall!.headers['Accept-Language']).toBe('pt-PT,pt;q=0.9,en;q=0.5');
      const parsedBody = JSON.parse(homeCall!.body ?? '{}');
      expect(parsedBody.variables?.timeZone).toBe('Europe/Lisbon');

      await sandbox.invoke('getAlbum', ['1234567890123456789012', {}]);
      const albumCall = calls.find((c) => (c.body ?? '').includes('"operationName":"getAlbum"'));
      expect(albumCall).toBeDefined();
      expect(albumCall!.headers['Accept-Language']).toBe('pt-PT,pt;q=0.9,en;q=0.5');
      const albumBody = JSON.parse(albumCall!.body ?? '{}');
      expect(albumBody.variables?.locale).toBe('pt-PT');
    } finally {
      sandbox.dispose();
    }
  });
});
