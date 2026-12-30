// Copyright © 2026 wizeshi

library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/data/sources/youtube/youtube_metadata.dart';
import 'package:wisp/features/navigation/views/settings/mobile/mobile_settings_components.dart';
import 'package:wisp/features/settings/services/youtube_engines_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';
import 'package:wisp_shared/wisp_shared.dart';

class YouTubeEnginesView extends StatefulWidget {
  final YouTubeEnginesService? service;
  final bool autoRefresh;
  final bool? forceMobileLayout;

  const YouTubeEnginesView({
    super.key,
    this.service,
    this.autoRefresh = true,
    this.forceMobileLayout,
  });

  @override
  State<YouTubeEnginesView> createState() => _YouTubeEnginesViewState();
}

class _YouTubeEnginesViewState extends State<YouTubeEnginesView> {
  late final YouTubeEnginesService _service =
      widget.service ?? YouTubeEnginesService.instance;

  @override
  void initState() {
    super.initState();
    if (widget.autoRefresh) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _service.refreshAll();
        }
      });
    }
  }

  void _invalidatePrefetch() {
    try {
      context.read<WispAudioHandler>().invalidatePrefetchedSources();
    } catch (_) {}
  }

  YouTubeMetadataCartridge? _readYouTubeMetadata() {
    try {
      return context.read<YouTubeMetadataCartridge>();
    } catch (_) {
      return null;
    }
  }

  Future<void> _handleCheckAll() async {
    await _service.checkAllForUpdates(force: true);
    if (!mounted) return;
    final updates = _service.updatesAvailableCount;
    if (updates > 0) {
      context.showInfoAlert(context.l10n.ytEnginesUpdatesCountAlert(updates));
    } else {
      context.showSuccessAlert(context.l10n.ytEnginesAllUpToDateAlert);
    }
  }

  Future<void> _handleInstallOrUpdate(YouTubeEngineSnapshot snapshot) async {
    try {
      await _service.installOrUpdateEngine(
        snapshot.engine,
        youtubeMetadata: _readYouTubeMetadata(),
      );
      if (!mounted) return;
      context.showSuccessAlert(
        context.l10n.ytEnginesUpdatedSuccess(snapshot.displayName),
      );
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(
        context.l10n.ytEnginesUpdateFailed(snapshot.displayName, '$e'),
      );
    }
  }

  Future<void> _handleManualInstall(YouTubeEngineSnapshot snapshot) async {
    final isJar = snapshot.engine == YouTubeEngine.InnerTubeX ||
        snapshot.engine == YouTubeEngine.NewPipeExtractor;
    final allowedExtensions = isJar
        ? const ['jar']
        : (Platform.isWindows ? const ['exe'] : null);

    final picked = await FilePicker.pickFile(
      dialogTitle: isJar
          ? context.l10n.ytEnginesSelectJarTitle(snapshot.displayName)
          : context.l10n.ytEnginesSelectYtDlpTitle,
      type: allowedExtensions != null ? FileType.custom : FileType.any,
      allowedExtensions: allowedExtensions,
    );

    if (picked == null) return;
    final filePath = picked.path;
    if (filePath == null || filePath.isEmpty || !mounted) return;

    final file = File(filePath);
    if (snapshot.status != YouTubeEngineHealthStatus.missing &&
        snapshot.status != YouTubeEngineHealthStatus.missingRuntime) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          final colors = ctx.colors;
          return AlertDialog(
            backgroundColor: colors.surfaceElevated,
            title: Text(
              ctx.l10n.ytEnginesReplaceTitle(snapshot.displayName),
              style: TextStyle(color: colors.textPrimary),
            ),
            content: Text(
              ctx.l10n.ytEnginesReplaceBody(snapshot.displayName, filePath),
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            actions: [
              GenericTextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(
                  ctx.l10n.commonCancel,
                  style: TextStyle(color: colors.textSecondary),
                ),
              ),
              GenericElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(ctx.l10n.ytEnginesReplace),
              ),
            ],
          );
        },
      );
      if (confirmed != true || !mounted) return;
    }

    try {
      await _service.manualInstallEngine(
        snapshot.engine,
        file,
        youtubeMetadata: _readYouTubeMetadata(),
      );
      if (!mounted) return;
      context.showSuccessAlert(
        context.l10n.ytEnginesManualInstalled(snapshot.displayName),
      );
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(
        context.l10n.ytEnginesManualInstallFailed(snapshot.displayName, '$e'),
      );
    }
  }

  Future<void> _handleRestart(YouTubeEngineSnapshot snapshot) async {
    try {
      await _service.restartDaemon(
        snapshot.engine,
        youtubeMetadata: _readYouTubeMetadata(),
      );
      if (!mounted) return;
      context.showSuccessAlert(
        context.l10n.ytEnginesDaemonRestarted(snapshot.displayName),
      );
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(
        context.l10n.ytEnginesRestartFailed(snapshot.displayName, '$e'),
      );
    }
  }

  Future<void> _handleTest(YouTubeEngineSnapshot snapshot) async {
    await _service.testEngine(snapshot.engine);
    if (!mounted) return;
    final updated = _service.snapshotFor(snapshot.engine);
    if (updated.lastTestSucceeded) {
      context.showSuccessAlert(
        '${snapshot.displayName}: ${updated.lastTestResult}',
      );
    } else if (updated.lastTestResult != null) {
      context.showErrorAlert(
        '${snapshot.displayName}: ${updated.lastTestResult}',
      );
    }
  }

  Future<void> _handleRepairJava() async {
    try {
      await _service.installOrRepairJava(
        youtubeMetadata: _readYouTubeMetadata(),
      );
      if (!mounted) return;
      context.showSuccessAlert(context.l10n.ytEnginesJavaRepaired);
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(context.l10n.ytEnginesJavaRepairFailed('$e'));
    }
  }

  Future<void> _handleRepairNode() async {
    try {
      await _service.installOrRepairNode();
      if (!mounted) return;
      context.showSuccessAlert(context.l10n.ytEnginesNodeRepaired);
    } catch (e) {
      if (!mounted) return;
      context.showErrorAlert(context.l10n.ytEnginesNodeRepairFailed('$e'));
    }
  }

  Future<void> _copyPath(String path) async {
    await Clipboard.setData(ClipboardData(text: path));
    if (!mounted) return;
    context.showInfoAlert(context.l10n.ytEnginesPathCopied);
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isMobileLayout =
        widget.forceMobileLayout ?? (isMobilePlatform || context.isCompactWidth);

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(context.l10n.ytEnginesTitle),
        actions: [
          if (isMobileLayout)
            ListenableBuilder(
              listenable: _service,
              builder: (context, _) {
                final hasCheckable = YouTubeEngine.values.any(
                  (e) =>
                      YouTubeCartridge.isEngineSupportedOnCurrentPlatform(e) &&
                      _service.snapshotFor(e).canCheckUpdates,
                );
                if (!hasCheckable) return const SizedBox.shrink();
                return GenericIconButton(
                  tooltip: context.l10n.ytEnginesCheckAllTooltip,
                  onPressed:
                      _service.isCheckingAllUpdates ? null : _handleCheckAll,
                  icon: _service.isCheckingAllUpdates
                      ? const WispSpinner(size: 18, strokeWidth: 2)
                      : const Icon(Icons.system_update_alt_rounded),
                );
              },
            ),
          ListenableBuilder(
            listenable: _service,
            builder: (context, _) => GenericIconButton(
              tooltip: context.l10n.ytEnginesRefreshTooltip,
              onPressed: _service.isRefreshing ? null : _service.refreshAll,
              icon: _service.isRefreshing
                  ? const WispSpinner(size: 18, strokeWidth: 2)
                  : const Icon(Icons.refresh_rounded),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Selector<PreferencesProvider, (List<String>, List<String>)>(
        selector: (_, prefs) => (
          prefs.youtubeEngineOrder,
          prefs.disabledYouTubeEngines,
        ),
        builder: (context, _, _) {
          final prefs = context.read<PreferencesProvider>();
          final allOrdered = YouTubeCartridge.resolveEngineOrder(
            prefs.youtubeEngineOrder,
            prefs.disabledYouTubeEngines,
            filterDisabled: false,
          );
          final supportedEngines = allOrdered
              .where(YouTubeCartridge.isEngineSupportedOnCurrentPlatform)
              .toList();
          final unsupportedEngines = allOrdered
              .where(
                (e) => !YouTubeCartridge.isEngineSupportedOnCurrentPlatform(e),
              )
              .toList();

          final hasCustomConfig = prefs.youtubeEngineOrder.isNotEmpty ||
              prefs.disabledYouTubeEngines.isNotEmpty;
          final enabledCount = supportedEngines
              .where((e) => prefs.isYouTubeEngineEnabled(e.name))
              .length;

          if (isMobileLayout) {
            return _buildMobileBody(
              context,
              prefs: prefs,
              supportedEngines: supportedEngines,
              unsupportedEngines: unsupportedEngines,
              hasCustomConfig: hasCustomConfig,
              enabledCount: enabledCount,
            );
          }

          return WispSingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              24,
              8,
              24,
              MediaQuery.paddingOf(context).bottom + 24,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ListenableBuilder(
                  listenable: _service,
                  builder: (context, _) {
                    final checkableCount = supportedEngines
                        .where((e) => _service.snapshotFor(e).canCheckUpdates)
                        .length;
                    return _buildHeaderActions(
                      context,
                      hasCustomConfig: hasCustomConfig,
                      hasCheckable: checkableCount > 0,
                      prefs: prefs,
                    );
                  },
                ),
                const SizedBox(height: 14),
                _buildSectionLabel(
                  context,
                  context.l10n.ytEnginesPrioritySection,
                ),
                const SizedBox(height: 4),
                Text(
                  context.l10n.ytEnginesPriorityDescription,
                  style: TextStyle(
                    color: colors.textSecondary,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 8),
                ReorderableListView.builder(
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  buildDefaultDragHandles: false,
                  itemCount: supportedEngines.length,
                  onReorderItem: (oldIndex, newIndex) {
                    final nextSupported =
                        List<YouTubeEngine>.from(supportedEngines);
                    final moved = nextSupported.removeAt(oldIndex);
                    nextSupported.insert(newIndex, moved);
                    final nextFull = [
                      ...nextSupported,
                      ...unsupportedEngines,
                    ].map((e) => e.name).toList();
                    prefs.setYouTubeEngineOrder(nextFull);
                    _invalidatePrefetch();
                  },
                  itemBuilder: (context, index) {
                    final engine = supportedEngines[index];
                    final enabled = prefs.isYouTubeEngineEnabled(engine.name);
                    return _EngineSnapshotBuilder(
                      key: ValueKey('yt_engine_${engine.name}'),
                      service: _service,
                      engine: engine,
                      builder: (context, snapshot) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _buildEngineCard(
                          context,
                          index: index,
                          snapshot: snapshot,
                          enabled: enabled,
                          onToggle: (nextValue) {
                            if (!nextValue && enabled && enabledCount <= 1) {
                              context.showWarningAlert(
                                context.l10n.ytEnginesAtLeastOneWarning,
                              );
                              return;
                            }
                            prefs.setYouTubeEngineEnabled(
                              engine.name,
                              nextValue,
                            );
                            _invalidatePrefetch();
                          },
                        ),
                      ),
                    );
                  },
                ),
                if (isDesktopPlatform) ...[
                  const SizedBox(height: 14),
                  _buildSectionLabel(
                    context,
                    context.l10n.ytEnginesSharedRuntimes,
                  ),
                  const SizedBox(height: 8),
                  ListenableBuilder(
                    listenable: _service,
                    builder: (context, _) => _buildSharedRuntimesCard(context),
                  ),
                ],
                if (unsupportedEngines.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  _buildUnsupportedSection(context, unsupportedEngines),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildMobileBody(
    BuildContext context, {
    required PreferencesProvider prefs,
    required List<YouTubeEngine> supportedEngines,
    required List<YouTubeEngine> unsupportedEngines,
    required bool hasCustomConfig,
    required int enabledCount,
  }) {
    final colors = context.colors;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

    return WispSingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        0,
        4,
        0,
        MediaQuery.paddingOf(context).bottom + 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListenableBuilder(
            listenable: _service,
            builder: (context, _) {
              final updates = supportedEngines
                  .map(_service.snapshotFor)
                  .where((s) => s.hasUpdate && s.canUpdate)
                  .toList();
              if (updates.isEmpty) return const SizedBox.shrink();
              return Material(
                color: amber.withValues(alpha: 0.12),
                child: InkWell(
                  onTap: updates.length == 1
                      ? () {
                          final target = updates.first.engine;
                          final idx = supportedEngines.indexOf(target);
                          if (idx >= 0) {
                            _showMobileEngineSheet(context, target, idx);
                          }
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.arrow_circle_up_rounded,
                          size: 18,
                          color: amber,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            updates.length == 1
                                ? context.l10n.ytEnginesSingleUpdateAvailable(
                                    updates.first.displayName,
                                  )
                                : context.l10n.ytEnginesUpdatesCountAlert(
                                    updates.length,
                                  ),
                            style: TextStyle(
                              color: colors.isDark
                                  ? Colors.amber[200]
                                  : Colors.amber[900],
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                        if (updates.length == 1)
                          Text(
                            context.l10n.ytEnginesView,
                            style: TextStyle(
                              color: amber,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: MobileSettingsSectionHeader(
                  context.l10n.ytEnginesPrioritySectionMobile,
                ),
              ),
              if (hasCustomConfig)
                Padding(
                  padding: const EdgeInsets.only(right: 12, bottom: 2),
                  child: GenericTextButton(
                    onPressed: () {
                      prefs.resetYouTubeEngineOrder();
                      _invalidatePrefetch();
                    },
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    visualDensity: VisualDensity.compact,
                    child: Text(context.l10n.ytEnginesReset),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              context.l10n.ytEnginesMobileHint,
              style: TextStyle(color: colors.textSecondary, fontSize: 12),
            ),
          ),
          ReorderableListView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            proxyDecorator: (child, index, animation) {
              return Material(
                color: colors.surfaceElevated,
                elevation: 4,
                child: child,
              );
            },
            itemCount: supportedEngines.length,
            onReorderItem: (oldIndex, newIndex) {
              final nextSupported =
                  List<YouTubeEngine>.from(supportedEngines);
              final moved = nextSupported.removeAt(oldIndex);
              nextSupported.insert(newIndex, moved);
              final nextFull = [
                ...nextSupported,
                ...unsupportedEngines,
              ].map((e) => e.name).toList();
              prefs.setYouTubeEngineOrder(nextFull);
              _invalidatePrefetch();
            },
            itemBuilder: (context, index) {
              final engine = supportedEngines[index];
              final enabled = prefs.isYouTubeEngineEnabled(engine.name);
              final showDivider = index < supportedEngines.length - 1;
              return _EngineSnapshotBuilder(
                key: ValueKey('yt_engine_${engine.name}'),
                service: _service,
                engine: engine,
                builder: (context, snapshot) => Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildMobileEngineRow(
                      context,
                      index: index,
                      snapshot: snapshot,
                      enabled: enabled,
                      onTap: () =>
                          _showMobileEngineSheet(context, engine, index),
                      onToggle: (nextValue) {
                        if (!nextValue && enabled && enabledCount <= 1) {
                          context.showWarningAlert(
                            context.l10n.ytEnginesAtLeastOneWarning,
                          );
                          return;
                        }
                        prefs.setYouTubeEngineEnabled(engine.name, nextValue);
                        _invalidatePrefetch();
                      },
                    ),
                    if (showDivider)
                      Divider(
                        height: 1,
                        thickness: 1,
                        indent: 46,
                        endIndent: 20,
                        color: colors.borderSubtle,
                      ),
                  ],
                ),
              );
            },
          ),
          if (isDesktopPlatform) ...[
            const MobileSettingsDivider(),
            MobileSettingsSectionHeader(
              context.l10n.ytEnginesSharedRuntimesMobile,
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
              child: ListenableBuilder(
                listenable: _service,
                builder: (context, _) => _buildSharedRuntimesCard(context),
              ),
            ),
          ],
          if (unsupportedEngines.isNotEmpty) ...[
            const MobileSettingsDivider(),
            MobileSettingsSectionHeader(
              context.l10n.ytEnginesUnavailableSection,
            ),
            ...unsupportedEngines.map((engine) {
              final snapshot = _service.snapshotFor(engine);
              return Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      snapshot.displayName,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      snapshot.unsupportedReason ??
                          context.l10n.ytEnginesNotSupported,
                      style: TextStyle(
                        color: colors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildMobileEngineRow(
    BuildContext context, {
    required int index,
    required YouTubeEngineSnapshot snapshot,
    required bool enabled,
    required VoidCallback onTap,
    required ValueChanged<bool> onToggle,
  }) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final green = colors.isDark ? Colors.greenAccent : Colors.green.shade700;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;
    final red = colors.isDark ? Colors.redAccent : Colors.red.shade700;
    final statusStyle = _statusBadgeStyle(context, snapshot);

    final installed = snapshot.installedVersion?.trim();
    final latest = snapshot.updateResult?.latestVersion?.trim();
    final hasUpdateResult =
        snapshot.updateResult != null && !snapshot.updateResult!.hasError;

    final IconData statusIcon;
    final Color statusColor;
    final String summaryLine;
    if (snapshot.hasUpdate) {
      statusIcon = Icons.arrow_circle_up_rounded;
      statusColor = amber;
      if (installed != null &&
          installed.isNotEmpty &&
          latest != null &&
          latest.isNotEmpty) {
        summaryLine = '$installed → $latest';
      } else {
        summaryLine = latest != null && latest.isNotEmpty
            ? context.l10n.ytEnginesUpdateColon(latest)
            : context.l10n.settingsUpdateAvailable;
      }
    } else if (hasUpdateResult) {
      statusIcon = Icons.check_circle_rounded;
      statusColor = green;
      summaryLine = context.l10n.ytEnginesUpToDateBullet(
        '${installed?.isNotEmpty == true ? installed : latest}',
      );
    } else if (snapshot.status == YouTubeEngineHealthStatus.missing ||
        snapshot.status == YouTubeEngineHealthStatus.error) {
      statusIcon = Icons.error_outline_rounded;
      statusColor = red;
      summaryLine = statusStyle.label;
    } else if (snapshot.status == YouTubeEngineHealthStatus.missingRuntime) {
      statusIcon = Icons.warning_amber_rounded;
      statusColor = amber;
      summaryLine = statusStyle.label;
    } else {
      statusIcon = Icons.check_circle_outline_rounded;
      statusColor = statusStyle.color;
      summaryLine = installed != null && installed.isNotEmpty
          ? '$installed • ${statusStyle.label}'
          : statusStyle.label;
    }

    return Opacity(
      opacity: enabled ? 1.0 : 0.65,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      color: colors.textMuted,
                      size: 20,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (index == 0)
                            Container(
                              margin: const EdgeInsets.only(right: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 5,
                                vertical: 1,
                              ),
                              decoration: BoxDecoration(
                                color: primary.withValues(alpha: 0.18),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                '#1',
                                style: TextStyle(
                                  color: primary,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: Text(
                                '#${index + 1}',
                                style: TextStyle(
                                  color: colors.textMuted,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Text(
                              snapshot.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: colors.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Icon(statusIcon, size: 13, color: statusColor),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              summaryLine,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: statusColor,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (snapshot.progress != null) ...[
                        const SizedBox(height: 6),
                        _buildProgressIndicator(context, snapshot.progress!),
                      ] else if (snapshot.lastTestResult != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          context.l10n.ytEnginesTestPrefix(
                            snapshot.lastTestResult!,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: snapshot.lastTestSucceeded ? green : red,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GenericSwitch(
                  value: enabled,
                  onChanged: onToggle,
                  activeThumbColor: primary,
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  color: colors.textMuted,
                  size: 20,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showMobileEngineSheet(
    BuildContext context,
    YouTubeEngine engine,
    int index,
  ) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: true,
      enableDrag: true,
      backgroundColor: context.colors.surfaceElevated,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: _service,
            builder: (ctx, _) {
              final snapshot = _service.snapshotFor(engine);
              final colors = ctx.colors;
              final primary = Theme.of(ctx).colorScheme.primary;
              final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;
              final green =
                  colors.isDark ? Colors.greenAccent : Colors.green.shade700;
              final red =
                  colors.isDark ? Colors.redAccent : Colors.red.shade700;
              final statusStyle = _statusBadgeStyle(ctx, snapshot);
              final versionBadge = _buildVersionBadge(ctx, snapshot);
              final isMissing =
                  snapshot.status == YouTubeEngineHealthStatus.missing ||
                  snapshot.status == YouTubeEngineHealthStatus.missingRuntime;

              final detailChips = <String>[
                if (snapshot.source != null && snapshot.source!.isNotEmpty)
                  ctx.l10n.ytEnginesSourcePrefix(
                    _formatSource(ctx, snapshot.source!),
                  ),
                if (snapshot.fileSizeBytes != null &&
                    snapshot.fileSizeBytes! > 0)
                  _formatBytes(snapshot.fileSizeBytes!),
                if (snapshot.secondaryDetail != null &&
                    snapshot.secondaryDetail!.isNotEmpty)
                  snapshot.secondaryDetail!,
              ];

              return SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  10,
                  20,
                  MediaQuery.viewInsetsOf(ctx).bottom + 20,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 38,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Container(
                          margin: const EdgeInsets.only(right: 8),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: (index == 0 ? primary : colors.surfaceSubtle)
                                .withValues(alpha: index == 0 ? 0.18 : 1.0),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            index == 0 ? '#1 Primary' : '#${index + 1}',
                            style: TextStyle(
                              color: index == 0 ? primary : colors.textMuted,
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            snapshot.displayName,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _buildPill(
                          label: statusStyle.label,
                          color: statusStyle.color,
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      snapshot.subtitle,
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                    if (versionBadge != null || detailChips.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ?versionBadge,
                          ...detailChips.map(
                            (chip) => Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: colors.surfaceSubtle,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                chip,
                                style: TextStyle(
                                  color: colors.textSecondary,
                                  fontSize: 11,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (snapshot.lastTestResult != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        ctx.l10n.ytEnginesTestPrefix(snapshot.lastTestResult!),
                        style: TextStyle(
                          color: snapshot.lastTestSucceeded ? green : red,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    if (snapshot.lastError != null &&
                        snapshot.lastError!.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        snapshot.lastError!,
                        style: TextStyle(color: red, fontSize: 12),
                      ),
                    ],
                    if (snapshot.progress != null) ...[
                      const SizedBox(height: 12),
                      _buildProgressIndicator(ctx, snapshot.progress!),
                    ],
                    const SizedBox(height: 16),
                    if (snapshot.hasUpdate && snapshot.canUpdate) ...[
                      GenericButton.tonalIcon(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _handleInstallOrUpdate(snapshot),
                        icon: const Icon(
                          Icons.system_update_alt_rounded,
                          size: 16,
                        ),
                        label: Text(
                          snapshot.updateResult?.latestVersion != null
                              ? ctx.l10n.ytEnginesUpdateTo(
                                  snapshot.updateResult!.latestVersion!,
                                )
                              : ctx.l10n.marketplaceUpdate,
                        ),
                        backgroundColor: amber.withValues(alpha: 0.2),
                        foregroundColor:
                            colors.isDark ? Colors.amber : Colors.amber[900]!,
                      ),
                      const SizedBox(height: 10),
                    ],
                    GenericButton.filled(
                      onPressed:
                          snapshot.isBusy ? null : () => _handleTest(snapshot),
                      child: Text(
                        snapshot.busyAction == 'testing'
                            ? ctx.l10n.ytEnginesTesting
                            : ctx.l10n.ytEnginesTestEngine,
                      ),
                    ),
                    if (snapshot.canCheckUpdates) ...[
                      const SizedBox(height: 10),
                      GenericOutlinedButton(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _service.checkForUpdate(
                                  snapshot.engine,
                                  force: true,
                                ),
                        child: Text(
                          snapshot.busyAction == 'checking'
                              ? ctx.l10n.ytEnginesChecking
                              : ctx.l10n.ytEnginesCheckForUpdate,
                        ),
                      ),
                    ],
                    if (isMissing &&
                        (snapshot.canInstallOrRepair ||
                            snapshot.canUpdate)) ...[
                      const SizedBox(height: 10),
                      GenericOutlinedButton(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _handleInstallOrUpdate(snapshot),
                        child: Text(ctx.l10n.marketplaceInstall),
                      ),
                    ] else if (snapshot.canInstallOrRepair &&
                        !snapshot.hasUpdate) ...[
                      const SizedBox(height: 10),
                      GenericOutlinedButton(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _handleInstallOrUpdate(snapshot),
                        child: Text(ctx.l10n.ytEnginesReinstall),
                      ),
                    ],
                    if (snapshot.canManualInstall) ...[
                      const SizedBox(height: 10),
                      GenericOutlinedButton(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _handleManualInstall(snapshot),
                        child: Text(ctx.l10n.ytEnginesManualInstall),
                      ),
                    ],
                    if (snapshot.canRestartDaemon &&
                        snapshot.status ==
                            YouTubeEngineHealthStatus.running) ...[
                      const SizedBox(height: 10),
                      GenericOutlinedButton(
                        onPressed: snapshot.isBusy
                            ? null
                            : () => _handleRestart(snapshot),
                        child: Text(
                          snapshot.busyAction == 'restarting'
                              ? ctx.l10n.ytEnginesRestarting
                              : ctx.l10n.ytEnginesRestartDaemon,
                        ),
                      ),
                    ],
                    if (snapshot.installPath != null &&
                        snapshot.installPath!.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      GenericButton.outlinedIcon(
                        onPressed: () => _copyPath(snapshot.installPath!),
                        icon: const Icon(Icons.copy_rounded, size: 15),
                        label: Text(ctx.l10n.ytEnginesCopyPath),
                        tooltip: snapshot.installPath!,
                      ),
                    ],
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildHeaderActions(
    BuildContext context, {
    required bool hasCustomConfig,
    required bool hasCheckable,
    required PreferencesProvider prefs,
  }) {
    final colors = context.colors;
    final updates = _service.updatesAvailableCount;
    final summary = _service.buildSummaryLabel(prefs);
    final isWide = !isMobilePlatform && !context.isCompactWidth;

    final infoColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          summary,
          style: TextStyle(
            color: colors.textPrimary,
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          updates > 0
              ? context.l10n.ytEnginesHeaderUpdatesSubtitle(updates)
              : context.l10n.ytEnginesHeaderIdleSubtitle,
          style: TextStyle(color: colors.textSecondary, fontSize: 12),
        ),
      ],
    );

    final actionButtons = <Widget>[
      if (hasCustomConfig)
        GenericOutlinedButton(
          onPressed: () {
            prefs.resetYouTubeEngineOrder();
            _invalidatePrefetch();
          },
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Text(context.l10n.ytEnginesResetDefaultOrder),
        ),
      if (hasCheckable)
        GenericButton.tonalIcon(
          onPressed: _service.isCheckingAllUpdates ? null : _handleCheckAll,
          icon: _service.isCheckingAllUpdates
              ? const WispSpinner(size: 14, strokeWidth: 2)
              : const Icon(Icons.system_update_alt_rounded, size: 16),
          label: Text(
            _service.isCheckingAllUpdates
                ? context.l10n.ytEnginesChecking
                : context.l10n.ytEnginesCheckAllUpdates,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        ),
    ];

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: isWide
          ? Row(
              children: [
                Expanded(child: infoColumn),
                if (actionButtons.isNotEmpty) ...[
                  const SizedBox(width: 16),
                  Wrap(
                    alignment: WrapAlignment.end,
                    spacing: 8,
                    runSpacing: 8,
                    children: actionButtons,
                  ),
                ],
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                infoColumn,
                if (actionButtons.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: actionButtons,
                  ),
                ],
              ],
            ),
    );
  }

  Widget _buildSectionLabel(BuildContext context, String text) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 11,
        fontWeight: FontWeight.bold,
        color: context.colors.textMuted,
        letterSpacing: 1.5,
      ),
    );
  }

  Widget _buildEngineCard(
    BuildContext context, {
    required int index,
    required YouTubeEngineSnapshot snapshot,
    required bool enabled,
    required ValueChanged<bool> onToggle,
  }) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final statusStyle = _statusBadgeStyle(context, snapshot);
    final isMissing = snapshot.status == YouTubeEngineHealthStatus.missing ||
        snapshot.status == YouTubeEngineHealthStatus.missingRuntime;
    const compactBtnPadding =
        EdgeInsets.symmetric(horizontal: 12, vertical: 6);

    final versionBadge = _buildVersionBadge(context, snapshot);
    final detailChips = <String>[
      if (snapshot.source != null && snapshot.source!.isNotEmpty)
        context.l10n.ytEnginesSourcePrefix(
          _formatSource(context, snapshot.source!),
        ),
      if (snapshot.fileSizeBytes != null && snapshot.fileSizeBytes! > 0)
        _formatBytes(snapshot.fileSizeBytes!),
      if (snapshot.secondaryDetail != null &&
          snapshot.secondaryDetail!.isNotEmpty)
        snapshot.secondaryDetail!,
    ];

    return Opacity(
      opacity: enabled ? 1.0 : 0.72,
      child: Container(
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: snapshot.hasUpdate
                ? (colors.isDark ? Colors.amber : Colors.amber[800]!)
                    .withValues(alpha: 0.6)
                : colors.borderSubtle,
            width: snapshot.hasUpdate ? 1.2 : 1,
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 10, top: 2),
                    child: Icon(
                      Icons.drag_indicator_rounded,
                      color: colors.textMuted,
                      size: 20,
                    ),
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: (index == 0 ? primary : colors.surfaceSubtle)
                                  .withValues(alpha: index == 0 ? 0.18 : 1.0),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              index == 0
                                  ? context.l10n.ytEnginesPrimaryBadge
                                  : '#${index + 1}',
                              style: TextStyle(
                                color: index == 0 ? primary : colors.textMuted,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            snapshot.displayName,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          _buildPill(
                            label: statusStyle.label,
                            color: statusStyle.color,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        snapshot.subtitle,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                GenericSwitch(
                  value: enabled,
                  onChanged: onToggle,
                  activeThumbColor: primary,
                ),
              ],
            ),
            if (versionBadge != null || detailChips.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ?versionBadge,
                  ...detailChips.map(
                    (chip) => Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: colors.surfaceSubtle,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        chip,
                        style: TextStyle(
                          color: colors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
            if (snapshot.lastTestResult != null) ...[
              const SizedBox(height: 6),
              Text(
                context.l10n.ytEnginesTestPrefix(snapshot.lastTestResult!),
                style: TextStyle(
                  color: snapshot.lastTestSucceeded
                      ? (colors.isDark
                          ? Colors.greenAccent
                          : Colors.green.shade700)
                      : (colors.isDark ? Colors.redAccent : Colors.red.shade700),
                  fontSize: 12,
                ),
              ),
            ],
            if (snapshot.lastError != null && snapshot.lastError!.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                snapshot.lastError!,
                style: TextStyle(
                  color: colors.isDark ? Colors.redAccent : Colors.red.shade700,
                  fontSize: 12,
                ),
              ),
            ],
            if (snapshot.progress != null) ...[
              const SizedBox(height: 8),
              _buildProgressIndicator(context, snapshot.progress!),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (snapshot.hasUpdate && snapshot.canUpdate)
                  GenericButton.tonalIcon(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _handleInstallOrUpdate(snapshot),
                    icon: const Icon(Icons.system_update_alt_rounded, size: 15),
                    label: Text(
                      snapshot.updateResult?.latestVersion != null
                          ? context.l10n.ytEnginesUpdateTo(
                              snapshot.updateResult!.latestVersion!,
                            )
                          : context.l10n.marketplaceUpdate,
                    ),
                    backgroundColor: (colors.isDark
                            ? Colors.amber
                            : Colors.amber[800]!)
                        .withValues(alpha: 0.2),
                    foregroundColor:
                        colors.isDark ? Colors.amber : Colors.amber[900]!,
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                  ),
                if (snapshot.canCheckUpdates)
                  GenericOutlinedButton(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _service.checkForUpdate(
                              snapshot.engine,
                              force: true,
                            ),
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                    child: Text(
                      snapshot.busyAction == 'checking'
                          ? context.l10n.ytEnginesChecking
                          : context.l10n.ytEnginesCheckUpdate,
                    ),
                  ),
                if (isMissing && (snapshot.canInstallOrRepair || snapshot.canUpdate))
                  GenericElevatedButton(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _handleInstallOrUpdate(snapshot),
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                    child: Text(context.l10n.marketplaceInstall),
                  )
                else if (snapshot.canInstallOrRepair && !snapshot.hasUpdate)
                  GenericOutlinedButton(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _handleInstallOrUpdate(snapshot),
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                    child: Text(context.l10n.ytEnginesReinstall),
                  ),
                if (snapshot.canManualInstall)
                  GenericOutlinedButton(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _handleManualInstall(snapshot),
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                    child: Text(context.l10n.ytEnginesManualInstall),
                  ),
                if (snapshot.canRestartDaemon &&
                    snapshot.status == YouTubeEngineHealthStatus.running)
                  GenericOutlinedButton(
                    onPressed: snapshot.isBusy
                        ? null
                        : () => _handleRestart(snapshot),
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                    child: Text(
                      snapshot.busyAction == 'restarting'
                          ? context.l10n.ytEnginesRestarting
                          : context.l10n.ytEnginesRestart,
                    ),
                  ),
                if (snapshot.installPath != null &&
                    snapshot.installPath!.isNotEmpty)
                  GenericButton.outlinedIcon(
                    onPressed: () => _copyPath(snapshot.installPath!),
                    icon: const Icon(Icons.copy_rounded, size: 14),
                    label: Text(context.l10n.ytEnginesCopyPath),
                    tooltip: snapshot.installPath!,
                    padding: compactBtnPadding,
                    visualDensity: VisualDensity.compact,
                  ),
                GenericButton.filled(
                  onPressed: snapshot.isBusy ? null : () => _handleTest(snapshot),
                  padding: compactBtnPadding,
                  visualDensity: VisualDensity.compact,
                  child: Text(
                    snapshot.busyAction == 'testing'
                        ? context.l10n.ytEnginesTesting
                        : context.l10n.ytEnginesTest,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget? _buildVersionBadge(
    BuildContext context,
    YouTubeEngineSnapshot snapshot,
  ) {
    final update = snapshot.updateResult;
    final hasUpdateResult = update != null && !update.hasError;
    final installed = snapshot.installedVersion?.trim();
    final latest = update?.latestVersion?.trim();

    if ((installed == null || installed.isEmpty) && !hasUpdateResult) {
      return null;
    }

    final colors = context.colors;
    final green = colors.isDark ? Colors.greenAccent : Colors.green.shade700;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;

    final Color bgColor;
    final Color borderColor;
    final Color fgColor;
    final IconData icon;
    final String label;

    if (snapshot.hasUpdate) {
      bgColor = amber.withValues(alpha: 0.16);
      borderColor = amber.withValues(alpha: 0.5);
      fgColor = amber;
      icon = Icons.arrow_circle_up_rounded;
      if (installed != null &&
          installed.isNotEmpty &&
          latest != null &&
          latest.isNotEmpty) {
        label = '$installed → $latest';
      } else if (latest != null && latest.isNotEmpty) {
        label = context.l10n.ytEnginesLatestColon(latest);
      } else {
        label = context.l10n.settingsUpdateAvailable;
      }
    } else if (hasUpdateResult) {
      bgColor = green.withValues(alpha: 0.16);
      borderColor = green.withValues(alpha: 0.5);
      fgColor = green;
      icon = Icons.check_circle_rounded;
      if (installed != null &&
          installed.isNotEmpty &&
          latest != null &&
          latest.isNotEmpty &&
          installed != latest) {
        label = context.l10n.ytEnginesInstalledWithLatest(installed, latest);
      } else {
        label = context.l10n.ytEnginesUpToDateBullet(
          '${installed?.isNotEmpty == true ? installed : latest}',
        );
      }
    } else {
      bgColor = colors.surfaceSubtle;
      borderColor = colors.borderSubtle;
      fgColor = colors.textSecondary;
      icon = Icons.tag_rounded;
      label = installed!;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fgColor),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: fgColor,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSharedRuntimesCard(BuildContext context) {
    final colors = context.colors;
    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        children: [
          _buildRuntimeRow(
            context,
            runtime: _service.javaRuntime,
            onRepair: _handleRepairJava,
          ),
          Divider(height: 16, color: colors.borderSubtle),
          _buildRuntimeRow(
            context,
            runtime: _service.nodeRuntime,
            onRepair: _handleRepairNode,
          ),
        ],
      ),
    );
  }

  Widget _buildRuntimeRow(
    BuildContext context, {
    required SharedRuntimeSnapshot runtime,
    required VoidCallback onRepair,
  }) {
    final colors = context.colors;
    final statusColor = runtime.installed
        ? (colors.isDark ? Colors.greenAccent : Colors.green.shade700)
        : (colors.isDark ? Colors.redAccent : Colors.red.shade700);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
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
                        runtime.name,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      _buildPill(
                        label: runtime.isBusy
                            ? context.l10n.ytEnginesWorking
                            : runtime.installed
                                ? (runtime.version ??
                                    context.l10n.marketplaceFilterInstalled)
                                : context.l10n.ytEnginesMissing,
                        color: runtime.isBusy
                            ? Theme.of(context).colorScheme.primary
                            : statusColor,
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    runtime.usedBy,
                    style: TextStyle(color: colors.textSecondary, fontSize: 12),
                  ),
                  if (runtime.lastError != null &&
                      runtime.lastError!.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      runtime.lastError!,
                      style: TextStyle(
                        color: colors.isDark
                            ? Colors.redAccent
                            : Colors.red.shade700,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (runtime.path != null && runtime.path!.isNotEmpty) ...[
              const SizedBox(width: 8),
              GenericIconButton(
                tooltip: context.l10n.ytEnginesCopyPathTooltip(runtime.path!),
                onPressed: () => _copyPath(runtime.path!),
                icon: Icon(
                  Icons.copy_rounded,
                  size: 16,
                  color: colors.textMuted,
                ),
              ),
            ],
            const SizedBox(width: 8),
            GenericOutlinedButton(
              onPressed: runtime.isBusy ? null : onRepair,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              visualDensity: VisualDensity.compact,
              child: Text(
                runtime.installed
                    ? context.l10n.ytEnginesRepair
                    : context.l10n.marketplaceInstall,
              ),
            ),
          ],
        ),
        if (runtime.progress != null) ...[
          const SizedBox(height: 8),
          _buildProgressIndicator(context, runtime.progress!),
        ],
      ],
    );
  }

  Widget _buildUnsupportedSection(
    BuildContext context,
    List<YouTubeEngine> engines,
  ) {
    final colors = context.colors;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: colors.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        title: Text(
          context.l10n.ytEnginesUnavailableSectionCount(engines.length),
          style: TextStyle(
            color: colors.textSecondary,
            fontSize: 13,
            fontWeight: FontWeight.w500,
          ),
        ),
        iconColor: colors.textMuted,
        collapsedIconColor: colors.textMuted,
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        children: engines.map((engine) {
          final snapshot = _service.snapshotFor(engine);
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(
              snapshot.displayName,
              style: TextStyle(color: colors.textSecondary, fontSize: 13),
            ),
            subtitle: Text(
              snapshot.unsupportedReason ?? context.l10n.ytEnginesNotSupported,
              style: TextStyle(color: colors.textMuted, fontSize: 12),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildProgressIndicator(
    BuildContext context,
    EngineInstallProgress progress,
  ) {
    final colors = context.colors;
    final hasBytes = progress.totalBytes != null &&
        progress.totalBytes! > 1 &&
        progress.bytesReceived != null;
    final fraction = hasBytes
        ? (progress.bytesReceived! / progress.totalBytes!).clamp(0.0, 1.0)
        : null;
    final bytesText = hasBytes
        ? '${_formatBytes(progress.bytesReceived!)} / ${_formatBytes(progress.totalBytes!)}'
        : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                progress.stage,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textSecondary, fontSize: 11),
              ),
            ),
            if (bytesText != null) ...[
              const SizedBox(width: 8),
              Text(
                bytesText,
                style: TextStyle(color: colors.textMuted, fontSize: 11),
              ),
            ],
          ],
        ),
        const SizedBox(height: 6),
        RepaintBoundary(child: LinearProgressIndicator(value: fraction)),
      ],
    );
  }

  Widget _buildPill({required String label, required Color color}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  String _formatSource(BuildContext context, String source) {
    final l10n = context.l10n;
    return switch (source.toLowerCase()) {
      'github' => 'GitHub',
      'manual' => l10n.ytEnginesSourceManual,
      'bundled' => l10n.ytEnginesSourceBundled,
      'managed' => l10n.ytEnginesSourceManaged,
      _ => source,
    };
  }

  ({String label, Color color}) _statusBadgeStyle(
    BuildContext context,
    YouTubeEngineSnapshot snapshot,
  ) {
    final colors = context.colors;
    final l10n = context.l10n;
    final primary = Theme.of(context).colorScheme.primary;
    final green = colors.isDark ? Colors.greenAccent : Colors.green.shade700;
    final amber = colors.isDark ? Colors.amber : Colors.amber[800]!;
    final red = colors.isDark ? Colors.redAccent : Colors.red.shade700;

    if (snapshot.busyAction == 'installing') {
      return (label: l10n.marketplaceInstalling, color: primary);
    }
    if (snapshot.busyAction == 'updating' || snapshot.busyAction == 'manual') {
      return (label: l10n.marketplaceUpdating, color: primary);
    }
    if (snapshot.busyAction == 'checking') {
      return (label: l10n.ytEnginesChecking, color: primary);
    }
    if (snapshot.hasUpdate) {
      return (label: l10n.ytEnginesStatusUpdateAvailable, color: amber);
    }

    return switch (snapshot.status) {
      YouTubeEngineHealthStatus.running => (
        label: l10n.ytEnginesStatusRunning,
        color: green,
      ),
      YouTubeEngineHealthStatus.ready => (
        label: l10n.ytEnginesStatusReady,
        color: green,
      ),
      YouTubeEngineHealthStatus.installedIdle => (
        label: l10n.marketplaceFilterInstalled,
        color: green,
      ),
      YouTubeEngineHealthStatus.missing => (
        label: l10n.ytEnginesMissing,
        color: red,
      ),
      YouTubeEngineHealthStatus.missingRuntime => (
        label: l10n.ytEnginesStatusRuntimeMissing,
        color: amber,
      ),
      YouTubeEngineHealthStatus.error => (
        label: l10n.ytEnginesStatusError,
        color: red,
      ),
      YouTubeEngineHealthStatus.installing => (
        label: l10n.marketplaceInstalling,
        color: primary,
      ),
      YouTubeEngineHealthStatus.updating => (
        label: l10n.marketplaceUpdating,
        color: primary,
      ),
      YouTubeEngineHealthStatus.checking => (
        label: l10n.ytEnginesChecking,
        color: primary,
      ),
      YouTubeEngineHealthStatus.unsupported => (
        label: l10n.ytEnginesStatusUnavailable,
        color: colors.textMuted,
      ),
      YouTubeEngineHealthStatus.unknown => (
        label: l10n.ytEnginesChecking,
        color: colors.textMuted,
      ),
    };
  }
}

class _EngineSnapshotBuilder extends StatefulWidget {
  final YouTubeEnginesService service;
  final YouTubeEngine engine;
  final Widget Function(
    BuildContext context,
    YouTubeEngineSnapshot snapshot,
  )
  builder;

  const _EngineSnapshotBuilder({
    super.key,
    required this.service,
    required this.engine,
    required this.builder,
  });

  @override
  State<_EngineSnapshotBuilder> createState() => _EngineSnapshotBuilderState();
}

class _EngineSnapshotBuilderState extends State<_EngineSnapshotBuilder> {
  late YouTubeEngineSnapshot _snapshot;
  late Object _signature;

  Object _sigOf(YouTubeEngineSnapshot s) => (
    s.status,
    s.installedVersion,
    s.updateResult?.latestVersion,
    s.hasUpdate,
    s.canUpdate,
    s.canCheckUpdates,
    s.lastError,
    s.lastTestResult,
    s.lastTestSucceeded,
    s.busyAction,
    s.progress?.stage,
    s.progress?.bytesReceived,
    s.progress?.totalBytes,
  );

  @override
  void initState() {
    super.initState();
    _snapshot = widget.service.snapshotFor(widget.engine);
    _signature = _sigOf(_snapshot);
    widget.service.addListener(_onServiceChanged);
  }

  @override
  void didUpdateWidget(covariant _EngineSnapshotBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.service != widget.service) {
      oldWidget.service.removeListener(_onServiceChanged);
      widget.service.addListener(_onServiceChanged);
    }
    if (oldWidget.service != widget.service ||
        oldWidget.engine != widget.engine) {
      _snapshot = widget.service.snapshotFor(widget.engine);
      _signature = _sigOf(_snapshot);
    }
  }

  @override
  void dispose() {
    widget.service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    final next = widget.service.snapshotFor(widget.engine);
    final nextSig = _sigOf(next);
    if (nextSig != _signature) {
      setState(() {
        _snapshot = next;
        _signature = nextSig;
      });
    }
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _snapshot);
}
