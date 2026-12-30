import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';

class CartridgeSelectStep extends StatefulWidget {
  const CartridgeSelectStep({
    super.key,
    required this.cartridges,
    required this.installedCartridgeKeys,
    required this.isLoading,
    required this.errorMessage,
    required this.onRetry,
    required this.onToggleCartridge,
    required this.onSelectAll,
    required this.onDeselectAll,
  });

  final List<InstallerCartridgeItem> cartridges;
  final Set<String> installedCartridgeKeys;
  final bool isLoading;
  final String? errorMessage;
  final VoidCallback onRetry;
  final void Function(String uniqueKey, bool selected) onToggleCartridge;
  final VoidCallback onSelectAll;
  final VoidCallback onDeselectAll;

  @override
  State<CartridgeSelectStep> createState() => _CartridgeSelectStepState();
}

class _CartridgeSelectStepState extends State<CartridgeSelectStep> {
  String _selectedFilter = 'all';

  static const _filters = [
    ('all', 'All'),
    ('metadata', 'Metadata'),
    ('audio', 'Audio'),
    ('lyrics', 'Lyrics'),
    ('auth', 'Auth'),
    ('scrobbling', 'Scrobbling'),
    ('handoff', 'Handoff'),
  ];

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final selectedCount = widget.cartridges.where((p) => p.isSelected).length;

