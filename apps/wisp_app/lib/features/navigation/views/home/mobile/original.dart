// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../home_view_data.dart';
import '../home_widgets.dart';

class MobileOriginalHome extends StatelessWidget {
  final HomeViewData data;
  final HomeViewActions actions;

  const MobileOriginalHome({
    super.key,
    required this.data,
    required this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final quickItems = buildHomeQuickTileItems(data);
    final quickTiles = [
      for (final item in quickItems)
        if (buildHomeQuickTile(
              context,
              item,
              isMobile: true,
              actions: actions,
            )
            case final tile?)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: tile,
            ),
          ),
    ];

    final leftTiles = <Widget>[];
    final rightTiles = <Widget>[];
    for (var i = 0; i < quickTiles.length; i++) {
      if (i.isEven) {
        leftTiles.add(quickTiles[i]);
      } else {
        rightTiles.add(quickTiles[i]);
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

    return SafeArea(
      bottom: false,
      child: WispCustomScrollView(
        key: const PageStorageKey('home_mobile_original'),
        controller: data.scrollController,
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Container(
                padding: const EdgeInsets.fromLTRB(18, 16, 14, 14),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      colors.tintedHeader(primary),
                      colors.tintedSubtle(primary),
                    ],
                  ),
                  border: Border.all(color: colors.borderSubtle),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                data.greeting,
                                style: TextStyle(
                                  fontSize: 24,
                                  fontWeight: FontWeight.bold,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                context.l10n.homePickUpWhereLeftOff,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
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
                    const SizedBox(height: 12),
                    buildHomeMobileQuickActionPills(
                      context,
                      actions,
                      pillBackgroundColor: colors.isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.06),
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (quickTiles.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: Column(children: leftTiles)),
                    const SizedBox(width: 10),
                    Expanded(child: Column(children: rightTiles)),
                  ],
                ),
              ),
            ),
          if (featuredCard != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: SizedBox(height: 152, child: featuredCard),
              ),
            ),
          ...sections.map(
            (section) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: section,
              ),
            ),
          ),
          const MobileBottomPaddingSliver(extra: 0),
        ],
      ),
    );
  }
}
