// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';

class WispMobileSpotifyNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const WispMobileSpotifyNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final l10n = context.l10n;
    final destinations = [
      NavigationDestination(
        icon: const Icon(Icons.home_outlined),
        selectedIcon: Icon(tokens.homeIcon, color: colorScheme.primary),
        label: l10n.navHome,
      ),
      NavigationDestination(
        icon: const Icon(Icons.search_outlined),
        selectedIcon: Icon(tokens.searchIcon, color: colorScheme.primary),
        label: l10n.navSearch,
      ),
      NavigationDestination(
        icon: const Icon(Icons.library_music_outlined),
        selectedIcon: Icon(tokens.libraryIcon, color: colorScheme.primary),
        label: l10n.navLibrary,
      ),
    ];
    final safeIndex = selectedIndex.clamp(0, destinations.length - 1);
    final canvas = context.colors.canvas;

    return MediaQuery(
      data: MediaQuery.of(context).removePadding(removeTop: true),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [
              canvas.withValues(alpha: 0.96),
              canvas.withValues(alpha: 0.78),
              canvas.withValues(alpha: 0.40),
              Colors.transparent,
            ],
            stops: const [0.0, 0.45, 0.8, 1.0],
          ),
        ),
        child: NavigationBar(
          maintainBottomViewPadding: true,
          selectedIndex: safeIndex,
          onDestinationSelected: onDestinationSelected,
          backgroundColor: Colors.transparent,
          elevation: 0,
          shadowColor: Colors.transparent,
          surfaceTintColor: Colors.transparent,
          indicatorColor: colorScheme.primary.withValues(alpha: 0.2),
          destinations: destinations,
          height: 56,
          indicatorShape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          labelPadding: EdgeInsets.zero,
          labelTextStyle: WidgetStateProperty.all(
            const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
        ),
      ),
    );
  }
}

