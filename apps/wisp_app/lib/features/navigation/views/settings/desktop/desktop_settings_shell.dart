// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/navigation/views/settings/settings_category.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/discord/discord_service.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';

import 'desktop_about_section.dart';
import 'desktop_accounts_section.dart';
import 'desktop_appearance_section.dart';
import 'desktop_connections_section.dart';
import 'desktop_developer_section.dart';
import 'desktop_playback_section.dart';
import 'desktop_settings_components.dart';
import 'desktop_storage_section.dart';

/// Desktop two-pane master-detail Settings shell with a transparent in-page
/// category rail, dedicated Marketplace entry, and narrow-width pill fallback.
class DesktopSettingsShell extends StatefulWidget {
  final String? initialSection;
  final VoidCallback? onOpenMarketplace;
  final bool checkForUpdatesOnInit;
  final Future<bool?> Function()? aboutUpdateCheckOverride;

  const DesktopSettingsShell({
    super.key,
    this.initialSection,
    this.onOpenMarketplace,
    this.checkForUpdatesOnInit = true,
    this.aboutUpdateCheckOverride,
  });

  @override
  State<DesktopSettingsShell> createState() => _DesktopSettingsShellState();
}

class _DesktopSettingsShellState extends State<DesktopSettingsShell> {
  static const double _narrowBreakpoint = 720.0;
  static const double _railWidth = 224.0;
  static const double _maxContentWidth = 740.0;
  static const double _maxContainerWidth = 1020.0;

  late SettingsCategory _selectedCategory;

  @override
  void initState() {
    super.initState();
    _selectedCategory =
        SettingsCategory.fromSection(widget.initialSection) ??
        SettingsCategory.accounts;

    if (widget.checkForUpdatesOnInit) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final prefs = context.read<PreferencesProvider>();
        CartridgesRepositoryService.instance.checkForUpdates(
          preferences: prefs,
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant DesktopSettingsShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialSection != oldWidget.initialSection) {
      final mapped = SettingsCategory.fromSection(widget.initialSection);
      if (mapped != null) {
        setState(() => _selectedCategory = mapped);
      }
    }
  }

  void _selectCategory(SettingsCategory category) {
    if (_selectedCategory == category) return;
    setState(() => _selectedCategory = category);
  }

  void _openMarketplace() {
    if (widget.onOpenMarketplace != null) {
      widget.onOpenMarketplace!();
    } else {
      AppNavigation.instance.openMarketplace();
    }
  }

  List<SettingsCategory> _visibleCategories(bool debugModeEnabled) {
    return SettingsCategory.values
        .where((c) => debugModeEnabled || c != SettingsCategory.developer)
        .toList(growable: false);
  }

