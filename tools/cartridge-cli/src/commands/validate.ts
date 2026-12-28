import { existsSync, readFileSync } from 'node:fs';
import { resolve, join } from 'node:path';
import pc from 'picocolors';
import {
  CartridgeManifest,
  CartridgeManifestSchema,
  resolveEntryFile,
} from '../schemas/manifest.js';
import { loadCartridgeInQuickJS } from '../runtime/quickjs-host.js';

export interface ValidateResult {
  valid: boolean;
  cartridgePath: string;
  manifest?: CartridgeManifest;
  exportedEndpoints: string[];
  errors: string[];
  warnings: string[];
}

export const REQUIRED_EXPORTS_BY_TYPE: Record<string, string[]> = {
  metadata: ['search'],
  audio: ['searchAudio', 'getStreamUrl'],
  lyrics: ['getLyrics'],
  auth: ['login', 'logout', 'getSession', 'isAuthenticated'],
  scrobbling: ['scrobble'],
  handoff: ['start', 'stop', 'transferTo', 'sendCommand'],
};

const EXPECTED_KNOWN_ENDPOINTS_BY_TYPE: Record<string, string[]> = {
  metadata: [
    'search',
    'getTrack',
    'getAlbum',
    'getArtist',
    'getPlaylist',
    'getUserProfile',
    'getUserHome',
    'getUserLibrary',
    'isAuthenticated',
    'login',
    'logout',
    'getUserPlaylists',
    'getUserAlbums',
    'getUserFollowedArtists',
    'getUserSavedTracks',
    'getSimilarTracks',
  ],
  audio: ['searchAudio', 'getStreamUrl'],
  lyrics: ['getLyrics'],
  auth: ['login', 'logout', 'getSession', 'isAuthenticated', 'getTokens', 'isPremium'],
  scrobbling: ['scrobble', 'updateNowPlaying', 'isConfigured'],
  handoff: [
    'isConfigured',
    'start',
    'stop',
    'refresh',
    'publishLocalState',
    'transferTo',
    'sendCommand',
    'setVolume',
  ],
};

export async function validateCartridge(targetPath: string): Promise<ValidateResult> {
  const dir = resolve(targetPath);
  const manifestPath = join(dir, 'manifest.json');
  const errors: string[] = [];
  const warnings: string[] = [];

  if (!existsSync(manifestPath)) {
    return {
      valid: false,
      cartridgePath: dir,
      exportedEndpoints: [],
      errors: [`Missing manifest.json in ${dir}`],
      warnings,
    };
  }

  let rawManifest: unknown;
  try {
    rawManifest = JSON.parse(readFileSync(manifestPath, 'utf8'));
  } catch (err) {
    return {
      valid: false,
      cartridgePath: dir,
      exportedEndpoints: [],
      errors: [`Failed to parse manifest.json: ${err instanceof Error ? err.message : String(err)}`],
      warnings,
    };
  }

  const parsedManifest = CartridgeManifestSchema.safeParse(rawManifest);
  if (!parsedManifest.success) {
    for (const issue of parsedManifest.error.issues) {
      errors.push(`manifest.${issue.path.join('.') || '<root>'}: ${issue.message}`);
    }
    return {
      valid: false,
      cartridgePath: dir,
      exportedEndpoints: [],
      errors,
      warnings,
    };
  }

  const manifest = parsedManifest.data;
  const entryRel = resolveEntryFile(manifest);
  const entryPath = resolve(dir, entryRel);
  if (!existsSync(entryPath)) {
    errors.push(`Entry file "${entryRel}" not found at ${entryPath}`);
    return {
      valid: false,
      cartridgePath: dir,
      manifest,
      exportedEndpoints: [],
      errors,
      warnings,
    };
  }

  const code = readFileSync(entryPath, 'utf8');
  let exportedEndpoints: string[] = [];

  let sandbox;
  try {
    sandbox = await loadCartridgeInQuickJS({
      manifest,
      code,
      filename: entryRel,
    });
    exportedEndpoints = sandbox.exportedKeys;
  } catch (err) {
    errors.push(
      `QuickJS WASM load failed for "${entryRel}": ${err instanceof Error ? err.message : String(err)}`,
    );
    return {
      valid: false,
      cartridgePath: dir,
      manifest,
      exportedEndpoints,
      errors,
      warnings,
    };
  } finally {
    sandbox?.dispose();
  }

  const required = REQUIRED_EXPORTS_BY_TYPE[manifest.type] ?? [];
  for (const reqExport of required) {
    if (!exportedEndpoints.includes(reqExport)) {
      errors.push(
        `Missing required export "${reqExport}" for cartridge type "${manifest.type}". Found: [${exportedEndpoints.join(', ')}]`,
      );
    }
  }

  const known = new Set(EXPECTED_KNOWN_ENDPOINTS_BY_TYPE[manifest.type] ?? []);
  const relevant = exportedEndpoints.filter((k) => known.has(k));
  if (relevant.length === 0 && required.length === 0) {
    warnings.push('No recognized endpoint exports found on module.exports.');
  }

  return {
    valid: errors.length === 0,
    cartridgePath: dir,
    manifest,
    exportedEndpoints,
    errors,
    warnings,
  };
}

export async function runValidateCommand(
  targetPath: string,
  options: { json?: boolean } = {},
): Promise<number> {
  const result = await validateCartridge(targetPath);
  if (options.json) {
    console.log(JSON.stringify(result, null, 2));
    return result.valid ? 0 : 1;
  }

  if (result.manifest) {
    console.log(
      pc.bold(
        `Cartridge: ${result.manifest.name} (${result.manifest.type}/${result.manifest.id} v${result.manifest.version})`,
      ),
    );
  }
  if (result.warnings.length > 0) {
    for (const w of result.warnings) {
      console.log(pc.yellow(`  warn  ${w}`));
    }
  }
  if (!result.valid) {
    for (const e of result.errors) {
      console.error(pc.red(`  fail  ${e}`));
    }
    return 1;
  }

  console.log(
    pc.green(
      `  pass  Manifest v2 & QuickJS WASM bundle valid (${result.exportedEndpoints.length} exports: ${result.exportedEndpoints.join(', ')})`,
    ),
  );
  return 0;
}
