import { mkdirSync, copyFileSync, readFileSync, writeFileSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const rootDir = resolve(__dirname, '..');
const distDir = resolve(rootDir, 'dist');

rmSync(distDir, { recursive: true, force: true });
mkdirSync(distDir, { recursive: true });

const tscBin = process.platform === 'win32'
  ? resolve(rootDir, 'node_modules/.bin/tsc.cmd')
  : resolve(rootDir, 'node_modules/.bin/tsc');

execFileSync(tscBin, ['-p', resolve(rootDir, 'tsconfig.build.json')], {
  cwd: rootDir,
  stdio: 'inherit',
  shell: process.platform === 'win32',
});

const cliPath = resolve(distDir, 'cli.js');
const rawCli = readFileSync(cliPath, 'utf8');
if (!rawCli.startsWith('#!/usr/bin/env node')) {
  writeFileSync(cliPath, `#!/usr/bin/env node\n${rawCli}`, 'utf8');
}

const distSdkDir = resolve(distDir, 'sdk');
mkdirSync(distSdkDir, { recursive: true });
copyFileSync(resolve(rootDir, 'sdk/wisp.d.ts'), resolve(distSdkDir, 'wisp.d.ts'));
copyFileSync(resolve(rootDir, 'sdk/index.d.ts'), resolve(distSdkDir, 'index.d.ts'));