  Widget _buildActiveSection(SettingsCategory category) {
    return KeyedSubtree(
      key: ValueKey(category),
      child: switch (category) {
        SettingsCategory.accounts => DesktopAccountsSection(
          onOpenMarketplace: _openMarketplace,
        ),
        SettingsCategory.appearance => const DesktopAppearanceSection(),
        SettingsCategory.playback => const DesktopPlaybackSection(),
        SettingsCategory.connections => const DesktopConnectionsSection(),
        SettingsCategory.storage => const DesktopStorageSection(),
        SettingsCategory.developer => const DesktopDeveloperSection(),
        SettingsCategory.about => DesktopAboutSection(
          checkForUpdatesOverride: widget.aboutUpdateCheckOverride,
        ),
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final debugModeEnabled = context.select<PreferencesProvider, bool>(
      (prefs) => prefs.debugModeEnabled,
    );
    final categories = _visibleCategories(debugModeEnabled);
    final effectiveCategory =
        (!debugModeEnabled && _selectedCategory == SettingsCategory.developer)
        ? SettingsCategory.accounts
        : _selectedCategory;

    if (effectiveCategory != _selectedCategory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _selectedCategory != effectiveCategory) {
          setState(() => _selectedCategory = effectiveCategory);
        }
      });
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _narrowBreakpoint) {
          return _buildNarrowLayout(context, categories, effectiveCategory);
        }
        return _buildWideLayout(context, categories, effectiveCategory);
      },
    );
  }

  Widget _buildWideLayout(
    BuildContext context,
    List<SettingsCategory> categories,
    SettingsCategory selectedCategory,
  ) {
    final colors = context.colors;

    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _maxContainerWidth),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: _railWidth,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(left: 12, bottom: 14),
                      child: Text(
                        context.l10n.settingsTitle,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    Expanded(
                      child: WispSingleChildScrollView(
                        padding: const EdgeInsets.only(bottom: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final category in categories)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: _DesktopSettingsRailItem(
                                  icon: category.icon,
                                  label: category.localizedTitle(context.l10n),
                                  isSelected: category == selectedCategory,
                                  statusDot: _buildCategoryDot(
                                    context,
                                    category,
                                  ),
                                  onTap: () => _selectCategory(category),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Divider(
                                height: 1,
                                thickness: 1,
                                indent: 10,
                                endIndent: 10,
                                color: colors.borderSubtle,
                              ),
                            ),
                            _buildMarketplaceRailItem(context),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 32),
              Expanded(
                child: WispSingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 40),
                  child: Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        maxWidth: _maxContentWidth,
                      ),
                      child: _buildActiveSection(selectedCategory),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNarrowLayout(
    BuildContext context,
    List<SettingsCategory> categories,
    SettingsCategory selectedCategory,
  ) {
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Text(
            context.l10n.settingsTitle,
            style: TextStyle(
              color: colors.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
            ),
          ),
        ),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Row(
            children: [
              for (final category in categories)
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _NarrowCategoryPill(
                    icon: category.icon,
                    label: category.localizedTitle(context.l10n),
                    isSelected: category == selectedCategory,
                    statusDot: _buildCategoryDot(context, category),
                    onTap: () => _selectCategory(category),
                  ),
                ),
              _buildNarrowMarketplacePill(context),
            ],
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        Expanded(
          child: WispSingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
            child: _buildActiveSection(selectedCategory),
          ),
        ),
      ],
    );
  }

  Widget? _buildCategoryDot(BuildContext context, SettingsCategory category) {
    final colors = context.colors;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return switch (category) {
      SettingsCategory.playback => ListenableBuilder(
        listenable: YouTubeEnginesService.instance,
        builder: (context, _) {
          final hasUpdates =
              YouTubeEnginesService.instance.updatesAvailableCount > 0;
          if (!hasUpdates) return const SizedBox.shrink();
          return _RailStatusDot(color: amber);
        },
      ),
      SettingsCategory.connections => _buildDiscordExpiredDot(context, amber),
      SettingsCategory.storage => ListenableBuilder(
        listenable: AudioCacheManager.instance,
        builder: (context, _) {
          final dotColor = switch (AudioCacheManager.instance.storageStatus) {
            StorageStatus.fullPaused => Colors.redAccent,
            StorageStatus.warning => amber,
            StorageStatus.normal => null,
          };
          if (dotColor == null) return const SizedBox.shrink();
          return _RailStatusDot(color: dotColor);
        },
      ),
      _ => null,
    };
  }

  Widget? _buildDiscordExpiredDot(BuildContext context, Color amber) {
    return Builder(
      builder: (dotContext) {
        try {
          final showDot = dotContext.select<DiscordService, bool>(
            (d) => !d.isLinked && d.sessionExpired,
          );
          if (!showDot) return const SizedBox.shrink();
          return _RailStatusDot(color: amber);
        } on ProviderNotFoundException {
          return const SizedBox.shrink();
        }
      },
    );
  }

  Widget _buildMarketplaceRailItem(BuildContext context) {
    final colors = context.colors;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return ValueListenableBuilder<int>(
      valueListenable:
          CartridgesRepositoryService.instance.updatesAvailableCount,
      builder: (context, updateCount, _) {
        final hasUpdates = updateCount > 0;
        return _DesktopSettingsRailItem(
          icon: hasUpdates
              ? Icons.system_update_alt_rounded
              : Icons.storefront_outlined,
          iconColor: hasUpdates ? amber : null,
          label: context.l10n.marketplaceTitle,
          isSelected: false,
          trailing: hasUpdates
              ? DesktopSettingsStatusBadge(
                  label: '$updateCount',
                  color: amber,
                )
              : Icon(
                  Icons.arrow_outward_rounded,
                  size: 15,
                  color: colors.textMuted,
                ),
          onTap: _openMarketplace,
        );
      },
    );
  }

  Widget _buildNarrowMarketplacePill(BuildContext context) {
    final colors = context.colors;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return ValueListenableBuilder<int>(
      valueListenable:
          CartridgesRepositoryService.instance.updatesAvailableCount,
      builder: (context, updateCount, _) {
        final hasUpdates = updateCount > 0;
        return _NarrowCategoryPill(
          icon: hasUpdates
              ? Icons.system_update_alt_rounded
              : Icons.storefront_outlined,
          iconColor: hasUpdates ? amber : null,
          label: hasUpdates
              ? context.l10n.marketplaceWithUpdates(updateCount)
              : context.l10n.marketplaceTitle,
          isSelected: false,
          trailingIcon: Icons.arrow_outward_rounded,
          onTap: _openMarketplace,
        );
      },
    );
  }
}

