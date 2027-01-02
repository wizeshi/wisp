// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';

/// Shared capability-aware cartridge picker.
///
/// Always renders [SizedBox.shrink] when fewer than two eligible cartridges
/// are enabled so single-cartridge setups stay uncluttered.
class CartridgeSelector extends StatelessWidget {
  final List<MetadataCartridge> cartridges;
  final String selectedId;
  final ValueChanged<String> onChanged;
  final bool compact;
  final bool showLabel;
  final String? tooltip;

  const CartridgeSelector({
    super.key,
    required this.cartridges,
    required this.selectedId,
    required this.onChanged,
    this.compact = false,
    this.showLabel = false,
    this.tooltip,
  });

  @override
  Widget build(BuildContext context) {
    if (cartridges.length <= 1) {
      return const SizedBox.shrink();
    }

    final colors = context.colors;
    final style = context.appStyle;
    final radius = switch (style) {
      AppStyle.Original => 999.0,
      AppStyle.AppleMusic => compact ? 8.0 : 10.0,
      AppStyle.Spotify => 8.0,
    };
    final fallbackIcon = switch (style) {
      AppStyle.AppleMusic => CupertinoIcons.music_note,
      AppStyle.Original => Icons.music_note_rounded,
      AppStyle.Spotify => Icons.music_note,
    };

    final normalizedSelected = selectedId.toLowerCase();
    final effectiveId = cartridges.any(
      (c) => c.cartridgeId.toLowerCase() == normalizedSelected,
    )
        ? normalizedSelected
        : cartridges.first.cartridgeId.toLowerCase();
    final iconSize = compact ? 15.0 : 18.0;
    final itemTextStyle = TextStyle(
      color: colors.textPrimary,
      fontSize: compact ? 12 : 13,
      fontWeight: FontWeight.w500,
    );
    final textDirection = Directionality.of(context);
    var maxLabelWidth = 0.0;
    for (final c in cartridges) {
      final painter = TextPainter(
        text: TextSpan(text: c.displayName, style: itemTextStyle),
        maxLines: 1,
        textDirection: textDirection,
      )..layout();
      if (painter.width > maxLabelWidth) {
        maxLabelWidth = painter.width;
      }
      painter.dispose();
    }
    final menuWidth = (maxLabelWidth + iconSize + 6 + 44).clamp(168.0, 280.0);

    Widget buildEntry(MetadataCartridge cartridge, {required bool includeLabel}) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          CartridgeIcon(
            cartridgeId: cartridge.cartridgeId.toLowerCase(),
            type: 'metadata',
            size: iconSize,
            fallbackIcon: fallbackIcon,
          ),
          if (includeLabel) ...[
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                cartridge.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: itemTextStyle,
              ),
            ),
          ],
        ],
      );
    }

    final dropdown = Container(
      height: compact ? 28 : 36,
      padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 8),
      decoration: BoxDecoration(
        color: colors.surfaceElevated,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: effectiveId,
          isDense: true,
          menuWidth: menuWidth,
          dropdownColor: colors.surfaceElevated,
          iconEnabledColor: colors.textSecondary,
          iconSize: compact ? 16 : 20,
          alignment: AlignmentDirectional.center,
          selectedItemBuilder: (_) => cartridges
              .map(
                (c) => Center(
                  child: buildEntry(c, includeLabel: showLabel),
                ),
              )
              .toList(growable: false),
          items: cartridges
              .map(
                (c) => DropdownMenuItem<String>(
                  value: c.cartridgeId.toLowerCase(),
                  child: buildEntry(c, includeLabel: true),
                ),
              )
              .toList(growable: false),
          onChanged: (value) {
            if (value == null || value == effectiveId) return;
            onChanged(value);
          },
        ),
      ),
    );

    if (tooltip != null && tooltip!.isNotEmpty) {
      return Tooltip(message: tooltip!, child: dropdown);
    }
    return dropdown;
  }
}
