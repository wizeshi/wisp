// Copyright © 2026 wizeshi
//
// Pure-Dart localization helper CLI for wisp.
//
// Usage (from repository root):
//   dart run scripts/l10n_tool.dart status [--target app|installer|all]
//   dart run scripts/l10n_tool.dart export-todo [--prefix <p>] [--locale pt|pt_PT] [--target app|installer]
//   dart run scripts/l10n_tool.dart validate [--target app|installer|all]

import 'dart:convert';
import 'dart:io';

class _L10nTarget {
  final String name;
  final String arbDir;

  const _L10nTarget(this.name, this.arbDir);
}

const List<_L10nTarget> _allTargets = [
  _L10nTarget('app', 'apps/wisp_app/lib/l10n'),
  _L10nTarget('installer', 'apps/wisp_installer/lib/l10n'),
];

const List<String> _translationLocales = ['pt', 'pt_PT'];

final RegExp _capitalWispRegex = RegExp(r'\bWisp\b');
final RegExp _placeholderRegex = RegExp(r'\{([a-zA-Z_][a-zA-Z0-9_]*)(?=\s*[,}])');

void main(List<String> args) {
  if (args.isEmpty || args.first == '--help' || args.first == '-h') {
    _printUsage();
    exit(args.isEmpty ? 1 : 0);
  }

  final command = args.first;
  String targetName = 'app';
  String locale = 'pt';
  String? prefix;

  for (var i = 1; i < args.length; i++) {
    final arg = args[i];
    if (arg == '--target' && i + 1 < args.length) {
      targetName = args[++i];
    } else if (arg == '--locale' && i + 1 < args.length) {
      locale = args[++i];
    } else if (arg == '--prefix' && i + 1 < args.length) {
      prefix = args[++i];
    } else if (arg == '--help' || arg == '-h') {
      _printUsage();
      exit(0);
    } else {
      stderr.writeln('Unknown argument: $arg');
      _printUsage();
      exit(1);
    }
  }

  final targets = _resolveTargets(targetName);
  if (targets.isEmpty) {
    stderr.writeln('Unknown target "$targetName". Use app, installer, or all.');
    exit(1);
  }

  switch (command) {
    case 'status':
      exit(_runStatus(targets));
    case 'export-todo':
      exit(_runExportTodo(targets.first, locale: locale, prefix: prefix));
    case 'validate':
      exit(_runValidate(targets));
    default:
      stderr.writeln('Unknown command "$command".');
      _printUsage();
      exit(1);
  }
}

void _printUsage() {
  stdout.writeln('''
wisp l10n helper CLI

Commands:
  status       Show translation progress and key breakdown by prefix
  export-todo  Print untranslated keys as a copy-pasteable ARB JSON snippet
  validate     Validate JSON syntax, orphan keys, placeholders, Discord limits, and lowercase "wisp" branding

Options:
  --target <app|installer|all>   Target package (default: app)
  --locale <pt|pt_PT>            Translation locale for export-todo (default: pt)
  --prefix <prefix>              Filter keys starting with <prefix> (export-todo)
''');
}

List<_L10nTarget> _resolveTargets(String targetName) {
  if (targetName == 'all') return _allTargets;
  return _allTargets.where((t) => t.name == targetName).toList();
}

Map<String, dynamic>? _readArb(String path, List<String> errors) {
  final file = File(path);
  if (!file.existsSync()) {
    errors.add('Missing file: $path');
    return null;
  }
  try {
    final decoded = jsonDecode(file.readAsStringSync());
    if (decoded is! Map<String, dynamic>) {
      errors.add('ARB root is not a JSON object: $path');
      return null;
    }
    return decoded;
  } catch (e) {
    errors.add('Invalid JSON in $path: $e');
    return null;
  }
}

Iterable<String> _messageKeys(Map<String, dynamic> arb) {
  return arb.keys.where((k) => !k.startsWith('@'));
}

String _extractPrefix(String key) {
  final match = RegExp(r'^([a-z]+)').firstMatch(key);
  return match?.group(1) ?? 'other';
}

Set<String> _extractPlaceholders(String message) {
  final result = <String>{};
  for (final match in _placeholderRegex.allMatches(message)) {
    final name = match.group(1);
    if (name != null) {
      result.add(name);
    }
  }
  return result;
}

int _runStatus(List<_L10nTarget> targets) {
  var exitCode = 0;
  for (final target in targets) {
    final errors = <String>[];
    final en = _readArb('${target.arbDir}/app_en.arb', errors);
    if (en == null) {
      for (final err in errors) {
        stderr.writeln('[ERROR] $err');
      }
      exitCode = 1;
      continue;
    }

    final enKeys = _messageKeys(en).toList();
    final total = enKeys.length;
    stdout.writeln('=== ${target.name} (${target.arbDir}) ===');
    stdout.writeln('Total English keys: $total');

    for (final locale in _translationLocales) {
      final path = '${target.arbDir}/app_$locale.arb';
      final file = File(path);
      if (!file.existsSync()) {
        stdout.writeln('  [$locale] MISSING FILE ($path)');
        continue;
      }
      final trErrors = <String>[];
      final tr = _readArb(path, trErrors);
      if (tr == null) {
        for (final err in trErrors) {
          stderr.writeln('  [ERROR] $err');
        }
        exitCode = 1;
        continue;
      }
      final translated = enKeys.where((k) => tr.containsKey(k)).length;
      final remaining = total - translated;
      final pct = total == 0 ? 100.0 : (translated / total) * 100.0;
      stdout.writeln(
        '  [$locale] $translated/$total translated (${pct.toStringAsFixed(1)}%), $remaining remaining',
      );
    }

    final byPrefix = <String, int>{};
    for (final k in enKeys) {
      final p = _extractPrefix(k);
      byPrefix[p] = (byPrefix[p] ?? 0) + 1;
    }
    final sortedPrefixes = byPrefix.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    stdout.writeln('  Prefixes:');
    for (final entry in sortedPrefixes) {
      stdout.writeln('    ${entry.key.padRight(16)} ${entry.value}');
    }
    stdout.writeln();
  }
  return exitCode;
}

