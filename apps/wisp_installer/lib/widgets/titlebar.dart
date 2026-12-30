import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';

class InstallerTitleBar extends StatelessWidget {
  const InstallerTitleBar({
    super.key,
    required this.onCloseRequested,
    this.subtitle,
  });

  final VoidCallback onCloseRequested;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final isMacOS = Platform.isMacOS;

    return Container(
      height: 38,
      decoration: BoxDecoration(
        color: colors.chrome,
        border: Border(
          bottom: BorderSide(color: colors.borderSubtle),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) async {
                try {
                  await windowManager.startDragging();
                } catch (_) {}
              },
              child: Padding(
                padding: EdgeInsets.only(left: isMacOS ? 76 : 14, right: 12),
                child: Row(
                  children: [
                    Image.asset(
                      WispIcons.logo,
                      width: 16,
                      height: 16,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.music_note_rounded,
                        size: 16,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      context.l10n.appTitle,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 1.5,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surfaceSubtle,
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: colors.borderSubtle),
                        ),
                        child: Text(
                          subtitle!,
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
          if (!isMacOS) _buildWindowControlButtons(context, colors),
        ],
      ),
    );
  }

  Widget _buildWindowControlButtons(
    BuildContext context,
    InstallerColors colors,
  ) {
    return Row(
      children: [
        _WindowControlButton(
          icon: Icons.remove_rounded,
          tooltip: context.l10n.commonMinimize,
          iconColor: colors.textSecondary,
          hoverBackground: colors.hoverOverlay,
          onPressed: () async {
            try {
              await windowManager.minimize();
            } catch (_) {}
          },
        ),
        _WindowControlButton(
          icon: Icons.close_rounded,
          tooltip: context.l10n.commonClose,
          iconColor: colors.textSecondary,
          hoverIconColor: Colors.white,
          hoverBackground: colors.danger,
          onPressed: onCloseRequested,
        ),
      ],
    );
  }
}

class _WindowControlButton extends StatefulWidget {
  const _WindowControlButton({
    required this.icon,
    required this.tooltip,
    required this.iconColor,
    required this.hoverBackground,
    required this.onPressed,
    this.hoverIconColor,
  });

  final IconData icon;
  final String tooltip;
  final Color iconColor;
  final Color? hoverIconColor;
  final Color hoverBackground;
  final VoidCallback onPressed;

  @override
  State<_WindowControlButton> createState() => _WindowControlButtonState();
}

class _WindowControlButtonState extends State<_WindowControlButton> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Tooltip(
        message: widget.tooltip,
        waitDuration: const Duration(milliseconds: 500),
        child: GestureDetector(
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: 42,
            height: 38,
            color: _hovered ? widget.hoverBackground : Colors.transparent,
            alignment: Alignment.center,
            child: Icon(
              widget.icon,
              size: 16,
              color: _hovered
                  ? (widget.hoverIconColor ?? widget.iconColor)
                  : widget.iconColor,
            ),
          ),
        ),
      ),
    );
  }
}
