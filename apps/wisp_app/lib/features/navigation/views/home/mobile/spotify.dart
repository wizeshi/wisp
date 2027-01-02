// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../home_view_data.dart';
import '../home_widgets.dart';

class MobileSpotifyHome extends StatelessWidget {
  final HomeViewData data;
  final HomeViewActions actions;

  const MobileSpotifyHome({
    super.key,
    required this.data,
    required this.actions,
  });

  List<Widget> _buildQuickGridTiles(BuildContext context) {
    final quickItems = buildHomeQuickTileItems(data);
    return [
      for (final item in quickItems)
        if (buildHomeQuickTile(
              context,
              item,
              isMobile: true,
              actions: actions,
            )
            case final tile?)
          Padding(padding: const EdgeInsets.only(bottom: 12), child: tile),
    ];
  }

  List<Widget> _buildDynamicSections({int? skipIndex}) {
    if (data.homeSections.isEmpty) return const [];
    final widgets = <Widget>[];

    final entries = data.homeSections.entries.skip(1).toList(growable: false);
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.value.isEmpty) continue;
      final items = i == skipIndex
          ? entry.value.skip(1).toList(growable: false)
          : entry.value;
      if (items.isEmpty) continue;
      final sectionWidget = buildHomeSection(
        entry.key,
        items,
        showTitle: true,
      );
      if (sectionWidget != null) {
        widgets.add(sectionWidget);
      }
    }
    return widgets;
  }

  @override
  Widget build(BuildContext context) {
    final quickTiles = _buildQuickGridTiles(context);
    final leftQuickTiles = <Widget>[];
    final rightQuickTiles = <Widget>[];

    for (var i = 0; i < quickTiles.length; i++) {
      if (i.isEven) {
        leftQuickTiles.add(quickTiles[i]);
      } else {
        rightQuickTiles.add(quickTiles[i]);
      }
    }

    final dynamicEntries = data.homeSections.isEmpty
        ? const <MapEntry<String, List<dynamic>>>[]
        : data.homeSections.entries.skip(1).toList(growable: false);
    final newMusicIndex = dynamicEntries.indexWhere(
      (entry) => entry.key.trim().toLowerCase() == 'new music',
    );
    final featuredCard =
        newMusicIndex >= 0 && dynamicEntries[newMusicIndex].value.isNotEmpty
            ? buildHomeCard(
                dynamicEntries[newMusicIndex].value.first,
                useSpecialCardStyle: true,
                specialEyebrow: dynamicEntries[newMusicIndex].key,
                compactSpecial: true,
              )
            : null;

    final dynamicSections = _buildDynamicSections(
      skipIndex: featuredCard != null ? newMusicIndex : null,
    );

    return SafeArea(
      bottom: false,
      child: WispCustomScrollView(
        key: const PageStorageKey('home_mobile_spotify'),
        controller: data.scrollController,
        slivers: [
          // Header with greeting & settings icon
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Text(
                          data.greeting,
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.bold,
                            color: context.colors.textPrimary,
                          ),
                        ),
                      ),
                      if (data.cartridgeSelector != null) ...[
                        const SizedBox(width: 6),
                        data.cartridgeSelector!,
                      ],
                      ...buildHomeMobileHeaderActions(
                        context,
                        actions,
                        useAppleIcon: false,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  buildHomeMobileQuickActionPills(context, actions),
                ],
              ),
            ),
          ),

          // 2-column grid for playlists and albums
          if (quickTiles.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: leftQuickTiles)),
                    const SizedBox(width: 12),
                    Expanded(child: Column(children: rightQuickTiles)),
                  ],
                ),
              ),
            ),

          if (featuredCard != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(height: 152, child: featuredCard),
              ),
            ),

          // Dynamic Sections
          ...dynamicSections.map(
            (section) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: section,
              ),
            ),
          ),

          // Bottom padding for persistent docked player and bottom nav bar
          const MobileBottomPaddingSliver(extra: 0),
        ],
      ),
    );
  }
}

