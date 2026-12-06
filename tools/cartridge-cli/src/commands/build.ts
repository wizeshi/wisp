import { existsSync, readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import esbuild from 'esbuild';
import pc from 'picocolors';
import {
  CartridgeManifestSchema,
  resolveEntryFile,
} from '../schemas/manifest.js';
import { validateCartridge } from './validate.js';

export interface BuildCartridgeResult {
  success: boolean;
  outFile?: string;
  tsChecked: boolean;
  warnings: string[];
  errors: string[];
}

export async function buildCartridge(
  targetPath = '.',
  options: { skipTypecheck?: boolean; sourcemap?: boolean } = {},
): Promise<BuildCartridgeResult> {
  const dir = resolve(targetPath);
  const manifestPath = join(dir, 'manifest.json');
  const warnings: string[] = [];
  const errors: string[] = [];

  if (!existsSync(manifestPath)) {
    return {
      success: false,
      tsChecked: false,
      warnings,
      errors: [`Missing manifest.json in ${dir}`],
    };
  }

  const parsed = CartridgeManifestSchema.safeParse(
    JSON.parse(readFileSync(manifestPath, 'utf8')),
  );
  if (!parsed.success) {
    return {
      success: false,
      tsChecked: false,
      warnings,
      errors: parsed.error.issues.map(
        (i) => `manifest.${i.path.join('.')}: ${i.message}`,
      ),
    };
  }

  const manifest = parsed.data;
  const outRel = resolveEntryFile(manifest);
  const outFile = resolve(dir, outRel);

  const tsCandidates = [join(dir, 'src/index.ts'), join(dir, 'index.ts')];
  const tsEntry = tsCandidates.find((c) => existsSync(c));
  const jsSourceCandidate = join(dir, 'src/index.js');
  const entrySource = tsEntry ?? (existsSync(jsSourceCandidate) ? jsSourceCandidate : null);

  if (!entrySource) {
    return {
      success: false,
      tsChecked: false,
      warnings,
      errors: [`No TypeScript or src entrypoint found in ${dir} (checked src/index.ts, index.ts, src/index.js)`],
    };
  }

  let tsChecked = false;
  if (tsEntry && !options.skipTypecheck) {
    const tsconfigPath = join(dir, 'tsconfig.json');
    if (existsSync(tsconfigPath)) {
      const localTsc = resolve(dir, 'node_modules/.bin', process.platform === 'win32' ? 'tsc.cmd' : 'tsc');
      const cliTsc = resolve(
        fileURLToPath(new URL('../..', import.meta.url)),
        'node_modules/.bin',
        process.platform === 'win32' ? 'tsc.cmd' : 'tsc',
      );
      const tscBin = existsSync(localTsc) ? localTsc : existsSync(cliTsc) ? cliTsc : 'tsc';
      try {
        execFileSync(tscBin, ['--noEmit', '-p', tsconfigPath], {
          cwd: dir,
          stdio: 'pipe',
          shell: process.platform === 'win32',
        });
        tsChecked = true;
      } catch (err: any) {
        const out = String(err?.stdout ?? '') + String(err?.stderr ?? '');
        errors.push(`TypeScript check failed:\n${out.trim()}`);
        return { success: false, tsChecked: false, warnings, errors };
      }
    } else {
      warnings.push('No tsconfig.json found; skipping tsc --noEmit check.');
    }
  }

  try {
    await esbuild.build({
      entryPoints: [entrySource],
      bundle: true,
      format: 'cjs',
      target: 'es2020',
      platform: 'neutral',
      mainFields: ['module', 'main'],
      outfile: outFile,
      sourcemap: options.sourcemap ? 'inline' : false,
      minify: false,
      logLevel: 'silent',
    });
  } catch (err) {
    errors.push(`esbuild bundle failed: ${err instanceof Error ? err.message : String(err)}`);
    return { success: false, tsChecked, warnings, errors };
  }

  const smoke = await validateCartridge(dir);
  warnings.push(...smoke.warnings);
  if (!smoke.valid) {
    errors.push(...smoke.errors);
    return { success: false, outFile, tsChecked, warnings, errors };
  }

  return {
    success: true,
    outFile,
    tsChecked,
    warnings,
    errors,
  };
}

export async function runBuildCommand(
  targetPath = '.',
  options: { skipTypecheck?: boolean; sourcemap?: boolean } = {},
): Promise<number> {
  const res = await buildCartridge(targetPath, options);
  for (const w of res.warnings) {
    console.log(pc.yellow(`  warn  ${w}`));
  }
  if (!res.success) {
    for (const e of res.errors) {
      console.error(pc.red(`  fail  ${e}`));
    }
    return 1;
  }
  console.log(
    pc.green(
      `  pass  Built & smoke-tested in QuickJS -> ${res.outFile}${res.tsChecked ? ' (tsc passed)' : ''}`,
    ),
  );
  return 0;
}
