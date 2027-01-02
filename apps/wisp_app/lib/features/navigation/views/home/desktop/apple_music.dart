// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rails/card_rail.dart';
import '../home_view_data.dart';
import '../home_widgets.dart';

class DesktopAppleMusicHome extends StatelessWidget {
  final HomeViewData data;
  final HomeViewActions actions;

  const DesktopAppleMusicHome({
    super.key,
    required this.data,
    required this.actions,
  });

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
              )
            : null;

    final rails = <Widget>[];
    for (var i = 0; i < entries.length; i++) {
      final entry = entries[i];
      if (entry.value.isEmpty) continue;
      final sectionItems = ((featuredCard != null && i == newMusicIndex)
              ? entry.value.skip(1)
              : entry.value)
          .where(isRenderableHomeItem)
          .toList(growable: false);
      if (sectionItems.isEmpty) continue;
      final title = i == 0 ? context.l10n.homeRecentlyPlayed : entry.key;
      rails.add(
        CardRail<dynamic>(
          title: title,
          items: sectionItems,
          itemWidth: 192,
          itemBuilder: (context, item) =>
              buildHomeCard(item) ?? const SizedBox.shrink(),
        ),
      );
    }

    return WispListView(
      key: const PageStorageKey('home_desktop_apple'),
      controller: data.scrollController,
      padding: const EdgeInsets.fromLTRB(32, 24, 32, 28),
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
              const SizedBox(width: 12),
              data.cartridgeSelector!,
            ],
          ],
        ),
        const SizedBox(height: 8),
        Divider(color: colors.borderSubtle, height: 1),
        const SizedBox(height: 20),
        if (featuredCard != null) ...[
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: SizedBox(height: 196, child: featuredCard),
          ),
          const SizedBox(height: 24),
        ],
        ...rails,
      ],
    );
  }
}
