// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';

enum CommandPaletteCategory {
  playback,
  navigation,
  window,
  library,
  recentTracks,
  search;

  String localizedLabel(AppLocalizations l10n) => switch (this) {
    CommandPaletteCategory.playback => l10n.paletteCatPlayback,
    CommandPaletteCategory.navigation => l10n.paletteCatNavigation,
    CommandPaletteCategory.window => l10n.paletteCatWindow,
    CommandPaletteCategory.library => l10n.paletteCatLibrary,
    CommandPaletteCategory.recentTracks => l10n.paletteCatRecentTracks,
    CommandPaletteCategory.search => l10n.paletteCatSearch,
  };

  String get label => localizedLabel(AppLocaleService.instance.l10n);
}

enum CommandPalettePrefixMode {
  all,
  commandsOnly, // `>`
  artistsOnly, // `@`
  playlistsOnly, // `#`
}

class CommandPaletteItem {
  final String id;
  final String title;
  final String? subtitle;
  final CommandPaletteCategory category;
  final IconData icon;
  final String? shortcutLabel;
  final List<String> keywords;
  final FutureOr<void> Function() onExecute;
  final bool isArtist;
  final bool isPlaylist;

  const CommandPaletteItem({
    required this.id,
    required this.title,
    this.subtitle,
    required this.category,
    required this.icon,
    this.shortcutLabel,
    this.keywords = const [],
    required this.onExecute,
    this.isArtist = false,
    this.isPlaylist = false,
  });

  bool get isCommand =>
      category == CommandPaletteCategory.playback ||
      category == CommandPaletteCategory.navigation ||
      category == CommandPaletteCategory.window;
}

class ParsedCommandQuery {
  final CommandPalettePrefixMode mode;
  final String term;

  const ParsedCommandQuery({required this.mode, required this.term});

  factory ParsedCommandQuery.parse(String raw) {
    final trimmed = raw.trimLeft();
    if (trimmed.startsWith('>')) {
      return ParsedCommandQuery(
        mode: CommandPalettePrefixMode.commandsOnly,
        term: trimmed.substring(1).trim(),
      );
    }
    if (trimmed.startsWith('@')) {
      return ParsedCommandQuery(
        mode: CommandPalettePrefixMode.artistsOnly,
        term: trimmed.substring(1).trim(),
      );
    }
    if (trimmed.startsWith('#')) {
      return ParsedCommandQuery(
        mode: CommandPalettePrefixMode.playlistsOnly,
        term: trimmed.substring(1).trim(),
      );
    }
    return ParsedCommandQuery(
      mode: CommandPalettePrefixMode.all,
      term: trimmed.trim(),
    );
  }
}

/// Returns a positive relevance score if [item] matches [query], or `null` if
/// it does not match. Higher scores rank first.
int? scoreCommandPaletteItem(CommandPaletteItem item, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return 100 - item.category.index * 10;

  final title = item.title.toLowerCase();
  final subtitle = item.subtitle?.toLowerCase() ?? '';
  final keywords = item.keywords.map((k) => k.toLowerCase()).toList();

  var score = 0;
  if (title == q) {
    score = 1000;
  } else if (title.startsWith(q)) {
    score = 820 - (title.length - q.length).clamp(0, 120);
  } else {
    final wordBoundary = RegExp('(^|[\\s\\-_/])${RegExp.escape(q)}');
    if (wordBoundary.hasMatch(title)) {
      score = 680;
    } else if (title.contains(q)) {
      score = 540 - title.indexOf(q).clamp(0, 120);
    } else if (keywords.any((k) => k == q || k.startsWith(q))) {
      score = 460;
    } else if (subtitle.contains(q) || keywords.any((k) => k.contains(q))) {
      score = 340;
    } else {
      final subseq = _subsequenceScore(title, q);
      if (subseq == null) return null;
      score = subseq;
    }
  }

  // Slight boost for direct actions over library items when tied.
  if (item.isCommand) {
    score += 20;
  }
  return score;
}

int? _subsequenceScore(String target, String query) {
  var ti = 0;
  var qi = 0;
  var consecutive = 0;
  var bonus = 0;

  while (ti < target.length && qi < query.length) {
    if (target[ti] == query[qi]) {
      if (ti == 0 || target[ti - 1] == ' ' || target[ti - 1] == '-') {
        bonus += 15;
      }
      consecutive++;
      bonus += consecutive * 4;
      qi++;
    } else {
      consecutive = 0;
    }
    ti++;
  }

  if (qi < query.length) return null;
  return 100 + bonus - (target.length - query.length).clamp(0, 80);
}

List<CommandPaletteItem> filterAndRankCommandPaletteItems(
  List<CommandPaletteItem> items,
  String rawQuery, {
  int maxResults = 40,
}) {
  final parsed = ParsedCommandQuery.parse(rawQuery);
  final scored = <(CommandPaletteItem, int)>[];

  for (final item in items) {
    switch (parsed.mode) {
      case CommandPalettePrefixMode.commandsOnly:
        if (!item.isCommand) continue;
        break;
      case CommandPalettePrefixMode.artistsOnly:
        if (!item.isArtist) continue;
        break;
      case CommandPalettePrefixMode.playlistsOnly:
        if (!item.isPlaylist) continue;
        break;
      case CommandPalettePrefixMode.all:
        break;
    }

    final s = scoreCommandPaletteItem(item, parsed.term);
    if (s != null) {
      scored.add((item, s));
    }
  }

  scored.sort((a, b) {
    final cmp = b.$2.compareTo(a.$2);
    if (cmp != 0) return cmp;
    return a.$1.category.index.compareTo(b.$1.category.index);
  });

  return scored.take(maxResults).map((e) => e.$1).toList(growable: false);
}
