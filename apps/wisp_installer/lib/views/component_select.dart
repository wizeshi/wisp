import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/theme.dart';

class ComponentSelectStep extends StatelessWidget {
  const ComponentSelectStep({
    super.key,
    required this.selectedComponents,
    required this.onToggleComponent,
    required this.windowsScope,
    required this.onScopeChanged,
    required this.installDirectory,
    required this.onDirectoryChanged,
    required this.createDesktopShortcut,
    required this.onDesktopShortcutChanged,
    required this.createStartMenuShortcut,
    required this.onStartMenuShortcutChanged,
    required this.detectedPlatform,
    required this.preflight,
  });

  final Map<InstallationComponent, bool> selectedComponents;
  final void Function(InstallationComponent, bool) onToggleComponent;
  final WindowsInstallScope windowsScope;
  final ValueChanged<WindowsInstallScope> onScopeChanged;
  final String installDirectory;
  final ValueChanged<String> onDirectoryChanged;
  final bool createDesktopShortcut;
  final ValueChanged<bool> onDesktopShortcutChanged;
  final bool createStartMenuShortcut;
  final ValueChanged<bool> onStartMenuShortcutChanged;
  final String detectedPlatform;
  final PreflightReport? preflight;

  bool _isSelected(InstallationComponent c) => selectedComponents[c] ?? false;

  bool _isInstalled(InstallationComponent c) =>
      preflight?.isComponentInstalled(c) ?? false;

