// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/data/sources/auth/auth_source_manager.dart';
import 'package:wisp/data/sources/auth/js_auth_source.dart';
import 'package:wisp/data/sources/lyrics/lyrics_source_manager.dart';
import 'package:wisp/data/sources/metadata/metadata_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';

class MobileWelcomeView extends StatefulWidget {
  final bool isFromSettings;

  const MobileWelcomeView({
    super.key,
    this.isFromSettings = false,
  });

  @override
  State<MobileWelcomeView> createState() => _MobileWelcomeViewState();
}

class _MobileWelcomeViewState extends State<MobileWelcomeView> {
  final PageController _pageController = PageController();
  int _currentStep = 0;

  List<CartridgePackage> _catalog = [];
  final Set<String> _selectedCartridgeKeys = {};
  bool _isLoadingCatalog = true;
  bool _isInstalling = false;
  String _installProgressMessage = '';
  bool _isFinalizing = false;
  String _finalizingMessage = '';
  final Map<String, bool> _loginInProgress = {};

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    setState(() {
      _isLoadingCatalog = true;
    });

    try {
      final prefs = context.read<PreferencesProvider>();
      final list = await CartridgesRepositoryService.instance.fetchCatalog(
        preferences: prefs,
      );
      if (!mounted) return;
      final sortedList = List<CartridgePackage>.from(list)
        ..sort(CartridgePackage.comparePackages);
      setState(() {
        _catalog = sortedList;
        _selectedCartridgeKeys.clear();
        // Pre-select official cartridges by default
        _selectedCartridgeKeys.addAll(
          sortedList.where((p) => p.isOfficial).map((p) => p.packageKey),
        );
        _isLoadingCatalog = false;
      });
    } catch (e) {
      logger.d('[MobileWelcomeView] Failed to load catalog: $e');
      if (!mounted) return;
      setState(() {
        _isLoadingCatalog = false;
      });
    }
  }

  void _goToStep(int step) {
    setState(() {
      _currentStep = step;
    });
    if (_pageController.hasClients) {
      _pageController.animateToPage(
        step,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeInOut,
      );
    }
  }

  void _toggleSelection(String uniqueKey) {
    setState(() {
      if (_selectedCartridgeKeys.contains(uniqueKey)) {
        _selectedCartridgeKeys.remove(uniqueKey);
      } else {
        _selectedCartridgeKeys.add(uniqueKey);
      }
    });
  }

  void _selectAll() {
    setState(() {
      _selectedCartridgeKeys.addAll(_catalog.map((p) => p.packageKey));
    });
  }

  void _deselectAll() {
    setState(() {
      _selectedCartridgeKeys.clear();
    });
  }

  Future<void> _installSelectedAndProceed() async {
    if (_selectedCartridgeKeys.isEmpty) {
      _goToStep(1);
      return;
    }

    setState(() {
      _isInstalling = true;
      _installProgressMessage = context.l10n.onboardingInstallCartridgesProgress;
    });

    final prefs = context.read<PreferencesProvider>();
    final repo = CartridgesRepositoryService.instance;

    int current = 0;
    final total = _selectedCartridgeKeys.length;

    for (final pkg in _catalog) {
      final isSelected = _selectedCartridgeKeys.contains(pkg.packageKey);
      if (isSelected) {
        current++;
        if (mounted) {
          setState(() {
            _installProgressMessage = context.l10n.onboardingInstallingItem(
              pkg.name,
              current,
              total,
            );
          });
        }
        await repo.installOrUpdateCartridge(pkg, preferences: prefs);
        await prefs.setCartridgeEnabled(pkg.id, true, type: pkg.type);

        // Ensure dependent auth cartridges are enabled
        for (final dep in pkg.dependencies) {
          if (dep.type == 'auth') {
            await prefs.setCartridgeEnabled(dep.shortId, true, type: 'auth');
          }
        }
      } else {
        await prefs.setCartridgeEnabled(pkg.id, false, type: pkg.type);
      }
    }

    if (mounted) {
      setState(() {
        _installProgressMessage = context.l10n.onboardingInitServices;
      });
    }

    await AuthSourceManager.instance.reload();
    await MetadataSourceManager.instance.reload();
    await LyricsSourceManager.instance.reload();

    if (mounted) {
      if (_pageController.hasClients) {
        _pageController.jumpToPage(1);
      }
      setState(() {
        _currentStep = 1;
        _isInstalling = false;
      });
    }
  }

  Future<void> _handleLogin(JsAuthSource auth) async {
    setState(() {
      _loginInProgress[auth.id] = true;
    });
    try {
      await auth.login();
      if (mounted && auth.isAuthenticated) {
        context.showSuccessAlert(
          context.l10n.onboardingConnectedTo(auth.displayName),
        );
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert(context.l10n.onboardingLoginFailed('$e'));
      }
    } finally {
      if (mounted) {
        setState(() {
          _loginInProgress[auth.id] = false;
        });
      }
    }
  }

  Future<void> _handleLogout(JsAuthSource auth) async {
    try {
      await auth.logout();
      if (mounted) {
        context.showSuccessAlert(
          context.l10n.onboardingLoggedOutFrom(auth.displayName),
        );
      }
    } catch (e) {
      if (mounted) {
        context.showErrorAlert(context.l10n.onboardingLogoutFailed('$e'));
      }
    }
  }

  Future<void> _completeOnboarding() async {
    setState(() {
      _isFinalizing = true;
      _finalizingMessage = context.l10n.onboardingFinalizing;
    });

    final prefs = context.read<PreferencesProvider>();
    await LyricsSourceManager.instance.reload();
    await MetadataSourceManager.instance.reload();
    await AuthSourceManager.instance.reload();
    await prefs.setFirstBootCompleted(true);

    if (!mounted) return;

    if (widget.isFromSettings) {
      Navigator.of(context).pop();
    } else {
      AppNavigation.instance.goHome();
    }
  }

  @override
  Widget build(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return PopScope(
      canPop: widget.isFromSettings && _currentStep == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_currentStep > 0) {
          _goToStep(_currentStep - 1);
        }
      },
      child: Scaffold(
        backgroundColor: context.colors.canvas,
        appBar: (_isFinalizing || _isInstalling)
            ? null
            : AppBar(
                backgroundColor: Colors.transparent,
                elevation: 0,
                leading: _currentStep > 0
                    ? GenericIconButton(
                        icon: Icon(
                          Icons.arrow_back,
                          color: context.colors.textPrimary,
                        ),
                        onPressed: () => _goToStep(_currentStep - 1),
                      )
                    : widget.isFromSettings
                        ? GenericIconButton(
                            icon: Icon(
                              Icons.close,
                              color: context.colors.textPrimary,
                            ),
                            onPressed: () => Navigator.of(context).pop(),
                          )
                        : null,
                title: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: _currentStep == 0 ? 20 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: _currentStep == 0
                            ? primaryColor
                            : context.colors.border,
                      ),
                    ),
                    const SizedBox(width: 8),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      width: _currentStep == 1 ? 20 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(4),
                        color: _currentStep == 1
                            ? primaryColor
                            : context.colors.border,
                      ),
                    ),
                  ],
                ),
                centerTitle: true,
                actions: [
                  _OnboardingLanguageButton(),
                  const SizedBox(width: 8),
                ],
              ),
        body: Stack(
          children: [
            PageView(
              controller: _pageController,
              physics: const NeverScrollableScrollPhysics(),
              children: [
                _buildCartridgeSelectStep(context),
                _buildAccountsLoginStep(context),
              ],
            ),
            if (_isFinalizing || _isInstalling)
              Container(
                color: context.colors.canvas,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: primaryColor),
                      const SizedBox(height: 24),
                      Text(
                        _isInstalling
                            ? _installProgressMessage
                            : _finalizingMessage,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _isInstalling
                            ? context.l10n.onboardingDownloadingSubtitle
                            : context.l10n.onboardingReadySubtitle,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCartridgeSelectStep(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 8.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  color: primaryColor.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: primaryColor.withValues(alpha: 0.35),
                    width: 1.5,
                  ),
                ),
                child: Icon(
                  Icons.extension_rounded,
                  size: 30,
                  color: primaryColor,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              context.l10n.onboardingWelcomeTitle,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: context.colors.textPrimary,
                letterSpacing: -0.4,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              context.l10n.onboardingWelcomeBody,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: context.colors.textSecondary,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 18),
            if (_isLoadingCatalog)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(color: primaryColor),
                      const SizedBox(height: 16),
                      Text(
                        context.l10n.onboardingDiscovering,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else if (_catalog.isEmpty)
              Expanded(
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.cloud_off_rounded,
                        color: context.colors.textMuted,
                        size: 48,
                      ),
                      const SizedBox(height: 12),
                      Text(
                        context.l10n.onboardingNoExtensionsTitle,
                        style: TextStyle(
                          color: context.colors.textPrimary,
                          fontSize: 16,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        context.l10n.onboardingNoExtensionsBody,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: context.colors.textSecondary,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 16),
                      GenericOutlinedButton.icon(
                        onPressed: _loadCatalog,
                        icon: const Icon(Icons.refresh, size: 16),
                        label: Text(context.l10n.commonRetry),
                      ),
                    ],
                  ),
                ),
              )
            else ...[
              Row(
                children: [
                  Text(
                    context.l10n.onboardingCartridgesCount(
                      _selectedCartridgeKeys.length,
                      _catalog.length,
                    ),
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: context.colors.textMuted,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const Spacer(),
                  GenericTextButton(
                    onPressed: _selectedCartridgeKeys.length == _catalog.length
                        ? _deselectAll
                        : _selectAll,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                    child: Text(
                      _selectedCartridgeKeys.length == _catalog.length
                          ? context.l10n.onboardingDeselectAll
                          : context.l10n.onboardingSelectAll,
                      style: TextStyle(fontSize: 12, color: primaryColor),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Expanded(
                child: WispListView.separated(
                  itemCount: _catalog.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final pkg = _catalog[index];
                    final isSelected =
                        _selectedCartridgeKeys.contains(pkg.packageKey);

                    return Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _toggleSelection(pkg.packageKey),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          decoration: BoxDecoration(
                            color: context.colors.surface,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: isSelected
                                  ? primaryColor.withValues(alpha: 0.5)
                                  : context.colors.borderSubtle,
                              width: isSelected ? 1.5 : 1,
                            ),
                          ),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              CartridgeIcon(
                                cartridgeId: pkg.id,
                                type: pkg.type,
                                packagePath: pkg.path,
                                repoId: pkg.repoId,
                                remoteIconUrl: pkg.remoteIconUrl,
                                size: 30,
                                fallbackIcon: pkg.type == 'lyrics'
                                    ? Icons.mic
                                    : (pkg.type == 'auth'
                                        ? Icons.vpn_key
                                        : Icons.album),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Flexible(
                                          child: Text(
                                            pkg.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: context.colors.textPrimary,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Builder(
                                          builder: (context) {
                                            final colors = context.colors;
                                            Color badgeColor;
                                            switch (pkg.type.toLowerCase()) {
                                              case 'metadata':
                                                badgeColor = colors.isDark
                                                    ? Colors.purpleAccent
                                                    : Colors.purple[700]!;
                                                break;
                                              case 'lyrics':
                                                badgeColor = colors.isDark
                                                    ? Colors.cyanAccent
                                                    : Colors.teal[700]!;
                                                break;
                                              case 'auth':
                                                badgeColor = colors.isDark
                                                    ? Colors.amberAccent
                                                    : Colors.amber[800]!;
                                                break;
                                              default:
                                                badgeColor =
                                                    colors.textSecondary;
                                            }
                                            return Container(
                                              padding: const EdgeInsets.symmetric(
                                                horizontal: 5,
                                                vertical: 1,
                                              ),
                                              decoration: BoxDecoration(
                                                color: badgeColor.withValues(
                                                  alpha: 0.15,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(4),
                                              ),
                                              child: Text(
                                                pkg.type.toUpperCase(),
                                                style: TextStyle(
                                                  fontSize: 9,
                                                  fontWeight: FontWeight.bold,
                                                  color: badgeColor,
                                                ),
                                              ),
                                            );
                                          },
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          'v${pkg.version}',
                                          style: TextStyle(
                                            fontSize: 10,
                                            color: context.colors.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      pkg.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: context.colors.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                    if (pkg.supportedSyncModes.isNotEmpty) ...[
                                      const SizedBox(height: 6),
                                      Wrap(
                                        spacing: 4,
                                        runSpacing: 4,
                                        children: pkg.supportedSyncModes.map((
                                          cap,
                                        ) {
                                          final isWord = cap.contains('word');
                                          return Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 5,
                                              vertical: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isWord
                                                  ? primaryColor.withValues(
                                                      alpha: 0.15,
                                                    )
                                                  : context
                                                        .colors
                                                        .surfaceSubtle,
                                              borderRadius:
                                                  BorderRadius.circular(3),
                                            ),
                                            child: Text(
                                              cap,
                                              style: TextStyle(
                                                fontSize: 9,
                                                color: isWord
                                                    ? primaryColor
                                                    : context
                                                          .colors
                                                          .textSecondary,
                                                fontWeight: isWord
                                                    ? FontWeight.w600
                                                    : FontWeight.normal,
                                              ),
                                            ),
                                          );
                                        }).toList(),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Checkbox(
                                value: isSelected,
                                onChanged: (_) =>
                                    _toggleSelection(pkg.packageKey),
                                activeColor: primaryColor,
                                checkColor:
                                    Theme.of(context).colorScheme.onPrimary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
            const SizedBox(height: 12),
            GenericFilledButton.icon(
              onPressed: _installSelectedAndProceed,
              icon: const Icon(Icons.arrow_forward_rounded, size: 18),
              label: Text(
                _selectedCartridgeKeys.isEmpty
                    ? context.l10n.onboardingContinueWithout
                    : context.l10n.onboardingInstallAndContinue(
                        _selectedCartridgeKeys.length,
                      ),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              backgroundColor: primaryColor,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size.fromHeight(48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            const SizedBox(height: 6),
            Center(
              child: GenericTextButton(
                onPressed: () => _goToStep(1),
                child: Text(
                  context.l10n.onboardingSkipInstall,
                  style: TextStyle(
                    color: context.colors.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAccountsLoginStep(BuildContext context) {
    final primaryColor = Theme.of(context).colorScheme.primary;

    return Selector<PreferencesProvider, String>(
      selector: (context, prefs) => AuthSourceManager.instance.sources.values
          .map(
            (auth) =>
                '${auth.id}:${prefs.isCartridgeEnabled(auth.id, type: 'auth')}',
          )
          .join(','),
      builder: (context, _, _) {
        final prefs = context.read<PreferencesProvider>();
        return ListenableBuilder(
          listenable: AuthSourceManager.instance,
          builder: (context, _) {
            final authSources = AuthSourceManager.instance.sources.values
                .where((auth) => prefs.isCartridgeEnabled(auth.id, type: 'auth'))
                .toList();

            final anyNotConnected =
                authSources.any((auth) => !auth.isAuthenticated);

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 20.0,
                  vertical: 8.0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 58,
                        height: 58,
                        decoration: BoxDecoration(
                          color: primaryColor.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: primaryColor.withValues(alpha: 0.35),
                            width: 1.5,
                          ),
                        ),
                        child: Icon(
                          Icons.manage_accounts_rounded,
                          size: 30,
                          color: primaryColor,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      context.l10n.onboardingConnectAccountsTitle,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: context.colors.textPrimary,
                        letterSpacing: -0.4,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      context.l10n.onboardingConnectAccountsBody,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: context.colors.textSecondary,
                        height: 1.35,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Expanded(
                      child: authSources.isEmpty
                          ? Center(
                              child: Container(
                                decoration: BoxDecoration(
                                  color: context.colors.surface,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: context.colors.borderSubtle,
                                  ),
                                ),
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.check_circle_outline_rounded,
                                      color: context.colors.isDark
                                          ? Colors.greenAccent
                                          : Colors.green[600],
                                      size: 46,
                                    ),
                                    const SizedBox(height: 14),
                                    Text(
                                      context.l10n.onboardingNoAccountsTitle,
                                      style: TextStyle(
                                        color: context.colors.textPrimary,
                                        fontSize: 16,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      context.l10n.onboardingNoAccountsBody,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: context.colors.textSecondary,
                                        fontSize: 13,
                                        height: 1.4,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            )
                          : WispListView.separated(
                              itemCount: authSources.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(height: 12),
                              itemBuilder: (context, index) {
                                final auth = authSources[index];

                                return ListenableBuilder(
                                  listenable: auth,
                                  builder: (context, _) {
                                    final colors = context.colors;
                                    final isConnected = auth.isAuthenticated;
                                    final isLoggingIn =
                                        _loginInProgress[auth.id] == true;

                                    return Container(
                                      decoration: BoxDecoration(
                                        color: colors.surface,
                                        borderRadius:
                                            BorderRadius.circular(12),
                                        border: Border.all(
                                          color: isConnected
                                              ? (colors.isDark
                                                        ? Colors.green[400]!
                                                        : Colors.green[700]!)
                                                    .withValues(alpha: 0.45)
                                              : colors.borderSubtle,
                                          width: 1,
                                        ),
                                      ),
                                      padding: const EdgeInsets.all(18),
                                      child: Column(
                                        children: [
                                          Row(
                                            children: [
                                              CartridgeIcon(
                                                cartridgeId: auth.id,
                                                type: 'auth',
                                                packagePath: 'auth/${auth.id}',
                                                size: 34,
                                                fallbackIcon:
                                                    Icons.account_circle,
                                              ),
                                              const SizedBox(width: 14),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Row(
                                                      children: [
                                                        Flexible(
                                                          child: Text(
                                                            auth.displayName,
                                                            maxLines: 1,
                                                            overflow:
                                                                TextOverflow
                                                                    .ellipsis,
                                                            style: TextStyle(
                                                              color: colors
                                                                  .textPrimary,
                                                              fontSize: 16,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .bold,
                                                            ),
                                                          ),
                                                        ),
                                                        if (isConnected) ...[
                                                          const SizedBox(
                                                            width: 6,
                                                          ),
                                                          Icon(
                                                            Icons.check_circle,
                                                            color: colors.isDark
                                                                ? Colors
                                                                      .green[400]
                                                                : Colors
                                                                      .green[700],
                                                            size: 16,
                                                          ),
                                                        ],
                                                      ],
                                                    ),
                                                    const SizedBox(height: 2),
                                                    Text(
                                                      isConnected
                                                          ? context.l10n.onboardingAccountConnected
                                                          : context.l10n.onboardingAccountSubtitle,
                                                      style: TextStyle(
                                                        color: isConnected
                                                            ? (colors.isDark
                                                                  ? Colors
                                                                        .green[400]
                                                                  : Colors
                                                                        .green[700])
                                                            : colors
                                                                  .textSecondary,
                                                        fontSize: 12,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 14),
                                          if (isConnected) ...[
                                            GenericOutlinedButton.icon(
                                              onPressed: () =>
                                                  _handleLogout(auth),
                                              icon: const Icon(
                                                Icons.logout,
                                                size: 16,
                                              ),
                                              label: Text(
                                                context.l10n.onboardingDisconnectSwitch,
                                              ),
                                              foregroundColor:
                                                  colors.textSecondary,
                                              side: BorderSide(
                                                color: colors.border,
                                              ),
                                              minimumSize:
                                                  const Size.fromHeight(42),
                                            ),
                                          ] else ...[
                                            GenericFilledButton.icon(
                                              onPressed: isLoggingIn
                                                  ? null
                                                  : () => _handleLogin(auth),
                                              icon: isLoggingIn
                                                  ? WispSpinner(
                                                      size: 16,
                                                      strokeWidth: 2,
                                                      color: auth.id ==
                                                              'spotify'
                                                          ? colors.onColor(
                                                              colors.isDark
                                                                  ? const Color(
                                                                      0xFF1DB954,
                                                                    )
                                                                  : const Color(
                                                                      0xFF159A43,
                                                                    ),
                                                            )
                                                          : Theme.of(context)
                                                                .colorScheme
                                                                .onPrimary,
                                                    )
                                                  : const Icon(
                                                      Icons.login,
                                                      size: 18,
                                                    ),
                                              label: Text(
                                                isLoggingIn
                                                    ? context.l10n.onboardingConnecting
                                                    : context.l10n.onboardingSignInWith(
                                                        auth.displayName,
                                                      ),
                                              ),
                                              backgroundColor:
                                                  auth.id == 'spotify'
                                                      ? (colors.isDark
                                                            ? const Color(
                                                                0xFF1DB954,
                                                              )
                                                            : const Color(
                                                                0xFF159A43,
                                                              ))
                                                      : primaryColor,
                                              foregroundColor:
                                                  auth.id == 'spotify'
                                                      ? colors.onColor(
                                                          colors.isDark
                                                              ? const Color(
                                                                  0xFF1DB954,
                                                                )
                                                              : const Color(
                                                                  0xFF159A43,
                                                                ),
                                                        )
                                                      : Theme.of(context)
                                                            .colorScheme
                                                            .onPrimary,
                                              minimumSize:
                                                  const Size.fromHeight(44),
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(8),
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  },
                                );
                              },
                            ),
                    ),
                    const SizedBox(height: 12),
                    GenericFilledButton(
                      onPressed: _completeOnboarding,
                      backgroundColor: primaryColor,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                      minimumSize: const Size.fromHeight(48),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        context.l10n.onboardingStartListening,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (anyNotConnected && authSources.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: GenericTextButton(
                          onPressed: _completeOnboarding,
                          child: Text(
                            context.l10n.onboardingSkipForNow,
                            style: TextStyle(
                              color: context.colors.textSecondary,
                              fontSize: 13,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _OnboardingLanguageButton extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final currentTag = context.select<PreferencesProvider, String?>(
      (prefs) => prefs.appLocaleTag,
    );
    final detectedSystemLang = AppLocaleService.instance
        .detectedSystemLanguageEndonym();
    final shortLabel = currentTag == null
        ? AppLocaleService.instance.current.language.toUpperCase()
        : (currentTag.startsWith('pt') ? 'PT' : 'EN');

    return PopupMenuButton<String>(
      tooltip: l10n.onboardingLanguageLabel,
      color: colors.surfaceElevated,
      initialValue: currentTag ?? 'system',
      onSelected: (value) {
        context.read<PreferencesProvider>().setAppLocaleTag(
          value == 'system' ? null : value,
        );
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'system',
          child: Text(l10n.commonSystemDefaultWithValue(detectedSystemLang)),
        ),
        for (final opt in WispLocaleInfo.supportedLanguageOptions)
          PopupMenuItem(
            value: opt.tag,
            child: Text(opt.endonym),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: colors.surface,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: colors.borderSubtle),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.language_rounded, size: 16, color: colors.textSecondary),
            const SizedBox(width: 4),
            Text(
              shortLabel,
              style: TextStyle(
                color: colors.textPrimary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
