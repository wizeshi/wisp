import { existsSync, readdirSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { join, relative, resolve } from 'node:path';
import pc from 'picocolors';
import { CartridgeManifestSchema, resolveEntryFile } from '../schemas/manifest.js';

export interface CartridgeIndexEntry {
  id: string;
  name: string;
  type: string;
  version: string;
  description?: string;
  author?: string;
  service?: string;
  icon?: string;
  homepage?: string;
  minAppVersion?: string;
  priority?: number;
  capabilityTier?: number;
  capabilities?: string[];
  supportedSyncModes?: string[];
  supportedQualities?: string[];
  supportedSources?: string[];
  supportsIsrcSearch?: boolean;
  supportsEpisodes?: boolean;
  permissions?: string[];
  dependencies?: unknown[];
  entry: string;
  path: string;
  files: string[];
}

export interface CartridgeRepoIndex {
  indexVersion: number;
  name?: string;
  author?: string;
  repo?: string;
  updatedAt: string;
  cartridges: CartridgeIndexEntry[];
}

export interface IndexOptions {
  output?: string;
  name?: string;
  author?: string;
  repo?: string;
}

function walkManifestFiles(dir: string, acc: string[] = []): string[] {
  for (const entry of readdirSync(dir)) {
    if (entry === 'node_modules' || entry === '.git' || entry === 'dist') continue;
    const full = join(dir, entry);
    const st = statSync(full);
    if (st.isDirectory()) {
      walkManifestFiles(full, acc);
    } else if (entry.toLowerCase() === 'manifest.json') {
      acc.push(full);
    }
  }
  return acc;
}

function collectCartridgeFiles(cartridgeDir: string, baseDir = cartridgeDir, acc: string[] = []): string[] {
  for (const entry of readdirSync(cartridgeDir)) {
    if (entry === 'node_modules' || entry === '.git' || entry === 'src') continue;
    if (entry === 'tsconfig.json' || entry === 'fixtures.mock.json') continue;
    const full = join(cartridgeDir, entry);
    const st = statSync(full);
    if (st.isDirectory()) {
      collectCartridgeFiles(full, baseDir, acc);
    } else {
      acc.push(relative(baseDir, full).replace(/\\/g, '/'));
    }
  }
  return acc.sort();
}

export function generateCartridgeIndex(
  rootDir: string,
  options: IndexOptions = {},
): { outputPath: string; index: CartridgeRepoIndex } {
  const root = resolve(rootDir);
  if (!existsSync(root)) {
    throw new Error(`Directory does not exist: ${root}`);
  }

  const manifestPaths = walkManifestFiles(root).sort();
  const cartridges: CartridgeIndexEntry[] = [];

  for (const manifestPath of manifestPaths) {
    const cartridgeDir = resolve(manifestPath, '..');
    const relPath = relative(root, cartridgeDir).replace(/\\/g, '/');
    const raw = JSON.parse(readFileSync(manifestPath, 'utf8'));
    const parsed = CartridgeManifestSchema.parse(raw);
    const files = collectCartridgeFiles(cartridgeDir);
    const entry = resolveEntryFile(parsed);
    if (!files.includes(entry) && existsSync(join(cartridgeDir, entry))) {
      files.push(entry);
    }

    cartridges.push({
      id: parsed.id,
      name: parsed.name,
      type: parsed.type,
      version: parsed.version,
      ...(parsed.description ? { description: parsed.description } : {}),
      ...(parsed.author ? { author: parsed.author } : {}),
      ...(parsed.service ? { service: parsed.service } : {}),
      ...(parsed.icon ? { icon: parsed.icon } : {}),
      ...(parsed.homepage ? { homepage: parsed.homepage } : {}),
      ...(parsed.minAppVersion ? { minAppVersion: parsed.minAppVersion } : {}),
      ...(parsed.priority !== undefined ? { priority: parsed.priority } : {}),
      ...(parsed.capabilityTier !== undefined ? { capabilityTier: parsed.capabilityTier } : {}),
      ...(parsed.capabilities ? { capabilities: parsed.capabilities } : {}),
      ...(parsed.supportedSyncModes ? { supportedSyncModes: parsed.supportedSyncModes } : {}),
      ...(parsed.supportedQualities ? { supportedQualities: parsed.supportedQualities } : {}),
      ...(parsed.supportedSources ? { supportedSources: parsed.supportedSources } : {}),
      ...(parsed.supportsIsrcSearch !== undefined ? { supportsIsrcSearch: parsed.supportsIsrcSearch } : {}),
      ...(parsed.supportsEpisodes !== undefined ? { supportsEpisodes: parsed.supportsEpisodes } : {}),
      ...(parsed.permissions ? { permissions: parsed.permissions } : {}),
      ...(parsed.dependencies ? { dependencies: parsed.dependencies } : {}),
      entry,
      path: relPath,
      files,
    });
  }

  cartridges.sort((a, b) => `${a.type}/${a.id}`.localeCompare(`${b.type}/${b.id}`));

  const index: CartridgeRepoIndex = {
    indexVersion: 1,
    ...(options.name ? { name: options.name } : {}),
    ...(options.author ? { author: options.author } : {}),
    ...(options.repo ? { repo: options.repo } : {}),
    updatedAt: new Date().toISOString(),
    cartridges,
  };

  const outputPath = options.output ? resolve(options.output) : join(root, 'cartridges.json');
  writeFileSync(outputPath, JSON.stringify(index, null, 2) + '\n', 'utf8');
  return { outputPath, index };
}

export async function runIndexCommand(
  rootDir = 'cartridges',
  options: IndexOptions = {},
): Promise<number> {
  const { outputPath, index } = generateCartridgeIndex(rootDir, options);
  console.log(
    pc.green(`Generated index with ${index.cartridges.length} cartridges -> ${outputPath}`),
  );
  return 0;
}
