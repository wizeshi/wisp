// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../home_view_data.dart';
import '../home_widgets.dart';

class MobileAppleMusicHome extends StatelessWidget {
  final HomeViewData data;
  final HomeViewActions actions;

  const MobileAppleMusicHome({
    super.key,
    required this.data,
    required this.actions,
  });

  List<Widget> _buildDynamicSections(BuildContext context, {int? skipIndex}) {
    if (data.homeSections.isEmpty) return const [];
    final widgets = <Widget>[];

    final entries = data.homeSections.entries.toList(growable: false);
    for (var i = 0; i < entries.length; i++) {
      var entry = entries[i];
      if (entry.value.isEmpty) continue;
      final items = i == skipIndex
          ? entry.value.skip(1).toList(growable: false)
          : entry.value;
      if (items.isEmpty) continue;
      if (i == 0) {
        entry = MapEntry(context.l10n.homeRecents, items);
      } else {
        entry = MapEntry(entry.key, items);
      }
      final sectionWidget = buildHomeSection(
        entry.key,
        entry.value,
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
    final colors = context.colors;
    final entries = data.homeSections.entries.toList(growable: false);
    final newMusicIndex = entries.indexWhere(
      (entry) => entry.key.trim().toLowerCase() == 'new music',
    );
    final featuredCard =
        newMusicIndex >= 0 && entries[newMusicIndex].value.isNotEmpty
            ? buildHomeCard(
                entries[newMusicIndex].value.first,
                useSpecialCardStyle: true,
                specialEyebrow: entries[newMusicIndex].key,
                compactSpecial: true,
              )
            : null;
    final dynamicSections = _buildDynamicSections(
      context,
      skipIndex: featuredCard != null ? newMusicIndex : null,
    );

    return SafeArea(
      bottom: false,
      child: WispCustomScrollView(
        key: const PageStorageKey('home_mobile_apple'),
        controller: data.scrollController,
        slivers: [
          // iOS-style Large Title Header
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.l10n.homeTitle,
                          style: TextStyle(
                            fontSize: 34,
                            fontWeight: FontWeight.bold,
                            color: colors.textPrimary,
                            letterSpacing: -0.5,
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
                        useAppleIcon: true,
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  buildHomeMobileQuickActionPills(context, actions),
                  const SizedBox(height: 10),
                  Divider(color: colors.borderSubtle, height: 1),
                ],
              ),
            ),
          ),

          if (featuredCard != null)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: SizedBox(height: 152, child: featuredCard),
              ),
            )
          else
            const SliverToBoxAdapter(child: SizedBox(height: 8)),

          ...dynamicSections.map(
            (section) => SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: section,
              ),
            ),
          ),

          // Bottom padding
          const MobileBottomPaddingSliver(extra: 0),
        ],
      ),
    );
  }
}