class _DesktopSettingsRailItem extends StatefulWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final bool isSelected;
  final Widget? statusDot;
  final Widget? trailing;
  final VoidCallback onTap;

  const _DesktopSettingsRailItem({
    required this.icon,
    this.iconColor,
    required this.label,
    required this.isSelected,
    this.statusDot,
    this.trailing,
    required this.onTap,
  });

  @override
  State<_DesktopSettingsRailItem> createState() =>
      _DesktopSettingsRailItemState();
}

class _DesktopSettingsRailItemState extends State<_DesktopSettingsRailItem> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final isSelected = widget.isSelected;
    final radius = BorderRadius.circular(context.tokens.isOriginal ? 12 : 8);

    final bgColor = isSelected
        ? primary.withValues(alpha: colors.isDark ? 0.16 : 0.11)
        : (_hovered ? colors.hoverOverlay : Colors.transparent);
    final fgColor = isSelected
        ? (colors.isDark ? colors.textPrimary : primary)
        : (_hovered ? colors.textPrimary : colors.textSecondary);
    final effectiveIconColor =
        widget.iconColor ?? (isSelected ? primary : fgColor);

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(color: bgColor, borderRadius: radius),
          child: Row(
            children: [
              Icon(widget.icon, size: 18, color: effectiveIconColor),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: fgColor,
                    fontSize: 13.5,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  ),
                ),
              ),
              if (widget.statusDot != null) ...[
                const SizedBox(width: 6),
                widget.statusDot!,
              ],
              if (widget.trailing != null) ...[
                const SizedBox(width: 6),
                widget.trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _NarrowCategoryPill extends StatelessWidget {
  final IconData icon;
  final Color? iconColor;
  final String label;
  final bool isSelected;
  final Widget? statusDot;
  final IconData? trailingIcon;
  final VoidCallback onTap;

  const _NarrowCategoryPill({
    required this.icon,
    this.iconColor,
    required this.label,
    required this.isSelected,
    this.statusDot,
    this.trailingIcon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final fgColor = isSelected ? primary : colors.textSecondary;

    return Material(
      color: isSelected
          ? primary.withValues(alpha: colors.isDark ? 0.16 : 0.11)
          : colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(
          color: isSelected
              ? primary.withValues(alpha: 0.45)
              : colors.borderSubtle,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        mouseCursor: SystemMouseCursors.click,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: iconColor ?? fgColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: isSelected ? colors.textPrimary : colors.textSecondary,
                  fontSize: 12.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (statusDot != null) ...[
                const SizedBox(width: 6),
                statusDot!,
              ],
              if (trailingIcon != null) ...[
                const SizedBox(width: 4),
                Icon(trailingIcon, size: 13, color: colors.textMuted),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RailStatusDot extends StatelessWidget {
  final Color color;

  const _RailStatusDot({required this.color});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
