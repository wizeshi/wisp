import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:wisp_assets/wisp_assets.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/utils/theme.dart';

class WelcomeStep extends StatelessWidget {
  const WelcomeStep({
    super.key,
    required this.preflight,
    required this.isPreflightLoading,
    required this.onExpressInstall,
    required this.onCustomInstall,
    required this.onUpdateInstall,
    required this.onModifyInstall,
    required this.onUninstall,
    required this.onViewLicense,
  });

  final PreflightReport? preflight;
  final bool isPreflightLoading;
  final VoidCallback onExpressInstall;
  final VoidCallback onCustomInstall;
  final VoidCallback onUpdateInstall;
  final VoidCallback onModifyInstall;
  final VoidCallback onUninstall;
  final VoidCallback onViewLicense;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final existing = preflight?.existingInstallation;
    final isRunning = preflight?.isWispRunning ?? false;

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 22, 28, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  gradient: RadialGradient(
                    colors: [
                      primary.withValues(alpha: 0.28),
                      primary.withValues(alpha: 0.08),
                    ],
                  ),
                  border: Border.all(
                    color: primary.withValues(alpha: 0.38),
                    width: 1.5,
                  ),
                ),
                padding: const EdgeInsets.all(10),
                child: Image.asset(
                  WispIcons.logo,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => Icon(
                    Icons.music_note_rounded,
                    color: primary,
                    size: 28,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      existing != null
                          ? 'Manage your wisp installation'
                          : 'Welcome to wisp Setup',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: colors.textPrimary,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      existing != null
                          ? 'Detected wisp ${existing.version ?? ''} at ${existing.installDirectory}'
                          : 'The open, fast & unified music player. Choose how you want to set it up.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (isRunning) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: colors.warning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: colors.warning.withValues(alpha: 0.35),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    size: 18,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'wisp is currently running. Setup will close it automatically before making changes.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 18),
          if (isPreflightLoading)
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: primary),
                    const SizedBox(height: 14),
                    Text(
                      'Checking system environment...',
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    if (existing == null) ...[
                      _ActionCard(
                        icon: Icons.bolt_rounded,
                        title: 'Express Install',
                        badge: 'Recommended',
                        description:
                            'Installs wisp for your user account with all YouTube streaming engines (JVM, NewPipe, InnerTubeX, YT-DLP) and official cartridges.',
                        highlight: true,
                        onTap: onExpressInstall,
                      ),
                      _ActionCard(
                        icon: Icons.tune_rounded,
                        title: 'Custom Setup',
                        description:
                            Platform.isMacOS
                                ? 'Choose Applications folder scope, streaming engines, and modular cartridges.'
                                : 'Choose install location, per-user or system-wide scope, shortcuts, streaming engines, and modular cartridges.',
                        onTap: onCustomInstall,
                      ),
                    ] else ...[
                      _ActionCard(
                        icon: Icons.system_update_alt_rounded,
                        title: 'Update / Reinstall wisp',
                        badge: 'Recommended',
                        description:
                            'Updates wisp to ${WispInfo.version} in place while keeping your existing settings, accounts, and data intact.',
                        highlight: true,
                        onTap: onUpdateInstall,
                      ),
                      _ActionCard(
                        icon: Icons.tune_rounded,
                        title: 'Modify or Repair Components',
                        description:
                            'Change install options, add or repair YouTube engines, or choose which modular cartridges to install.',
                        onTap: onModifyInstall,
                      ),
                      _ActionCard(
                        icon: Icons.delete_outline_rounded,
                        title: 'Uninstall wisp',
                        description:
                            Platform.isMacOS
                                ? 'Removes wisp from Applications, with an option to either keep or clean up user data and runtimes.'
                                : 'Removes wisp and OS shortcuts, with an option to either keep or clean up user data and runtimes.',
                        isDestructive: true,
                        onTap: onUninstall,
                      ),
                    ],
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                'Licensed under GNU GPLv3',
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
              const SizedBox(width: 6),
              Text(
                '·',
                style: TextStyle(fontSize: 12, color: colors.textMuted),
              ),
              TextButton(
                onPressed: onViewLicense,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text(
                  'View License',
                  style: TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ActionCard extends StatefulWidget {
  const _ActionCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.onTap,
    this.badge,
    this.highlight = false,
    this.isDestructive = false,
  });

  final IconData icon;
  final String title;
  final String description;
  final VoidCallback onTap;
  final String? badge;
  final bool highlight;
  final bool isDestructive;

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;
    final accent = widget.isDestructive ? colors.danger : primary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: _hovered ? colors.surfaceElevated : colors.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.highlight
                  ? accent.withValues(alpha: _hovered ? 0.85 : 0.5)
                  : _hovered
                  ? colors.border
                  : colors.borderSubtle,
              width: widget.highlight ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, color: accent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          widget.title,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        if (widget.badge != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: primary.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(5),
                            ),
                            child: Text(
                              widget.badge!,
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                color: primary,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      widget.description,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: colors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Icon(
                Icons.arrow_forward_ios_rounded,
                size: 15,
                color: _hovered ? accent : colors.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