  Future<void> _pickDirectory(BuildContext context) async {
    final result = await FilePicker.getDirectoryPath(
      dialogTitle: context.l10n.componentsPickFolderTitle,
      initialDirectory: installDirectory.isNotEmpty ? installDirectory : null,
    );
    if (result != null && result.trim().isNotEmpty) {
      onDirectoryChanged(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final isWindows = Platform.isWindows;
    final isLinux = Platform.isLinux;
    final isMacOS = Platform.isMacOS;
    final needsJvm =
        _isSelected(InstallationComponent.NewPipeExtractor) ||
        _isSelected(InstallationComponent.InnerTubeX);

    return Padding(
      padding: const EdgeInsets.fromLTRB(26, 20, 26, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.l10n.componentsTitle,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w700,
              color: colors.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            context.l10n.componentsSubtitle,
            style: TextStyle(fontSize: 12.5, color: colors.textSecondary),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(right: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 10,
                children: [
                  _SectionHeader(title: context.l10n.componentsSectionOptions),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 12,
                      children: [
                        if (isWindows || isMacOS) ...[
                          Text(
                            context.l10n.componentsScopeLabel,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: colors.textPrimary,
                            ),
                          ),
                          Row(
                            children: [
                              Expanded(
                                child: _ScopeOptionTile(
                                  title: context.l10n.componentsScopeCurrentUser,
                                  subtitle: isMacOS
                                      ? context.l10n.componentsScopeCurrentUserSubMac
                                      : context.l10n.componentsScopeCurrentUserSubWin,
                                  selected:
                                      windowsScope ==
                                      WindowsInstallScope.currentUser,
                                  onTap: () => onScopeChanged(
                                    WindowsInstallScope.currentUser,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _ScopeOptionTile(
                                  title: isMacOS
                                      ? context.l10n.componentsScopeAllUsersMac
                                      : context.l10n.componentsScopeAllUsersWin,
                                  subtitle: isMacOS
                                      ? context.l10n.componentsScopeAllUsersSubMac
                                      : context.l10n.componentsScopeAllUsersSubWin,
                                  selected:
                                      windowsScope ==
                                      WindowsInstallScope.allUsers,
                                  onTap: () => onScopeChanged(
                                    WindowsInstallScope.allUsers,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (!isMacOS) ...[
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                context.l10n.componentsLocationLabel,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: colors.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  Expanded(
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.inputFill,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(
                                          color: colors.borderSubtle,
                                        ),
                                      ),
                                      child: Text(
                                        installDirectory,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12.5,
                                          color: colors.textPrimary,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  OutlinedButton(
                                    onPressed: () => _pickDirectory(context),
                                    child: Text(context.l10n.componentsBrowse),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ] else ...[
                          Text(
                            context.l10n.componentsMacLocationLine(
                              installDirectory.isNotEmpty
                                  ? installDirectory
                                  : (windowsScope ==
                                            WindowsInstallScope.allUsers
                                        ? '/Applications'
                                        : '~/Applications'),
                            ),
                            style: TextStyle(
                              fontSize: 12.5,
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                        if (isWindows || isLinux)
                          Wrap(
                            spacing: 16,
                            runSpacing: 6,
                            children: [
                              _InlineCheckbox(
                                label: context.l10n.componentsDesktopShortcut,
                                value: createDesktopShortcut,
                                onChanged: onDesktopShortcutChanged,
                              ),
                              if (isWindows)
                                _InlineCheckbox(
                                  label:
                                      context.l10n.componentsStartMenuShortcut,
                                  value: createStartMenuShortcut,
                                  onChanged: onStartMenuShortcutChanged,
                                ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 2),
                  _SectionHeader(
                    title: context.l10n.componentsSectionEngines,
                    subtitle: context.l10n.componentsSectionEnginesSub,
                  ),
                  _ComponentCard(
                    title: context.l10n.componentsCoreTitle(detectedPlatform),
                    description: context.l10n.componentsCoreDesc,
                    isSelected: true,
                    isLocked: true,
                    badges: [
                      _ComponentBadge(
                        context.l10n.commonRequired,
                        isPrimary: true,
                      ),
                    ],
                    onChanged: (_) {},
                  ),
                  if (isWindows)
                    _ComponentCard(
                      title: 'Microsoft Edge WebView2',
                      description: context.l10n.componentsWebViewDesc,
                      isSelected: true,
                      isLocked: true,
                      badges: [
                        _ComponentBadge(
                          context.l10n.commonRequired,
                          isPrimary: true,
                        ),
                        if (_isInstalled(InstallationComponent.EdgeWebView2))
                          _ComponentBadge(
                            context.l10n.commonAlreadyInstalled,
                            isSuccess: true,
                          ),
                      ],
                      onChanged: (_) {},
                    ),
                  _ComponentCard(
                    title: context.l10n.componentsJvmTitle,
                    description: context.l10n.componentsJvmDesc,
                    isSelected: _isSelected(InstallationComponent.JavaRuntime),
                    isLocked: needsJvm,
                    badges: [
                      if (needsJvm)
                        _ComponentBadge(
                          context.l10n.componentsRequiredByEngine,
                          isPrimary: true,
                        ),
                      if (_isInstalled(InstallationComponent.JavaRuntime))
                        _ComponentBadge(
                          context.l10n.commonAlreadyInstalled,
                          isSuccess: true,
                        ),
                    ],
                    onChanged: (val) => onToggleComponent(
                      InstallationComponent.JavaRuntime,
                      val,
                    ),
                  ),
                  _ComponentCard(
                    title: 'InnerTubeX',
                    description: context.l10n.componentsInnerTubeXDesc,
                    isSelected: _isSelected(InstallationComponent.InnerTubeX),
                    badges: [
                      _ComponentBadge(
                        context.l10n.commonRecommended,
                        isPrimary: true,
                      ),
                      _ComponentBadge(context.l10n.componentsNeedsJvm),
                      if (_isInstalled(InstallationComponent.InnerTubeX))
                        _ComponentBadge(
                          context.l10n.commonAlreadyInstalled,
                          isSuccess: true,
                        ),
                    ],
                    onChanged: (val) => onToggleComponent(
                      InstallationComponent.InnerTubeX,
                      val,
                    ),
                  ),
                  _ComponentCard(
                    title: 'NewPipeExtractor',
                    description: context.l10n.componentsNewPipeDesc,
                    isSelected: _isSelected(
                      InstallationComponent.NewPipeExtractor,
                    ),
                    badges: [
                      _ComponentBadge(context.l10n.componentsNeedsJvm),
                      if (_isInstalled(InstallationComponent.NewPipeExtractor))
                        _ComponentBadge(
                          context.l10n.commonAlreadyInstalled,
                          isSuccess: true,
                        ),
                    ],
                    onChanged: (val) => onToggleComponent(
                      InstallationComponent.NewPipeExtractor,
                      val,
                    ),
                  ),
                  _ComponentCard(
                    title: 'YT-DLP + Node.js',
                    description: context.l10n.componentsYtDlpDesc,
                    isSelected: _isSelected(InstallationComponent.YT_DLP),
                    badges: [
                      _ComponentBadge(context.l10n.componentsSelfUpdating),
                      if (_isInstalled(InstallationComponent.YT_DLP))
                        _ComponentBadge(
                          context.l10n.commonAlreadyInstalled,
                          isSuccess: true,
                        ),
                    ],
                    onChanged: (val) =>
                        onToggleComponent(InstallationComponent.YT_DLP, val),
                  ),
                  const SizedBox(height: 6),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: colors.textMuted,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: TextStyle(fontSize: 12, color: colors.textSecondary),
          ),
        ],
      ],
    );
  }
}

class _ScopeOptionTile extends StatelessWidget {
  const _ScopeOptionTile({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected
                ? primary.withValues(alpha: 0.12)
                : colors.inputFill.withValues(alpha: 0.5),
            borderRadius: BorderRadius.circular(9),
            border: Border.all(
              color: selected ? primary : colors.borderSubtle,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? primary : colors.textMuted,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InlineCheckbox extends StatelessWidget {
  const _InlineCheckbox({
    required this.label,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: Checkbox(
                value: value,
                onChanged: (v) => onChanged(v ?? false),
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              label,
              style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
            ),
          ],
        ),
      ),
    );
  }
}

class _ComponentBadge {
  final String label;
  final bool isPrimary;
  final bool isSuccess;

  const _ComponentBadge(
    this.label, {
    this.isPrimary = false,
    this.isSuccess = false,
  });
}

class _ComponentCard extends StatelessWidget {
  const _ComponentCard({
    required this.title,
    required this.description,
    required this.isSelected,
    required this.onChanged,
    this.isLocked = false,
    this.badges = const [],
  });

  final String title;
  final String description;
  final bool isSelected;
  final ValueChanged<bool> onChanged;
  final bool isLocked;
  final List<_ComponentBadge> badges;

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;
    final primary = Theme.of(context).colorScheme.primary;

    return InkWell(
      borderRadius: BorderRadius.circular(11),
      onTap: isLocked ? null : () => onChanged(!isSelected),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(11),
          border: Border.all(
            color: isSelected && !isLocked
                ? primary.withValues(alpha: 0.45)
                : colors.borderSubtle,
            width: isSelected && !isLocked ? 1.3 : 1,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Checkbox(
                value: isSelected,
                onChanged: isLocked ? null : (v) => onChanged(v ?? false),
                activeColor: isLocked ? colors.textMuted : primary,
                checkColor: Colors.white,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: colors.textPrimary,
                        ),
                      ),
                      for (final badge in badges)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: badge.isSuccess
                                ? colors.success.withValues(alpha: 0.14)
                                : badge.isPrimary
                                ? primary.withValues(alpha: 0.14)
                                : colors.surfaceSubtle,
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: Text(
                            badge.label,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: badge.isSuccess
                                  ? colors.success
                                  : badge.isPrimary
                                  ? primary
                                  : colors.textSecondary,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      fontSize: 12,
                      color: colors.textSecondary,
                      height: 1.35,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
