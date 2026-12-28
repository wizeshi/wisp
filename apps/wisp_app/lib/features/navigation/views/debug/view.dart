// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/features/shell/navigation/navigation_history.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';

import 'cartridge_state_tab.dart';
import 'debug_components.dart';
import 'genres_habits_tab.dart';
import 'handoff_tab.dart';
import 'player_state_tab.dart';

enum DebugViewTab {
  // ignore: constant_identifier_names
  NavigationHistory('Navigation', Icons.alt_route_rounded),
  // ignore: constant_identifier_names
  PlayerState('Player', Icons.graphic_eq_rounded),
  // ignore: constant_identifier_names
  CartridgeState('Cartridges', Icons.extension_rounded),
  // ignore: constant_identifier_names
  Handoff('Handoff', Icons.cast_connected_rounded),
  // ignore: constant_identifier_names
  Genres('Genres & Habits', Icons.insights_rounded);

  final String label;
  final IconData icon;
  const DebugViewTab(this.label, this.icon);
}

/// Responsive Debug inspector styled after `DesktopSettingsShell`: fixed
/// sidebar rail on wide panes (`>= 720px`) and horizontal scrollable category
/// pills on narrow/mobile panes.
class DebugView extends StatefulWidget {
  const DebugView({super.key});

  @override
  State<DebugView> createState() => _DebugViewState();
}

class _DebugViewState extends State<DebugView> {
  static const double _narrowBreakpoint = 720.0;
  static const double _railWidth = 210.0;

  DebugViewTab _selectedTab = DebugViewTab.PlayerState;

  void _selectTab(DebugViewTab tab) {
    if (_selectedTab == tab) return;
    setState(() => _selectedTab = tab);
  }

  Widget _buildActiveTab(EdgeInsetsGeometry padding) {
    return KeyedSubtree(
      key: ValueKey(_selectedTab),
      child: switch (_selectedTab) {
        DebugViewTab.NavigationHistory => _NavigationHistoryTab(padding: padding),
        DebugViewTab.PlayerState => PlayerStateTab(padding: padding),
        DebugViewTab.CartridgeState => CartridgeStateTab(padding: padding),
        DebugViewTab.Handoff => HandoffTab(padding: padding),
        DebugViewTab.Genres => GenresHabitsTab(padding: padding),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomPadding = isMobilePlatform
        ? mobileBottomBarPadding(context, extra: 20)
        : 24.0;

    return Scaffold(
      backgroundColor: colors.canvas,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isNarrow = constraints.maxWidth < _narrowBreakpoint;
            if (isNarrow) {
              return _buildNarrowLayout(context, bottomPadding);
            }
            return _buildWideLayout(context, bottomPadding);
          },
        ),
      ),
    );
  }

  Widget _buildWideLayout(BuildContext context, double bottomPadding) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: _railWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 14),
                  child: Text(
                    'Debug',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.3,
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                for (final tab in DebugViewTab.values) ...[
                  _DebugRailItem(
                    tab: tab,
                    selected: _selectedTab == tab,
                    onTap: () => _selectTab(tab),
                  ),
                  const SizedBox(height: 4),
                ],
              ],
            ),
          ),
          const SizedBox(width: 20),
          VerticalDivider(width: 1, thickness: 1, color: colors.borderSubtle),
          const SizedBox(width: 20),
          Expanded(
            child: _buildActiveTab(EdgeInsets.fromLTRB(0, 0, 0, bottomPadding)),
          ),
        ],
      ),
    );
  }

  Widget _buildNarrowLayout(BuildContext context, double bottomPadding) {
    final colors = context.colors;
    final showBack = isMobilePlatform && Navigator.of(context).canPop();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Row(
            children: [
              if (showBack) ...[
                IconButton(
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: () => NavigationHistory.instance.goBack(),
                  tooltip: 'Back',
                ),
                const SizedBox(width: 4),
              ],
              Text(
                'Debug',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                  color: colors.textPrimary,
                ),
              ),
            ],
          ),
        ),
        SizedBox(
          height: 42,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: DebugViewTab.values.length,
            separatorBuilder: (_, _) => const SizedBox(width: 8),
            itemBuilder: (context, index) {
              final tab = DebugViewTab.values[index];
              final selected = tab == _selectedTab;
              final primary = Theme.of(context).colorScheme.primary;
              return ChoiceChip(
                avatar: Icon(
                  tab.icon,
                  size: 16,
                  color: selected ? primary : colors.textSecondary,
                ),
                label: Text(tab.label, style: const TextStyle(fontSize: 12.5)),
                selected: selected,
                onSelected: (_) => _selectTab(tab),
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Divider(height: 1, color: colors.borderSubtle),
        Expanded(
          child: _buildActiveTab(
            EdgeInsets.fromLTRB(16, 14, 16, bottomPadding),
          ),
        ),
      ],
    );
  }
}

class _DebugRailItem extends StatelessWidget {
  final DebugViewTab tab;
  final bool selected;
  final VoidCallback onTap;

  const _DebugRailItem({
    required this.tab,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return Material(
      color: selected ? primary.withValues(alpha: 0.14) : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                tab.icon,
                size: 18,
                color: selected ? primary : colors.textSecondary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tab.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected ? primary : colors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NavigationHistoryTab extends StatelessWidget {
  final EdgeInsetsGeometry padding;

  const _NavigationHistoryTab({required this.padding});

  @override
  Widget build(BuildContext context) {
    final history = NavigationHistory.instance;
    return ValueListenableBuilder<Route<dynamic>?>(
      valueListenable: history.currentRoute,
      builder: (context, route, _) {
        return WispSingleChildScrollView(
          padding: padding,
          child: DebugSectionCard(
            title: 'Navigation History',
            children: [
              DebugKeyValueRow(
                label: 'Current Location',
                value: history.currentLocation ?? 'None',
                copyable: history.currentLocation != null,
              ),
              DebugKeyValueRow(
                label: 'Current Route Name',
                value: history.currentRouteName ?? route?.settings.name ?? 'None',
                copyable: true,
              ),
              DebugMetricGrid(
                minTileWidth: 165,
                maxColumns: 2,
                children: [
                  DebugMetricTile(
                    label: 'Can Go Back',
                    value: formatDebugBool(history.canGoBack),
                  ),
                  DebugMetricTile(
                    label: 'Can Go Forward',
                    value: formatDebugBool(history.canGoForward),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
