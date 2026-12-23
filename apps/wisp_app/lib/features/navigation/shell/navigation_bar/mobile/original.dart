// Copyright © 2026 wizeshi

import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

class WispMobileOriginalNavBar extends StatelessWidget {
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  const WispMobileOriginalNavBar({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    final destinations = [
      M3ENavigationBarDestination(
        icon: const Icon(Icons.home_outlined),
        selectedIcon: Icon(tokens.homeIcon, color: colorScheme.primary),
        label: 'Home',
      ),
      M3ENavigationBarDestination(
        icon: Icon(tokens.searchIcon),
        selectedIcon: Icon(tokens.searchIcon, color: colorScheme.primary),
        label: 'Search',
      ),
      M3ENavigationBarDestination(
        icon: const Icon(Icons.library_music_outlined),
        selectedIcon: Icon(tokens.libraryIcon, color: colorScheme.primary),
        label: 'Library',
      ),
    ];
    final safeIndex = selectedIndex.clamp(0, destinations.length - 1);

    return M3ENavigationBar(
      selectedIndex: safeIndex,
      onDestinationSelected: onDestinationSelected,
      destinations: destinations,
      backgroundColor: context.colors.chrome,
      indicatorColor: colorScheme.primary.withValues(alpha: 0.2),
      indicatorStyle: M3ENavBarIndicatorStyle.pill,
      shapeFamily: M3ENavBarShapeFamily.square,
      safeArea: true,
    );
  }
}

