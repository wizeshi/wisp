import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:window_manager/window_manager.dart';
import 'package:wisp_installer/installation/install_controller.dart';
import 'package:wisp_installer/installation/models/install_config.dart';
import 'package:wisp_installer/installation/models/install_status.dart';
import 'package:wisp_installer/installation/models/preflight_state.dart';
import 'package:wisp_installer/installation/services/preflight_service.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/installation/services/windows_integration_service.dart';
import 'package:wisp_installer/l10n/l10n.dart';
import 'package:wisp_installer/utils/logger.dart';
import 'package:wisp_installer/utils/theme.dart';
import 'package:wisp_installer/views/component_select.dart';
import 'package:wisp_installer/views/install_complete.dart';
import 'package:wisp_installer/views/installation_progress.dart';
import 'package:wisp_installer/views/cartridge_select.dart';
import 'package:wisp_installer/views/uninstall_options.dart';
import 'package:wisp_installer/views/welcome.dart';
import 'package:wisp_installer/widgets/license_dialog.dart';
import 'package:wisp_installer/widgets/step_sidebar.dart';
import 'package:wisp_installer/widgets/titlebar.dart';

enum WizardStep {
  welcome,
  components,
  cartridges,
  uninstallOptions,
  installing,
  complete,
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    this.initialElevatedOptions,
    this.initialPreflight,
    this.preflightLoader,
    this.catalogLoader,
  });

  final InstallOptions? initialElevatedOptions;
  final PreflightReport? initialPreflight;
  final Future<PreflightReport> Function()? preflightLoader;
  final Future<CartridgeCatalogResult> Function()? catalogLoader;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> with WindowListener {
  final InstallController _installController = InstallController();
  final PreflightService _preflightService = PreflightService();
  final CartridgeCatalogService _catalogService = CartridgeCatalogService();

  WizardStep _currentStep = WizardStep.welcome;
  InstallerMode _mode = InstallerMode.express;
  WindowsInstallScope _windowsScope = WindowsInstallScope.currentUser;
  String _installDirectory = '';
  bool _createDesktopShortcut = true;
  bool _createStartMenuShortcut = true;
  bool _removeUserDataOnUninstall = false;

  Map<InstallationComponent, bool> _selectedComponents = {
    InstallationComponent.Core: true,
    InstallationComponent.EdgeWebView2: true,
    InstallationComponent.JavaRuntime: true,
    InstallationComponent.NewPipeExtractor: true,
    InstallationComponent.InnerTubeX: true,
    InstallationComponent.YT_DLP: true,
  };

  PreflightReport? _preflight;
  bool _isPreflightLoading = true;

  List<InstallerCartridgeItem> _cartridges = [];
  bool _isCatalogLoading = true;
  String? _catalogError;
  static const MethodChannel _lifecycleChannel = MethodChannel(
    'dev.wizeshi.wisp_installer/lifecycle',
  );
  bool _isConfirmingClose = false;

  @override
  void initState() {
    super.initState();
    _initWindowListener();
    if (Platform.isMacOS) {
      _lifecycleChannel.setMethodCallHandler((call) async {
        if (call.method == 'shouldTerminate') {
          if (_installController.status == InstallStatus.running) {
            unawaited(_handleCloseRequested());
            return false;
          }
          return true;
        }
        return null;
      });
    }
    _installController.addListener(_handleInstallStateChanged);
    _initialize();
  }

  void _initWindowListener() {
    try {
      windowManager.addListener(this);
      windowManager.setPreventClose(true);
    } catch (_) {}
  }

  @override
  void dispose() {
    try {
      windowManager.removeListener(this);
    } catch (_) {}
    _installController.removeListener(_handleInstallStateChanged);
    _installController.dispose();
    super.dispose();
  }

  @override
  void onWindowClose() {
    _handleCloseRequested();
  }

  Future<void> _initialize() async {
    final elevated = widget.initialElevatedOptions;
    if (elevated != null) {
      _mode = elevated.mode;
      _windowsScope = elevated.windowsScope;
      _installDirectory = elevated.installDirectory;
      _createDesktopShortcut = elevated.createDesktopShortcut;
      _createStartMenuShortcut = elevated.createStartMenuShortcut;
      _removeUserDataOnUninstall = elevated.removeUserDataOnUninstall;
      _selectedComponents = Map<InstallationComponent, bool>.from(
        elevated.selectedComponents,
      );
      _cartridges = List<InstallerCartridgeItem>.from(
        elevated.selectedCartridges,
      );
      _isCatalogLoading = false;
    }

    if (widget.initialPreflight != null) {
      _applyPreflight(widget.initialPreflight!);
    } else {
      await _loadPreflight(
        supportDirOverride: elevated?.supportDirOverride,
      );
    }

    if (!mounted) return;

    if (elevated != null) {
      setState(() {
        _currentStep = WizardStep.installing;
      });
      if (elevated.mode == InstallerMode.uninstall &&
          _preflight?.existingInstallation != null) {
        await _installController.startUninstall(
          elevated,
          existing: _preflight!.existingInstallation!,
          isWispRunning: _preflight?.isWispRunning ?? false,
        );
      } else {
        await _installController.startInstall(
          elevated,
          isWispRunning: _preflight?.isWispRunning ?? false,
        );
      }
      return;
    }

    unawaited(_loadCartridgeCatalog());
  }

  Future<void> _loadPreflight({String? supportDirOverride}) async {
    setState(() => _isPreflightLoading = true);
    try {
      final report = widget.preflightLoader != null
          ? await widget.preflightLoader!()
          : await _preflightService.runPreflight(
              supportDirOverride: supportDirOverride,
            );
      if (!mounted) return;
      _applyPreflight(report);
    } catch (e) {
      logger.w('[Preflight] Failed: $e');
      if (!mounted) return;
      setState(() {
        _isPreflightLoading = false;
        _installDirectory = PreflightService.defaultInstallDirectory(
          _windowsScope,
        );
      });
    }
  }

  void _applyPreflight(PreflightReport report) {
    setState(() {
      _preflight = report;
      _isPreflightLoading = false;
      final existing = report.existingInstallation;
      if (_installDirectory.isEmpty) {
        if (existing != null) {
          _windowsScope = existing.scope;
          _installDirectory = existing.installDirectory;
          _createDesktopShortcut = existing.manifest?.desktopShortcut ?? true;
          _createStartMenuShortcut =
              existing.manifest?.startMenuShortcut ?? true;
        } else {
          _installDirectory = report.defaultUserInstallDir;
        }
      }
    });
  }

  Future<void> _loadCartridgeCatalog() async {
    setState(() {
      _isCatalogLoading = true;
      _catalogError = null;
    });
    final result = widget.catalogLoader != null
        ? await widget.catalogLoader!()
        : await _catalogService.fetchCatalog();
    if (!mounted) return;
    setState(() {
      _cartridges = result.cartridges;
      _catalogError = result.errorMessage;
      _isCatalogLoading = false;
    });
  }

  void _handleInstallStateChanged() {
    if (!mounted) return;
    if (_currentStep == WizardStep.installing &&
        _installController.status == InstallStatus.success) {
      setState(() {
        _currentStep = WizardStep.complete;
      });
    }
  }

  String get _detectedPlatform {
    if (Platform.isWindows) return 'Windows';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isLinux) return 'Linux';
    return 'Desktop';
  }

  List<SidebarStepInfo> _sidebarSteps(AppLocalizations l10n) {
    if (_mode == InstallerMode.uninstall) {
      return [
        SidebarStepInfo(
          id: 'welcome',
          title: l10n.shellStepWelcome,
          subtitle: l10n.shellStepChooseAction,
        ),
        SidebarStepInfo(
          id: 'uninstallOptions',
          title: l10n.shellStepUninstall,
          subtitle: l10n.shellStepReviewOptions,
        ),
        SidebarStepInfo(
          id: 'installing',
          title: l10n.shellStepRemoving,
          subtitle: l10n.shellStepCleaningUp,
        ),
        SidebarStepInfo(
          id: 'complete',
          title: l10n.shellStepComplete,
          subtitle: l10n.shellStepSummary,
        ),
      ];
    }

    if (_mode == InstallerMode.express || _mode == InstallerMode.update) {
      return [
        SidebarStepInfo(
          id: 'welcome',
          title: l10n.shellStepWelcome,
          subtitle: l10n.shellStepSetupMode,
        ),
        SidebarStepInfo(
          id: 'installing',
          title: _mode == InstallerMode.update
              ? l10n.shellStepUpdating
              : l10n.shellStepInstalling,
          subtitle: l10n.shellStepCoreEngines,
        ),
        SidebarStepInfo(
          id: 'complete',
          title: l10n.shellStepReady,
          subtitle: l10n.shellStepLaunchWisp,
        ),
      ];
    }

    return [
      SidebarStepInfo(
        id: 'welcome',
        title: l10n.shellStepWelcome,
        subtitle: l10n.shellStepSetupMode,
      ),
      SidebarStepInfo(
        id: 'components',
        title: l10n.shellStepComponents,
        subtitle: l10n.shellStepOptionsEngines,
      ),
      SidebarStepInfo(
        id: 'cartridges',
        title: l10n.shellStepCartridges,
        subtitle: l10n.shellStepExtensions,
      ),
      SidebarStepInfo(
        id: 'installing',
        title: l10n.shellStepInstalling,
        subtitle: l10n.shellStepApplyingChanges,
      ),
      SidebarStepInfo(
        id: 'complete',
        title: l10n.shellStepReady,
        subtitle: l10n.shellStepLaunchWisp,
      ),
    ];
  }

  void _onScopeChanged(WindowsInstallScope scope) {
    setState(() {
      final previousDefault = PreflightService.defaultInstallDirectory(
        _windowsScope,
      );
      _windowsScope = scope;
      if (_installDirectory.isEmpty || _installDirectory == previousDefault) {
        _installDirectory = PreflightService.defaultInstallDirectory(scope);
      }
    });
  }

  void _onToggleComponent(InstallationComponent component, bool selected) {
    setState(() {
      _selectedComponents[component] = selected;

      if (_selectedComponents[InstallationComponent.NewPipeExtractor] == true ||
          _selectedComponents[InstallationComponent.InnerTubeX] == true) {
        _selectedComponents[InstallationComponent.JavaRuntime] = true;
      }

      if (component == InstallationComponent.JavaRuntime && !selected) {
        _selectedComponents[InstallationComponent.NewPipeExtractor] = false;
        _selectedComponents[InstallationComponent.InnerTubeX] = false;
      }
    });
  }

  void _onToggleCartridge(String uniqueKey, bool selected) {
    setState(() {
      CartridgeCatalogService.toggleCartridgeWithDependencies(
        _cartridges,
        uniqueKey,
        selected,
      );
    });
  }

  void _selectAllCartridges() {
    setState(() {
      for (final p in _cartridges) {
        p.isSelected = true;
      }
    });
  }

  void _deselectAllCartridges() {
    setState(() {
      for (final p in _cartridges) {
        p.isSelected = false;
      }
    });
  }

  Future<void> _startExpressOrUpdate({required bool isUpdate}) async {
    final existing = _preflight?.existingInstallation;
    final scope = isUpdate && existing != null
        ? existing.scope
        : WindowsInstallScope.currentUser;
    final installDir = isUpdate && existing != null
        ? existing.installDirectory
        : (_preflight?.defaultUserInstallDir ??
              PreflightService.defaultInstallDirectory(scope));

    final components = {
      InstallationComponent.Core: true,
      InstallationComponent.EdgeWebView2: true,
      InstallationComponent.JavaRuntime: true,
      InstallationComponent.NewPipeExtractor: true,
      InstallationComponent.InnerTubeX: true,
      InstallationComponent.YT_DLP: true,
    };

    final options = InstallOptions(
      mode: isUpdate ? InstallerMode.update : InstallerMode.express,
      windowsScope: scope,
      installDirectory: installDir,
      createDesktopShortcut: existing?.manifest?.desktopShortcut ?? true,
      createStartMenuShortcut: existing?.manifest?.startMenuShortcut ?? true,
      selectedComponents: components,
      selectedCartridges: _cartridges
          .map((p) => p.copyWith(isSelected: true))
          .toList(),
      autoInstallAllCartridges: true,
    );

    setState(() {
      _mode = options.mode;
      _windowsScope = scope;
      _installDirectory = installDir;
      _selectedComponents = components;
    });

    await _launchInstallOptions(options);
  }

  Future<void> _startCustomInstall() async {
    final selectedCartridges = _cartridges
        .where((p) => p.isSelected)
        .map((p) => p.copyWith())
        .toList();

    final options = InstallOptions(
      mode: _mode,
      windowsScope: _windowsScope,
      installDirectory: _installDirectory,
      createDesktopShortcut: _createDesktopShortcut,
      createStartMenuShortcut: _createStartMenuShortcut,
      selectedComponents: Map<InstallationComponent, bool>.from(
        _selectedComponents,
      ),
      selectedCartridges: selectedCartridges,
      autoInstallAllCartridges: false,
    );

    await _launchInstallOptions(options);
  }

  Future<void> _startUninstall() async {
    final existing = _preflight?.existingInstallation;
    if (existing == null) return;

    final options = InstallOptions(
      mode: InstallerMode.uninstall,
      windowsScope: existing.scope,
      installDirectory: existing.installDirectory,
      selectedComponents: const {},
      removeUserDataOnUninstall: _removeUserDataOnUninstall,
    );

    if (Platform.isWindows &&
        existing.scope == WindowsInstallScope.allUsers &&
        !(_preflight?.isElevated ?? false)) {
      final elevated = await WindowsIntegrationService.relaunchElevated(
        options,
        onElevatedStarted: () async {
          try {
            await windowManager.hide();
          } catch (_) {}
        },
      );
      if (!mounted) return;
      if (elevated) {
        exit(0);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Administrator permission is required to uninstall an All Users installation.',
          ),
        ),
      );
      return;
    }

    setState(() => _currentStep = WizardStep.installing);
    await _installController.startUninstall(
      options,
      existing: existing,
      isWispRunning: _preflight?.isWispRunning ?? false,
    );
  }

  Future<void> _launchInstallOptions(InstallOptions options) async {
    if (Platform.isWindows &&
        options.windowsScope == WindowsInstallScope.allUsers &&
        !(_preflight?.isElevated ?? false)) {
      final elevated = await WindowsIntegrationService.relaunchElevated(
        options,
        onElevatedStarted: () async {
          try {
            await windowManager.hide();
          } catch (_) {}
        },
      );
      if (!mounted) return;
      if (elevated) {
        exit(0);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Administrator permission was cancelled. You can choose Current User install instead.',
          ),
        ),
      );
      return;
    }

    setState(() => _currentStep = WizardStep.installing);
    await _installController.startInstall(
      options,
      isWispRunning: _preflight?.isWispRunning ?? false,
    );
  }

  Future<void> _handleCloseRequested() async {
    if (_installController.status == InstallStatus.running) {
      if (_isConfirmingClose) return;
      _isConfirmingClose = true;
      final shouldExit = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.l10n.shellCancelSetupTitle),
          content: Text(ctx.l10n.shellCancelSetupBody),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(ctx.l10n.shellKeepRunning),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              style: FilledButton.styleFrom(
                backgroundColor: ctx.installerColors.danger,
              ),
              child: Text(ctx.l10n.shellStopAndExit),
            ),
          ],
        ),
      );
      _isConfirmingClose = false;
      if (shouldExit != true) return;
    }

    await _closeWindow();
  }

  Future<void> _closeWindow() async {
    try {
      await windowManager.setPreventClose(false);
      await windowManager.close();
    } catch (_) {
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  Future<void> _openInstalledApp() async {
    final installedAppPath = _installController.installedAppPath;
    logger.d('Opening installed app at path: $installedAppPath');
    if (installedAppPath == null) return;

    if (Platform.isWindows) {
      await WindowsIntegrationService.launchAppNormally(
        installedAppPath,
        isElevated: _preflight?.isElevated ?? false,
      );
    } else if (Platform.isMacOS) {
      final result = await Process.run('open', [installedAppPath]);
      if (result.exitCode != 0) {
        final stderr = result.stderr.toString().trim();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                stderr.isEmpty
                    ? 'Could not launch $installedAppPath.'
                    : 'Could not launch wisp: $stderr',
              ),
            ),
          );
        }
        return;
      }
    } else if (Platform.isLinux) {
      await Process.start(
        installedAppPath,
        const [],
        mode: ProcessStartMode.detached,
      );
    }

    await _closeWindow();
  }

  void _goBack() {
    setState(() {
      switch (_currentStep) {
        case WizardStep.components:
        case WizardStep.uninstallOptions:
          _currentStep = WizardStep.welcome;
        case WizardStep.cartridges:
          _currentStep = WizardStep.components;
        case WizardStep.installing:
          _currentStep = _mode == InstallerMode.custom ||
                  _mode == InstallerMode.modify
              ? WizardStep.cartridges
              : WizardStep.welcome;
        case WizardStep.welcome:
        case WizardStep.complete:
          break;
      }
    });
  }

  Widget _buildStepContent() {
    switch (_currentStep) {
      case WizardStep.welcome:
        return WelcomeStep(
          key: const ValueKey(WizardStep.welcome),
          preflight: _preflight,
          isPreflightLoading: _isPreflightLoading,
          onExpressInstall: () => _startExpressOrUpdate(isUpdate: false),
          onCustomInstall: () => setState(() {
            _mode = InstallerMode.custom;
            _currentStep = WizardStep.components;
          }),
          onUpdateInstall: () => _startExpressOrUpdate(isUpdate: true),
          onModifyInstall: () => setState(() {
            _mode = InstallerMode.modify;
            _currentStep = WizardStep.components;
          }),
          onUninstall: () => setState(() {
            _mode = InstallerMode.uninstall;
            _currentStep = WizardStep.uninstallOptions;
          }),
          onViewLicense: () => LicenseDialog.show(context),
        );
      case WizardStep.components:
        return ComponentSelectStep(
          key: const ValueKey(WizardStep.components),
          selectedComponents: _selectedComponents,
          onToggleComponent: _onToggleComponent,
          windowsScope: _windowsScope,
          onScopeChanged: _onScopeChanged,
          installDirectory: _installDirectory,
          onDirectoryChanged: (dir) => setState(() => _installDirectory = dir),
          createDesktopShortcut: _createDesktopShortcut,
          onDesktopShortcutChanged: (v) =>
              setState(() => _createDesktopShortcut = v),
          createStartMenuShortcut: _createStartMenuShortcut,
          onStartMenuShortcutChanged: (v) =>
              setState(() => _createStartMenuShortcut = v),
          detectedPlatform: _detectedPlatform,
          preflight: _preflight,
        );
      case WizardStep.cartridges:
        return CartridgeSelectStep(
          key: const ValueKey(WizardStep.cartridges),
          cartridges: _cartridges,
          installedCartridgeKeys: _preflight?.installedCartridgeKeys ?? const {},
          isLoading: _isCatalogLoading,
          errorMessage: _catalogError,
          onRetry: _loadCartridgeCatalog,
          onToggleCartridge: _onToggleCartridge,
          onSelectAll: _selectAllCartridges,
          onDeselectAll: _deselectAllCartridges,
        );
      case WizardStep.uninstallOptions:
        return UninstallOptionsStep(
          key: const ValueKey(WizardStep.uninstallOptions),
          existing:
              _preflight?.existingInstallation ??
              ExistingInstallation(
                installDirectory: _installDirectory,
                executablePath: _installDirectory,
              ),
          isWispRunning: _preflight?.isWispRunning ?? false,
          removeUserData: _removeUserDataOnUninstall,
          onRemoveUserDataChanged: (v) =>
              setState(() => _removeUserDataOnUninstall = v),
        );
      case WizardStep.installing:
        return InstallationProgressStep(
          key: const ValueKey(WizardStep.installing),
          controller: _installController,
          onBackToSetup: _goBack,
        );
      case WizardStep.complete:
        return InstallationCompleteStep(
          key: const ValueKey(WizardStep.complete),
          installedComponents: _installController.installedComponentSummary,
          skippedComponents: _installController.skippedTaskLabels,
          isUninstall: _installController.isUninstallFlow,
          onFinish: _closeWindow,
          onOpenApp: _openInstalledApp,
        );
    }
  }

  Widget? _buildBottomBar() {
    final colors = context.installerColors;
    final selectedCartridgeCount = _cartridges.where((p) => p.isSelected).length;

    switch (_currentStep) {
      case WizardStep.welcome:
      case WizardStep.installing:
      case WizardStep.complete:
        return null;
      case WizardStep.components:
        return _BottomActionBar(
          colors: colors,
          leading: OutlinedButton.icon(
            onPressed: _goBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: Text(context.l10n.commonBack),
          ),
          trailing: FilledButton.icon(
            onPressed: () =>
                setState(() => _currentStep = WizardStep.cartridges),
            icon: const Icon(Icons.arrow_forward_rounded, size: 16),
            label: Text(context.l10n.shellNextCartridges),
          ),
        );
      case WizardStep.cartridges:
        final installLabel = selectedCartridgeCount > 0
            ? context.l10n.shellInstallWithCartridges(selectedCartridgeCount)
            : context.l10n.shellInstallWithoutCartridges;
        return _BottomActionBar(
          colors: colors,
          leading: OutlinedButton.icon(
            onPressed: _goBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: Text(context.l10n.commonBack),
          ),
          trailing: FilledButton.icon(
            onPressed: _startCustomInstall,
            icon: const Icon(Icons.download_rounded, size: 17),
            label: Text(installLabel),
          ),
        );
      case WizardStep.uninstallOptions:
        return _BottomActionBar(
          colors: colors,
          leading: OutlinedButton.icon(
            onPressed: _goBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: Text(context.l10n.commonBack),
          ),
          trailing: FilledButton.icon(
            onPressed: _startUninstall,
            style: FilledButton.styleFrom(
              backgroundColor: colors.danger,
              foregroundColor: Colors.white,
            ),
            icon: const Icon(Icons.delete_outline_rounded, size: 17),
            label: Text(context.l10n.shellUninstallWisp),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final bottomBar = _buildBottomBar();

    return Scaffold(
      body: Column(
        children: [
          InstallerTitleBar(
            subtitle: _mode == InstallerMode.uninstall
                ? l10n.shellStepUninstall
                : null,
            onCloseRequested: _handleCloseRequested,
          ),
          Expanded(
            child: Row(
              children: [
                StepSidebar(
                  steps: _sidebarSteps(l10n),
                  currentStepId: _currentStep.name,
                  platformLabel: _detectedPlatform,
                  isElevated: _preflight?.isElevated ?? false,
                  onOpenLicense: () => LicenseDialog.show(context),
                ),
                Expanded(
                  child: Column(
                    children: [
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          transitionBuilder: (child, animation) {
                            final slide = Tween<Offset>(
                              begin: const Offset(0.03, 0),
                              end: Offset.zero,
                            ).animate(animation);
                            return FadeTransition(
                              opacity: animation,
                              child: SlideTransition(
                                position: slide,
                                child: child,
                              ),
                            );
                          },
                          child: _buildStepContent(),
                        ),
                      ),
                      ?bottomBar,
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BottomActionBar extends StatelessWidget {
  const _BottomActionBar({
    required this.colors,
    required this.leading,
    required this.trailing,
  });

  final InstallerColors colors;
  final Widget leading;
  final Widget trailing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(26, 12, 26, 14),
      decoration: BoxDecoration(
        color: colors.canvas,
        border: Border(top: BorderSide(color: colors.borderSubtle)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          leading,
          trailing,
        ],
      ),
    );
  }
}
