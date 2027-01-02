// Copyright © 2026 wizeshi

import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import '../home_view_data.dart';
import '../home_widgets.dart';

class DesktopOriginalHome extends StatelessWidget {
  final HomeViewData data;
  final HomeViewActions actions;

  const DesktopOriginalHome({
    super.key,
    required this.data,
    required this.actions,
  });

  Widget? _buildQuickGrid(List<dynamic> items) {
    if (items.isEmpty) return null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final itemsPerRow = (constraints.maxWidth / 240).floor().clamp(1, 4);
        final maxItems = min(itemsPerRow * 2, 8);
        final tiles = items
            .map<Widget?>(
              (item) => buildHomeQuickTile(
                context,
                item,
                isMobile: false,
                actions: actions,
              ),
            )
            .whereType<Widget>()
            .take(maxItems)
            .toList();
        if (tiles.isEmpty) return const SizedBox.shrink();

        final rowCount = ((tiles.length + itemsPerRow - 1) / itemsPerRow)
            .floor();
        return Column(
          children: [
            for (var row = 0; row < rowCount; row++)
              Padding(
                padding: EdgeInsets.only(bottom: row == rowCount - 1 ? 24 : 12),
                child: Row(
                  children: List.generate(itemsPerRow, (col) {
                    final index = row * itemsPerRow + col;
                    final tile = index < tiles.length
                        ? RepaintBoundary(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(16),
                              child: tiles[index],
                            ),
                          )
                        : const SizedBox.shrink();
                    if (col == itemsPerRow - 1) {
                      return Expanded(child: tile);
                    }
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 12),
                        child: tile,
                      ),
                    );
                  }),
                ),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final viewWidth = MediaQuery.sizeOf(context).width;
    final quickRows = _buildQuickGrid(buildHomeQuickTileItems(data));

    final dynamicEntries = data.homeSections.isEmpty
        ? const <MapEntry<String, List<dynamic>>>[]
        : data.homeSections.entries.skip(1).toList(growable: false);
    final newMusicIndex = dynamicEntries.indexWhere(
      (entry) => entry.key.trim().toLowerCase() == 'new music',
    );
    final showSpecial =
        viewWidth >= 1100 &&
        newMusicIndex >= 0 &&
        dynamicEntries[newMusicIndex].value.isNotEmpty;
    final featuredCard = showSpecial
        ? buildHomeCard(
            dynamicEntries[newMusicIndex].value.first,
            useSpecialCardStyle: true,
            specialEyebrow: dynamicEntries[newMusicIndex].key,
          )
        : null;

    final sections = <Widget>[];
    for (var i = 0; i < dynamicEntries.length; i++) {
      final entry = dynamicEntries[i];
      if (entry.value.isEmpty) continue;
      final items = (featuredCard != null && i == newMusicIndex)
          ? entry.value.skip(1).toList(growable: false)
          : entry.value;
      if (items.isEmpty) continue;
      final sectionWidget = buildHomeSection(entry.key, items, showTitle: true);
      if (sectionWidget != null) {
        sections.add(sectionWidget);
      }
    }

    return WispListView(
      key: const PageStorageKey('home_desktop_original'),
      controller: data.scrollController,
      padding: const EdgeInsets.fromLTRB(28, 24, 28, 28),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                data.greeting,
                style: TextStyle(
                  fontSize: 30,
                  fontWeight: FontWeight.bold,
                  color: colors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
            ),
            if (data.cartridgeSelector != null) ...[
              const SizedBox(width: 12),
              data.cartridgeSelector!,
            ],
          ],
        ),
        const SizedBox(height: 16),
        ?quickRows,
        if (featuredCard != null) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: SizedBox(height: 196, child: featuredCard),
          ),
          const SizedBox(height: 24),
        ],
        ...sections,
      ],
    );
  }
}