int _runExportTodo(
  _L10nTarget target, {
  required String locale,
  String? prefix,
}) {
  final errors = <String>[];
  final en = _readArb('${target.arbDir}/app_en.arb', errors);
  final tr = _readArb('${target.arbDir}/app_$locale.arb', errors);
  if (en == null || tr == null) {
    for (final err in errors) {
      stderr.writeln('[ERROR] $err');
    }
    return 1;
  }

  final todo = <String, dynamic>{};
  for (final key in _messageKeys(en)) {
    if (prefix != null && !key.startsWith(prefix)) continue;
    if (tr.containsKey(key)) continue;

    final meta = en['@$key'];
    if (meta is Map<String, dynamic>) {
      final desc = meta['description'];
      final placeholders = meta['placeholders'];
      if (desc != null || placeholders != null) {
        stdout.writeln(
          '// @$key: ${desc ?? ""}${placeholders != null ? " | placeholders: ${(placeholders as Map).keys.join(", ")}" : ""}',
        );
      }
    }
    todo[key] = en[key];
  }

  if (todo.isEmpty) {
    stdout.writeln(
      '// All keys${prefix != null ? ' with prefix "$prefix"' : ''} are already translated in app_$locale.arb.',
    );
    return 0;
  }

  const encoder = JsonEncoder.withIndent('  ');
  stdout.writeln(encoder.convert(todo));
  return 0;
}

int _runValidate(List<_L10nTarget> targets) {
  final errors = <String>[];
  var checkedTargets = 0;

  for (final target in targets) {
    final enPath = '${target.arbDir}/app_en.arb';
    final en = _readArb(enPath, errors);
    if (en == null) continue;
    checkedTargets++;

    final enKeys = _messageKeys(en).toSet();

    // Check English file branding & Discord 32-char button limit.
    for (final key in enKeys) {
      final value = en[key];
      if (value is! String) {
        errors.add('$enPath: "$key" value must be a String');
        continue;
      }
      if (_capitalWispRegex.hasMatch(value)) {
        errors.add('$enPath: "$key" contains capitalized "Wisp" (use lowercase "wisp")');
      }
      final meta = en['@$key'];
      final desc = meta is Map<String, dynamic>
          ? (meta['description']?.toString() ?? '')
          : '';
      final isDiscordButton =
          (key.startsWith('discord') && key.contains('Button')) ||
          desc.toLowerCase().contains('32 characters');
      if (isDiscordButton && value.length > 32) {
        errors.add(
          '$enPath: "$key" exceeds Discord RPC 32-character limit (${value.length} chars): "$value"',
        );
      }
    }

    // Validate translation ARB files.
    for (final locale in _translationLocales) {
      final trPath = '${target.arbDir}/app_$locale.arb';
      final tr = _readArb(trPath, errors);
      if (tr == null) continue;

      for (final key in _messageKeys(tr)) {
        if (!enKeys.contains(key)) {
          errors.add('$trPath: orphan key "$key" not found in app_en.arb');
          continue;
        }
        final trValue = tr[key];
        final enValue = en[key];
        if (trValue is! String) {
          errors.add('$trPath: "$key" value must be a String');
          continue;
        }
        if (enValue is String) {
          final enPh = _extractPlaceholders(enValue);
          final trPh = _extractPlaceholders(trValue);
          if (enPh.length != trPh.length || !enPh.containsAll(trPh)) {
            errors.add(
              '$trPath: placeholder mismatch for "$key" (expected $enPh, got $trPh)',
            );
          }
        }
        if (_capitalWispRegex.hasMatch(trValue)) {
          errors.add(
            '$trPath: "$key" contains capitalized "Wisp" (use lowercase "wisp")',
          );
        }
        final meta = en['@$key'];
        final desc = meta is Map<String, dynamic>
            ? (meta['description']?.toString() ?? '')
            : '';
        final isDiscordButton =
            (key.startsWith('discord') && key.contains('Button')) ||
            desc.toLowerCase().contains('32 characters');
        if (isDiscordButton && trValue.length > 32) {
          errors.add(
            '$trPath: "$key" exceeds Discord RPC 32-character limit (${trValue.length} chars): "$trValue"',
          );
        }
      }
    }
  }

  if (errors.isNotEmpty) {
    stderr.writeln('l10n validation failed with ${errors.length} error(s):');
    for (final err in errors) {
      stderr.writeln('  - $err');
    }
    return 1;
  }

  stdout.writeln(
    'l10n validation passed for $checkedTargets target(s) (0 errors).',
  );
  return 0;
}