    final filtered = _selectedFilter == 'all'
        ? widget.cartridges
        : widget.cartridges
              .where((p) => p.type.toLowerCase() == _selectedFilter)
              .toList();

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.l10n.cartridgesTitle,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.cartridgesSubtitle,
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: colors.warning.withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(
                color: colors.warning.withValues(alpha: 0.35),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.security_rounded,
                  size: 16,
                  color: colors.warning,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.cartridgesTrustBanner,
                    style: TextStyle(
                      fontSize: 11.5,
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (widget.isLoading)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: primary),
                    const SizedBox(height: 14),
                    Text(
                      context.l10n.cartridgesFetching,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else if (widget.cartridges.isEmpty)
            Expanded(
              child: Center(
                child: Container(
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        size: 40,
                        color: colors.textMuted,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.l10n.cartridgesLoadFailed,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        widget.errorMessage ??
                            context.l10n.cartridgesEmptyFallback,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: colors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        onPressed: widget.onRetry,
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: Text(context.l10n.commonRetry),
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            Row(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 6,
                      children: [
                        for (final (key, _) in _filters)
                          ChoiceChip(
                            label: Text(
                              switch (key) {
                                'all' => context.l10n.cartridgesFilterAll,
                                'metadata' =>
                                  context.l10n.cartridgesFilterMetadata,
                                'audio' => context.l10n.cartridgesFilterAudio,
                                'lyrics' => context.l10n.cartridgesFilterLyrics,
                                'auth' => context.l10n.cartridgesFilterAuth,
                                'scrobbling' =>
                                  context.l10n.cartridgesFilterScrobbling,
                                'handoff' =>
                                  context.l10n.cartridgesFilterHandoff,
                                _ => key,
                              },
                            ),
                            selected: _selectedFilter == key,
                            onSelected: (_) =>
                                setState(() => _selectedFilter = key),
                            visualDensity: VisualDensity.compact,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: _selectedFilter == key
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                              color: _selectedFilter == key
                                  ? primary
                                  : colors.textSecondary,
                            ),
                            backgroundColor: colors.surface,
                            selectedColor: primary.withValues(alpha: 0.14),
                            side: BorderSide(
                              color: _selectedFilter == key
                                  ? primary.withValues(alpha: 0.5)
                                  : colors.borderSubtle,
                            ),
                            showCheckmark: false,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  context.l10n.cartridgesSelectedCount(
                    selectedCount,
                    widget.cartridges.length,
                  ),
                  style: TextStyle(
                    fontSize: 11.5,
                    color: colors.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 4),
                TextButton(
                  onPressed: selectedCount == widget.cartridges.length
                      ? widget.onDeselectAll
                      : widget.onSelectAll,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    selectedCount == widget.cartridges.length
                        ? context.l10n.commonDeselectAll
                        : context.l10n.commonSelectAll,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.only(right: 4, bottom: 6),
                itemCount: filtered.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final item = filtered[index];
                  final isAlreadyInstalled = widget.installedCartridgeKeys
                      .contains(item.uniqueKey);
                  final dependents = CartridgeCatalogService.getDependentsOf(
                    widget.cartridges,
                    item,
                  );

                  return _CartridgeCard(
                    item: item,
                    isInstalled: isAlreadyInstalled,
                    activeDependents: dependents,
                    onToggle: (selected) =>
                        widget.onToggleCartridge(item.uniqueKey, selected),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CartridgeCard extends StatelessWidget {
  const _CartridgeCard({
    required this.item,
    required this.isInstalled,
    required this.activeDependents,
    required this.onToggle,
  });

  final InstallerCartridgeItem item;
  final bool isInstalled;
  final List<String> activeDependents;
  final ValueChanged<bool> onToggle;

  Color _typeBadgeColor(InstallerColors colors) {
    return switch (item.type.toLowerCase()) {
      'metadata' => colors.isDark ? Colors.purpleAccent : Colors.purple[700]!,
      'audio' => colors.isDark ? Colors.lightGreenAccent : Colors.green[700]!,
      'lyrics' => colors.isDark ? Colors.cyanAccent : Colors.teal[700]!,
      'auth' => colors.isDark ? Colors.amberAccent : Colors.amber[800]!,
      'scrobbling' => colors.isDark ? Colors.indigoAccent : Colors.indigo[700]!,
      'handoff' => colors.isDark ? Colors.lightBlueAccent : Colors.blue[700]!,
      _ => colors.textSecondary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final badgeColor = _typeBadgeColor(colors);

    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: () => onToggle(!item.isSelected),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: item.isSelected
                ? primary.withValues(alpha: 0.45)
                : colors.borderSubtle,
            width: item.isSelected ? 1.3 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _CartridgeAvatar(item: item),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          item.name,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: badgeColor.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          item.type.toUpperCase(),
                          style: TextStyle(
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                            color: badgeColor,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'v${item.version}',
                        style: TextStyle(
                          color: colors.textMuted,
                          fontSize: 11,
                        ),
                      ),
                      if (isInstalled) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: colors.success.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(4),
                          ),
                          child: Text(
                            context.l10n.commonInstalled,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: colors.success,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    item.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  if (item.capabilities.isNotEmpty ||
                      item.dependencies.isNotEmpty ||
                      activeDependents.isNotEmpty) ...[
                    const SizedBox(height: 7),
                    Wrap(
                      spacing: 5,
                      runSpacing: 4,
                      children: [
                        for (final dep in item.dependencies)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.warning.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              'Requires $dep',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: colors.warning,
                              ),
                            ),
                          ),
                        for (final cap in item.capabilities.take(5))
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cap.contains('word')
                                  ? primary.withValues(alpha: 0.14)
                                  : colors.surfaceSubtle,
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              cap,
                              style: TextStyle(
                                fontSize: 10,
                                color: cap.contains('word')
                                    ? primary
                                    : colors.textSecondary,
                                fontWeight: cap.contains('word')
                                    ? FontWeight.w600
                                    : FontWeight.normal,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 8),
            Checkbox(
              value: item.isSelected,
              onChanged: (v) => onToggle(v ?? false),
              activeColor: primary,
              checkColor: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

class _CartridgeAvatar extends StatelessWidget {
  const _CartridgeAvatar({required this.item});

  final InstallerCartridgeItem item;

  IconData _fallbackIcon() {
    return switch (item.type.toLowerCase()) {
      'lyrics' => Icons.mic_rounded,
      'auth' => Icons.vpn_key_rounded,
      'audio' => Icons.graphic_eq_rounded,
      'scrobbling' => Icons.history_rounded,
      'handoff' => Icons.cast_connected_rounded,
      _ => Icons.album_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final fallback = Icon(_fallbackIcon(), size: 18, color: primary);

    Widget content = fallback;
    final localPath = item.localIconPath;
    final remoteUrl = item.remoteIconUrl;
    final isSvg = (item.iconFile ?? '').toLowerCase().endsWith('.svg');

    if (localPath != null && File(localPath).existsSync()) {
      final file = File(localPath);
      content = isSvg
          ? SvgPicture.file(file, width: 22, height: 22)
          : Image.file(
              file,
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            );
    } else if (remoteUrl != null) {
      content = isSvg
          ? SvgPicture.network(
              remoteUrl,
              width: 22,
              height: 22,
              placeholderBuilder: (_) => fallback,
              errorBuilder: (_, _, _) => fallback,
            )
          : Image.network(
              remoteUrl,
              width: 22,
              height: 22,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) => fallback,
            );
    }

    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: colors.inputFill,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: colors.borderSubtle),
      ),
      alignment: Alignment.center,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: content,
      ),
    );
  }
}
