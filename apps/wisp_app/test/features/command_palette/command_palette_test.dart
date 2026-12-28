// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/features/command_palette/command_palette_models.dart';

void main() {
  final sampleItems = [
    CommandPaletteItem(
      id: 'cmd.play',
      title: 'Pause Playback',
      category: CommandPaletteCategory.playback,
      icon: Icons.pause,
      keywords: const ['stop', 'resume', 'toggle'],
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'cmd.habits',
      title: 'Open Listening Habits',
      category: CommandPaletteCategory.navigation,
      icon: Icons.insights,
      keywords: const ['stats', 'history', 'streaks'],
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'lib.artist.1',
      title: 'Radiohead',
      subtitle: 'Artist',
      category: CommandPaletteCategory.library,
      icon: Icons.person,
      isArtist: true,
      onExecute: () {},
    ),
    CommandPaletteItem(
      id: 'lib.playlist.1',
      title: 'Late Night Focus',
      subtitle: 'Playlist',
      category: CommandPaletteCategory.library,
      icon: Icons.queue_music,
      isPlaylist: true,
      onExecute: () {},
    ),
  ];

  group('ParsedCommandQuery', () {
    test('parses >, @, and # prefix modes', () {
      expect(ParsedCommandQuery.parse('>play').mode, CommandPalettePrefixMode.commandsOnly);
      expect(ParsedCommandQuery.parse('>play').term, 'play');
      expect(ParsedCommandQuery.parse('@radio').mode, CommandPalettePrefixMode.artistsOnly);
      expect(ParsedCommandQuery.parse('@radio').term, 'radio');
      expect(ParsedCommandQuery.parse('#focus').mode, CommandPalettePrefixMode.playlistsOnly);
      expect(ParsedCommandQuery.parse('#focus').term, 'focus');
      expect(ParsedCommandQuery.parse('habits').mode, CommandPalettePrefixMode.all);
    });
  });

  group('filterAndRankCommandPaletteItems', () {
    test('filters by prefix mode', () {
      final cmds = filterAndRankCommandPaletteItems(sampleItems, '>');
      expect(cmds.map((e) => e.id), ['cmd.play', 'cmd.habits']);

      final artists = filterAndRankCommandPaletteItems(sampleItems, '@rad');
      expect(artists.map((e) => e.id), ['lib.artist.1']);

      final playlists = filterAndRankCommandPaletteItems(sampleItems, '#lat');
      expect(playlists.map((e) => e.id), ['lib.playlist.1']);
    });

    test('matches keywords and subsequence queries', () {
      final byKeyword = filterAndRankCommandPaletteItems(sampleItems, 'streaks');
      expect(byKeyword.map((e) => e.id), contains('cmd.habits'));

      final bySubseq = filterAndRankCommandPaletteItems(sampleItems, 'lnf');
      expect(bySubseq.map((e) => e.id), ['lib.playlist.1']);
    });

    test('ranks exact/prefix matches above substring matches', () {
      final items = [
        CommandPaletteItem(
          id: 'sub',
          title: 'Open Settings',
          category: CommandPaletteCategory.navigation,
          icon: Icons.settings,
          onExecute: () {},
        ),
        CommandPaletteItem(
          id: 'prefix',
          title: 'Settings: Audio',
          category: CommandPaletteCategory.navigation,
          icon: Icons.tune,
          onExecute: () {},
        ),
      ];
      final ranked = filterAndRankCommandPaletteItems(items, 'settings');
      expect(ranked.first.id, 'prefix');
    });
  });
}
