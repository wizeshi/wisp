import { Command } from 'commander';
import pc from 'picocolors';
import { runValidateCommand } from './commands/validate.js';
import { runTestCommand } from './commands/test.js';
import { runBuildCommand } from './commands/build.js';
import { runInitCommand } from './commands/init.js';
import { runIndexCommand } from './commands/index.js';

const program = new Command();

program
  .name('cartridge')
  .description('wisp Cartridge CLI — build, validate, index, and test wisp cartridges in QuickJS WASM')
  .version('1.0.0');

program
  .command('validate')
  .description('Validate manifest.json and load bundle inside QuickJS WASM sandbox')
  .argument('[path]', 'Path to cartridge directory', '.')
  .option('--json', 'Output JSON report')
  .action(async (path: string, opts: { json?: boolean }) => {
    const code = await runValidateCommand(path, opts);
    process.exitCode = code;
  });

program
  .command('test')
  .description('Run cartridge endpoint(s) in QuickJS WASM and verify outputs against wisp generic templates')
  .argument('[path]', 'Path to cartridge directory', '.')
  .argument('[endpoint]', 'Optional single endpoint to test (omit to test all exported endpoints)')
  .option('-e, --endpoint <name>', 'Test a single endpoint by name')
  .option('-m, --mock <file>', 'Mock fixtures JSON file')
  .option(
    '--auth <path>',
    'Auth cartridge directory for wisp.auth.getTokens delegation (repeatable)',
    (value: string, prev: string[] = []) => [...prev, value],
    [] as string[],
  )
  .option('-a, --args <json>', 'JSON array of arguments passed to endpoint')
  .option('--live', 'Allow live HTTP requests when no mock rule matches')
  .option('--timeout <ms>', 'Execution timeout in milliseconds', (v) => Number(v), 15000)
  .option('--json', 'Output JSON report')
  .action(
    async (
      path: string,
      endpoint: string | undefined,
      opts: {
        endpoint?: string;
        mock?: string;
        auth?: string[];
        args?: string;
        live?: boolean;
        timeout?: number;
        json?: boolean;
      },
    ) => {
      const code = await runTestCommand(path, endpoint, {
        endpoint: opts.endpoint,
        mockPath: opts.mock,
        authPaths: opts.auth,
        argsJson: opts.args,
        live: opts.live,
        timeoutMs: opts.timeout,
        json: opts.json,
      });
      process.exitCode = code;
    },
  );

program
  .command('build')
  .description('Type-check TypeScript (if configured), bundle for ES2020 CommonJS, and smoke-load in QuickJS WASM')
  .argument('[path]', 'Path to cartridge directory', '.')
  .option('--skip-typecheck', 'Skip tsc --noEmit verification')
  .option('--sourcemap', 'Include inline sourcemap')
  .action(async (path: string, opts: { skipTypecheck?: boolean; sourcemap?: boolean }) => {
    const code = await runBuildCommand(path, opts);
    process.exitCode = code;
  });

program
  .command('init')
  .description('Scaffold a new TypeScript (default) or JavaScript wisp cartridge')
  .argument('<dir>', 'Target cartridge directory')
  .option('-t, --type <type>', 'Cartridge type: metadata, audio, lyrics, auth', 'metadata')
  .option('--ts', 'Scaffold TypeScript cartridge (default)')
  .option('--js', 'Scaffold plain JavaScript cartridge')
  .option('--id <id>', 'Cartridge id')
  .option('--name <name>', 'Display name')
  .option('--author <author>', 'Author name')
  .action(
    async (
      dir: string,
      opts: {
        type?: string;
        ts?: boolean;
        js?: boolean;
        id?: string;
        name?: string;
        author?: string;
      },
    ) => {
      const code = await runInitCommand(dir, opts);
      process.exitCode = code;
    },
  );

program
  .command('index')
  .description('Scan a repository of cartridges and generate a cartridges.json catalog index')
  .argument('[rootDir]', 'Root directory containing cartridges', 'cartridges')
  .option('-o, --output <file>', 'Output path (defaults to <rootDir>/cartridges.json)')
  .option('--name <name>', 'Repository display name')
  .option('--author <author>', 'Repository owner/author')
  .option('--repo <repo>', 'Repository identifier (e.g., owner/repo@branch)')
  .action(
    async (
      rootDir: string,
      opts: { output?: string; name?: string; author?: string; repo?: string },
    ) => {
      const code = await runIndexCommand(rootDir, opts);
      process.exitCode = code;
    },
  );

program.parseAsync(process.argv).catch((err) => {
  console.error(pc.red(err instanceof Error ? err.message : String(err)));
  process.exitCode = 1;
});
