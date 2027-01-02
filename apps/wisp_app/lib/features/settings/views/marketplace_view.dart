// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/sources/audio/audio_source_manager.dart';
import 'package:wisp/data/sources/cartridges/cartridge_dependency_validator.dart';
import 'package:wisp/data/sources/cartridges/cartridge_package_model.dart';
import 'package:wisp/data/sources/cartridges/cartridge_repository_model.dart';
import 'package:wisp/data/sources/cartridges/cartridges_repository_service.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/settings/state/preferences_provider.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/cartridge_icon.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';
import 'package:wisp/shared/widgets/style/generic_switch.dart';

class MarketplaceView extends StatefulWidget {
  final List<CartridgePackage>? initialPackages;

  const MarketplaceView({super.key, this.initialPackages});

  static Future<void> push(BuildContext context) {
    return AppNavigation.instance.openMarketplace();
  }

  @override
  State<MarketplaceView> createState() => _MarketplaceViewState();
}

String _localizedCartridgeType(AppLocalizations l10n, String type) =>
    switch (type.toLowerCase()) {
      'metadata' => l10n.marketplaceFilterMetadata,
      'audio' => l10n.marketplaceFilterAudio,
      'lyrics' => l10n.marketplaceFilterLyrics,
      'auth' => l10n.marketplaceFilterAuth,
      'scrobbling' => l10n.marketplaceFilterScrobbling,
      'handoff' => l10n.marketplaceFilterHandoff,
      _ => type,
    };

class _MarketplaceViewState extends State<MarketplaceView> {
  final CartridgesRepositoryService _repoService =
      CartridgesRepositoryService.instance;
  final TextEditingController _searchController = TextEditingController();

  List<CartridgePackage> _packages = [];
  bool _isLoading = true;
  String? _errorMessage;
  String _selectedFilter = 'All';
  String _selectedRepoFilter = 'all';
  String _searchQuery = '';
  final Set<String> _busyCartridgeKeys = {};
  bool _isUpdatingAll = false;

  @override
  void initState() {
    super.initState();
    final initialPackages = widget.initialPackages;
    if (initialPackages != null) {
      _packages = List<CartridgePackage>.from(initialPackages);
      _isLoading = false;
    } else {
      _loadCatalog();
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog({
    bool forceRefresh = false,
    bool showLoadingSpinner = true,
  }) async {
    if (showLoadingSpinner) {
      setState(() {
        _isLoading = true;
        _errorMessage = null;
      });
    } else if (_errorMessage != null) {
      setState(() => _errorMessage = null);
    }

    try {
      final prefs = context.read<PreferencesProvider>();
      final list = await _repoService.fetchCatalog(
        preferences: prefs,
        forceRefresh: forceRefresh,
        bypassHttpCache: forceRefresh,
      );
      if (!mounted) return;
      setState(() {
        _packages = list;
        _isLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _errorMessage = context.l10n.marketplaceLoadError('$e');
        _isLoading = false;
      });
    }
  }

  Future<void> _installOrUpdate(CartridgePackage pkg) async {
    if (!pkg.isCompatible) {
      context.showErrorAlert(
        context.l10n.marketplaceRequiresVersion(
          pkg.name,
          pkg.minAppVersion ?? context.l10n.marketplaceNewerVersion,
        ),
      );
      return;
    }

    final prefs = context.read<PreferencesProvider>();
    setState(() => _busyCartridgeKeys.add(pkg.catalogKey));

    try {
      final plan = await _repoService.resolveInstallPlan(
        pkg,
        catalog: _packages,
        preferences: prefs,
      );
      if (!mounted) return;

      if (plan.hasBlockers) {
        setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));
        await _showInstallBlockersDialog(plan);
        return;
      }

      var trustRepo = false;
      if (plan.requiresTrustConfirmation) {
        final decision = await _showInstallReviewDialog(plan);
        if (decision == null || !decision.confirmed || !mounted) {
          if (mounted) {
            setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));
          }
          return;
        }
        trustRepo = decision.trustRepo;
      }

      final success = await _repoService.executeInstallPlan(
        plan,
        preferences: prefs,
        trustTargetRepo: trustRepo,
      );
      if (!mounted) return;
      setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));

      if (success) {
        context.showSuccessAlert(
          context.l10n.marketplaceInstalledSuccess(pkg.name),
        );
        _loadCatalog();
      } else {
        context.showErrorAlert(context.l10n.marketplaceInstallFailed(pkg.name));
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));
      context.showErrorAlert(
        context.l10n.marketplaceInstallFailedError(pkg.name, '$e'),
      );
    }
  }

  Future<void> _showInstallBlockersDialog(CartridgeInstallPlan plan) async {
    final colors = context.colors;
    final l10n = context.l10n;
    final issues = <String>[
      for (final dep in plan.missingDependencies)
        l10n.marketplaceMissingDep(
          dep.id,
          dep.repo != null ? l10n.marketplaceFromRepoSuffix(dep.repo!) : '',
        ),
      for (final inc in plan.incompatiblePackages)
        inc.minAppVersion != null && !inc.isCompatible
            ? l10n.marketplaceIncompatibleBullet(inc.name, inc.minAppVersion!)
            : l10n.marketplaceMinVersionNotMet(inc.name, inc.version),
    ];

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: ctx.colors.surfaceElevated,
        title: Text(ctx.l10n.marketplaceCannotInstallTitle(plan.target.name)),
        content: Text(
          issues.join('\n'),
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
        actions: [
          GenericTextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(ctx.l10n.commonClose),
          ),
        ],
      ),
    );
  }

  Future<({bool confirmed, bool trustRepo})?> _showInstallReviewDialog(
    CartridgeInstallPlan plan,
  ) {
    final canOfferTrustRepo =
        !plan.target.isOfficial &&
        plan.replacements.isEmpty &&
        plan.externalReposToAdd.isEmpty;

    return showDialog<({bool confirmed, bool trustRepo})>(
      context: context,
      builder: (ctx) => _InstallReviewDialog(
        plan: plan,
        canOfferTrustRepo: canOfferTrustRepo,
      ),
    );
  }

  Future<void> _updateAll() async {
    final updates = _packages.where((p) => p.hasUpdate).toList();
    if (updates.isEmpty) return;

    final prefs = context.read<PreferencesProvider>();
    setState(() {
      _isUpdatingAll = true;
      for (final p in updates) {
        _busyCartridgeKeys.add(p.catalogKey);
      }
    });

    int count = 0;
    int skipped = 0;
    try {
      for (final pkg in updates) {
        if (!mounted) return;
        try {
          final plan = await _repoService.resolveInstallPlan(
            pkg,
            catalog: _packages,
            preferences: prefs,
          );
          if (!mounted) return;
          if (plan.hasBlockers) {
            skipped++;
            continue;
          }

          var trustRepo = false;
          if (plan.requiresTrustConfirmation) {
            final decision = await _showInstallReviewDialog(plan);
            if (!mounted) return;
            if (decision == null || !decision.confirmed) {
              skipped++;
              continue;
            }
            trustRepo = decision.trustRepo;
          }

          final ok = await _repoService.executeInstallPlan(
            plan,
            preferences: prefs,
            trustTargetRepo: trustRepo,
            reloadManagers: false,
          );
          if (ok) {
            count++;
          }
        } catch (e) {
          logger.w('[MarketplaceView] Failed updating ${pkg.name}: $e');
        } finally {
          if (mounted) {
            setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));
          }
        }
      }

      if (count > 0) {
        await _repoService.reloadAllManagers();
      }
    } finally {
      if (mounted) {
        setState(() {
          for (final p in updates) {
            _busyCartridgeKeys.remove(p.catalogKey);
          }
          _isUpdatingAll = false;
        });
      }
    }

    if (!mounted) return;
    if (count == updates.length) {
      context.showSuccessAlert(
        context.l10n.marketplaceUpdatedCount(count, updates.length),
      );
    } else if (count > 0) {
      context.showWarningAlert(
        skipped > 0
            ? context.l10n.marketplaceUpdatedCountSkipped(
                count,
                updates.length,
                skipped,
              )
            : context.l10n.marketplaceUpdatedCount(count, updates.length),
      );
    } else if (skipped == updates.length) {
      context.showWarningAlert(
        context.l10n.marketplaceNoneUpdatedSkipped(skipped),
      );
    } else {
      context.showErrorAlert(
        context.l10n.marketplaceUpdateAllFailed(updates.length),
      );
    }
    _loadCatalog();
  }

  Future<void> _uninstall(CartridgePackage pkg) async {
    final prefs = context.read<PreferencesProvider>();
    final activeDependents =
        await CartridgeDependencyValidator.getActiveDependentsOf(
          type: pkg.type,
          id: pkg.id,
          preferences: prefs,
        );

    if (!mounted) return;

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dialogColors = ctx.colors;
        return AlertDialog(
          backgroundColor: dialogColors.surfaceElevated,
          title: Text(
            ctx.l10n.marketplaceUninstallTitle(pkg.name),
            style: TextStyle(color: dialogColors.textPrimary),
          ),
          content: Text(
            activeDependents.isNotEmpty
                ? ctx.l10n.marketplaceUninstallDepsBody(
                    pkg.name,
                    activeDependents
                        .map(
                        (d) =>
                            '• ${d.name} (${_localizedCartridgeType(context.l10n, d.type)})',
                      )
                        .join('\n'),
                  )
                : ctx.l10n.marketplaceUninstallConfirmBody(pkg.name),
            style: TextStyle(color: dialogColors.textSecondary),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                ctx.l10n.commonCancel,
                style: TextStyle(color: dialogColors.textSecondary),
              ),
            ),
            GenericFilledButton(
              backgroundColor: Colors.red[700],
              foregroundColor: Colors.white,
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(ctx.l10n.marketplaceUninstall),
            ),
          ],
        );
      },
    );

    if (confirm != true || !mounted) return;

    setState(() => _busyCartridgeKeys.add(pkg.catalogKey));
    final success = await _repoService.uninstallCartridge(pkg);
    if (!mounted) return;
    setState(() => _busyCartridgeKeys.remove(pkg.catalogKey));

    if (success) {
      context.showSuccessAlert(context.l10n.marketplaceUninstalled(pkg.name));
      _loadCatalog();
    } else {
      context.showErrorAlert(context.l10n.marketplaceUninstallFailed(pkg.name));
    }
  }

  Future<void> _openRepositoriesManager() async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => _RepositoriesManagerDialog(
        repoErrors: Map<String, String>.from(_repoService.lastRepoErrors),
      ),
    );
    if (mounted) {
      _loadCatalog(forceRefresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = context.colors;
    final configuredRepos = context.select<
      PreferencesProvider,
      List<CartridgeRepository>
    >((p) => p.cartridgeRepositories);
    final primaryColor = theme.colorScheme.primary;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;
    final isMobile = context.isCompactWidth;
    final horizontalPadding = isMobile ? 16.0 : 20.0;

    final showRepoFilter =
        configuredRepos.length > 1 ||
        _packages.map((p) => p.repoId).toSet().length > 1;
    if (_selectedRepoFilter != 'all' &&
        !configuredRepos.any((r) => r.id == _selectedRepoFilter)) {
      _selectedRepoFilter = 'all';
    }

    final updateCount = _packages.where((pkg) => pkg.hasUpdate).length;

    final filtered = _packages.where((pkg) {
      if (_selectedRepoFilter != 'all' && pkg.repoId != _selectedRepoFilter) {
        return false;
      }
      if (_selectedFilter.startsWith('Updates') && !pkg.hasUpdate) return false;
      if (_selectedFilter == 'Metadata' && pkg.type != 'metadata') return false;
      if (_selectedFilter == 'Audio' && pkg.type != 'audio') return false;
      if (_selectedFilter == 'Lyrics' && pkg.type != 'lyrics') return false;
      if (_selectedFilter == 'Auth' && pkg.type != 'auth') return false;
      if (_selectedFilter == 'Scrobbling' && pkg.type != 'scrobbling') return false;
      if (_selectedFilter == 'Handoff' && pkg.type != 'handoff') return false;
      if (_selectedFilter == 'Installed' && !pkg.isInstalledFromThisRepo) {
        return false;
      }
      if (_searchQuery.isNotEmpty) {
        final query = _searchQuery.toLowerCase();
        final matchesName = pkg.name.toLowerCase().contains(query);
        final matchesDesc = pkg.description.toLowerCase().contains(query);
        final matchesAuthor = pkg.author.toLowerCase().contains(query);
        final matchesRepo = pkg.repoName.toLowerCase().contains(query);
        return matchesName || matchesDesc || matchesAuthor || matchesRepo;
      }
      return true;
    }).toList();

    filtered.sort(CartridgePackage.comparePackages);

    final filterTabs = <String>['All'];
    if (updateCount > 0) {
      filterTabs.add('Updates ($updateCount)');
    }
    filterTabs.addAll(['Metadata', 'Audio', 'Lyrics', 'Auth', 'Scrobbling', 'Handoff', 'Installed']);

    final repoErrors = _repoService.lastRepoErrors;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        title: Text(
          context.l10n.marketplaceTitle,
          style: isMobile ? const TextStyle(fontSize: 18) : null,
        ),
        backgroundColor: Colors.transparent,
        elevation: 0,
        actions: [
          GenericIconButton(
            tooltip: context.l10n.marketplaceManageRepos,
            icon: const Icon(Icons.dns_outlined),
            onPressed: _openRepositoriesManager,
          ),
          GenericIconButton(
            tooltip: context.l10n.marketplacePriorityOrder,
            icon: const Icon(Icons.low_priority),
            onPressed: () => _showPriorityOrderDialog(context),
          ),
          GenericIconButton(
            tooltip: context.l10n.marketplaceRefreshCatalog,
            icon: const Icon(Icons.refresh),
            onPressed: _isLoading ? null : () => _loadCatalog(forceRefresh: true),
          ),
        ],
      ),
      body: Column(
        children: [
          // Search & Filter header
          Padding(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: 8.0,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchController,
                    style: TextStyle(color: colors.textPrimary, fontSize: 14),
                    decoration: InputDecoration(
                      hintText: context.l10n.marketplaceSearchHint,
                      hintStyle: TextStyle(color: colors.textMuted),
                      prefixIcon: Icon(Icons.search, color: colors.textSecondary),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? GenericIconButton(
                              tooltip: context.l10n.navClearSearch,
                              icon: Icon(
                                Icons.close,
                                color: colors.textMuted,
                                size: 18,
                              ),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: colors.inputFill,
                      contentPadding: const EdgeInsets.symmetric(vertical: 10),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (val) => setState(() => _searchQuery = val.trim()),
                  ),
                ),
                if (showRepoFilter) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    decoration: BoxDecoration(
                      color: colors.inputFill,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String>(
                        value: _selectedRepoFilter,
                        dropdownColor: colors.surfaceElevated,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 13,
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'all',
                            child: Text(context.l10n.marketplaceAllRepos),
                          ),
                          for (final repo in configuredRepos)
                            DropdownMenuItem(
                              value: repo.id,
                              child: Text(repo.displayLabel),
                            ),
                        ],
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedRepoFilter = val);
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: WispSingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: EdgeInsets.fromLTRB(
                horizontalPadding,
                0,
                horizontalPadding,
                8,
              ),
              child: Row(
                children: [
                  for (var i = 0; i < filterTabs.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Builder(
                      builder: (_) {
                        final filter = filterTabs[i];
                        final isSelected =
                            _selectedFilter == filter ||
                            (_selectedFilter.startsWith('Updates') &&
                                filter.startsWith('Updates'));
                        final isUpdateTab = filter.startsWith('Updates');
                        final chipColor = isUpdateTab ? amberAccent : primaryColor;
                        final l10n = context.l10n;
                        final filterLabel = isUpdateTab
                            ? l10n.marketplaceFilterUpdates(updateCount)
                            : switch (filter) {
                                'All' => l10n.marketplaceFilterAll,
                                'Metadata' => l10n.marketplaceFilterMetadata,
                                'Audio' => l10n.marketplaceFilterAudio,
                                'Lyrics' => l10n.marketplaceFilterLyrics,
                                'Auth' => l10n.marketplaceFilterAuth,
                                'Scrobbling' =>
                                  l10n.marketplaceFilterScrobbling,
                                'Handoff' => l10n.marketplaceFilterHandoff,
                                'Installed' => l10n.marketplaceFilterInstalled,
                                _ => filter,
                              };

                        return ChoiceChip(
                          label: Text(filterLabel),
                          selected: isSelected,
                          selectedColor: chipColor.withValues(alpha: 0.22),
                          labelStyle: TextStyle(
                            color: isSelected
                                ? (isUpdateTab
                                      ? amberAccent
                                      : colors.textPrimary)
                                : colors.textSecondary,
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.normal,
                            fontSize: 12,
                          ),
                          backgroundColor: colors.surface,
                          side: BorderSide(
                            color: isSelected ? chipColor : colors.borderSubtle,
                          ),
                          onSelected: (_) =>
                              setState(() => _selectedFilter = filter),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          Divider(color: colors.borderSubtle, height: 1),

          // Content
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator())
                : _errorMessage != null
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _errorMessage!,
                          style: TextStyle(color: colors.textSecondary),
                        ),
                        const SizedBox(height: 12),
                        GenericFilledButton.icon(
                          onPressed: () => _loadCatalog(forceRefresh: true),
                          icon: const Icon(Icons.refresh),
                          label: Text(context.l10n.marketplaceTryAgain),
                        ),
                      ],
                    ),
                  )
                : filtered.isEmpty
                ? RefreshIndicator(
                    onRefresh: () => _loadCatalog(
                      forceRefresh: true,
                      showLoadingSpinner: false,
                    ),
                    child: WispListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      padding: EdgeInsets.all(horizontalPadding),
                      children: [
                        _buildTrustDisclaimerBanner(isMobile: isMobile),
                        if (repoErrors.isNotEmpty) ...[
                          const SizedBox(height: 12),
                          _buildRepoErrorBanner(repoErrors),
                        ],
                        const SizedBox(height: 48),
                        Center(
                          child: Text(
                            _selectedFilter.startsWith('Updates')
                                ? context.l10n.marketplaceAllUpToDate
                                : context.l10n.marketplaceNoCartridges,
                            style: TextStyle(color: colors.textMuted),
                          ),
                        ),
                      ],
                    ),
                  )
                : Builder(
                    builder: (_) {
                      final headerItems = <Widget>[
                        _buildTrustDisclaimerBanner(isMobile: isMobile),
                        if (repoErrors.isNotEmpty)
                          _buildRepoErrorBanner(repoErrors),
                        if (updateCount > 0 &&
                            !_selectedFilter.startsWith('Updates'))
                          _buildUpdatesBanner(
                            updateCount,
                            isMobile: isMobile,
                          ),
                      ];

                      return RefreshIndicator(
                        onRefresh: () => _loadCatalog(
                          forceRefresh: true,
                          showLoadingSpinner: false,
                        ),
                        child: WispListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          padding: EdgeInsets.fromLTRB(
                            horizontalPadding,
                            isMobile ? 12 : 20,
                            horizontalPadding,
                            MediaQuery.paddingOf(context).bottom +
                                (isMobile ? 96 : 20),
                          ),
                          itemCount: headerItems.length + filtered.length,
                          separatorBuilder: (_, _) =>
                              SizedBox(height: isMobile ? 12 : 16),
                          itemBuilder: (context, index) {
                            if (index < headerItems.length) {
                              return headerItems[index];
                            }
                            return _buildCartridgeCard(
                              filtered[index - headerItems.length],
                              primaryColor,
                              isMobile: isMobile,
                            );
                          },
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTrustDisclaimerBanner({required bool isMobile}) {
    final colors = context.colors;
    final infoAccent = colors.isDark ? Colors.lightBlueAccent : Colors.blue[700]!;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 12 : 14,
        vertical: 11,
      ),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.start,
        children: [
          Icon(
            Icons.shield_outlined,
            size: 18,
            color: infoAccent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.marketplaceTrustBanner,
              style: TextStyle(
                fontSize: 12,
                color: colors.textSecondary,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRepoErrorBanner(Map<String, String> repoErrors) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.red.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.warning_amber_rounded,
            color: colors.isDark ? Colors.redAccent : Colors.red[700],
            size: 18,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              context.l10n.marketplaceRepoLoadError(
                repoErrors.length,
                repoErrors.values.first,
              ),
              style: TextStyle(fontSize: 12, color: colors.textPrimary),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          GenericTextButton(
            onPressed: _openRepositoriesManager,
            child: Text(context.l10n.marketplaceManage),
          ),
        ],
      ),
    );
  }

  Widget _buildUpdatesBanner(int updateCount, {required bool isMobile}) {
    final colors = context.colors;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;

    final infoRow = Row(
      children: [
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: amberAccent.withValues(alpha: 0.2),
            shape: BoxShape.circle,
          ),
          child: Icon(
            Icons.system_update_alt,
            color: amberAccent,
            size: 20,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.l10n.marketplaceUpdatesAvailableBanner(updateCount),
                style: TextStyle(
                  color: amberAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                context.l10n.marketplaceUpdatesAvailableSubtitle,
                style: TextStyle(
                  color: colors.isDark ? Colors.amber[200] : Colors.amber[900],
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ],
    );

    final updateAllButton = GenericFilledButton.icon(
      onPressed: _isUpdatingAll ? null : _updateAll,
      backgroundColor: Colors.amber[700],
      foregroundColor: Colors.black,
      visualDensity: VisualDensity.compact,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      icon: _isUpdatingAll
          ? const WispSpinner(size: 14, strokeWidth: 2, color: Colors.black)
          : const Icon(Icons.download, size: 16),
      label: Text(
        context.l10n.marketplaceUpdateAll,
        style: const TextStyle(fontWeight: FontWeight.bold),
      ),
    );

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isMobile ? 14 : 16,
        vertical: 14,
      ),
      decoration: BoxDecoration(
        color: amberAccent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: amberAccent.withValues(alpha: 0.4),
          width: 1.2,
        ),
      ),
      child: isMobile
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                infoRow,
                const SizedBox(height: 12),
                updateAllButton,
              ],
            )
          : Row(
              children: [
                Expanded(child: infoRow),
                const SizedBox(width: 12),
                updateAllButton,
              ],
            ),
    );
  }

  Future<void> _toggleCartridgeEnabled(
    CartridgePackage pkg,
    bool val,
    PreferencesProvider prefs,
  ) async {
    final disabledDeps = <({String id, String type})>[];
    if (!val) {
      final activeDependents =
          await CartridgeDependencyValidator.getActiveDependentsOf(
            type: pkg.type,
            id: pkg.id,
            preferences: prefs,
          );
      if (activeDependents.isNotEmpty && mounted) {
        final proceed = await showDialog<bool>(
          context: context,
          builder: (ctx) {
            final dialogColors = ctx.colors;
            return AlertDialog(
              backgroundColor: dialogColors.surfaceElevated,
              title: Text(
                ctx.l10n.marketplaceDisableTitle(pkg.name),
                style: TextStyle(color: dialogColors.textPrimary),
              ),
              content: Text(
                ctx.l10n.marketplaceDisableDepsBody(
                  pkg.name,
                  activeDependents
                      .map(
                        (d) =>
                            '• ${d.name} (${_localizedCartridgeType(context.l10n, d.type)})',
                      )
                      .join('\n'),
                ),
                style: TextStyle(color: dialogColors.textSecondary),
              ),
              actions: [
                GenericTextButton(
                  onPressed: () => Navigator.of(ctx).pop(false),
                  child: Text(
                    ctx.l10n.commonCancel,
                    style: TextStyle(color: dialogColors.textSecondary),
                  ),
                ),
                GenericFilledButton(
                  backgroundColor: Colors.red[700],
                  foregroundColor: Colors.white,
                  onPressed: () => Navigator.of(ctx).pop(true),
                  child: Text(ctx.l10n.marketplaceDisableAll),
                ),
              ],
            );
          },
        );
        if (proceed != true) return;
        for (final dep in activeDependents) {
          await prefs.setCartridgeEnabled(dep.id, false, type: dep.type);
          disabledDeps.add((id: dep.id, type: dep.type));
        }
      }
    }
    await prefs.setCartridgeEnabled(pkg.id, val, type: pkg.type);
    _repoService.updateCachedPackageEnabled(pkg.id, pkg.type, val);
    for (final dep in disabledDeps) {
      _repoService.updateCachedPackageEnabled(dep.id, dep.type, false);
    }
    if (!mounted) return;
    setState(() {
      _packages = _packages.map((p) {
        if (p.id == pkg.id && p.type == pkg.type) {
          return p.copyWith(isEnabled: val);
        }
        if (disabledDeps.any((d) => d.id == p.id && d.type == p.type)) {
          return p.copyWith(isEnabled: false);
        }
        return p;
      }).toList();
    });
  }

  Widget _buildCartridgeIconBox(
    BuildContext context,
    CartridgePackage pkg,
    Color primaryColor,
    Color amberAccent,
  ) {
    final colors = context.colors;
    final hasUpdate = pkg.hasUpdate;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: (hasUpdate ? amberAccent : primaryColor)
                .withValues(alpha: 0.15),
            borderRadius: BorderRadius.circular(10),
          ),
          alignment: Alignment.center,
          child: CartridgeIcon(
            cartridgeId: pkg.id,
            type: pkg.type,
            packagePath: pkg.path,
            repoId: pkg.repoId,
            remoteIconUrl: pkg.remoteIconUrl,
            size: 24,
            fallbackIcon: pkg.type == 'lyrics'
                ? Icons.mic
                : pkg.type == 'auth'
                ? Icons.vpn_key
                : pkg.type == 'audio'
                ? Icons.graphic_eq
                : pkg.type == 'scrobbling'
                ? Icons.history
                : pkg.type == 'handoff'
                ? Icons.cast_connected
                : Icons.extension,
            color: hasUpdate ? amberAccent : primaryColor,
          ),
        ),
        if (hasUpdate)
          Positioned(
            top: -3,
            right: -3,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: amberAccent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: colors.surface,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildVersionChip(BuildContext context, CartridgePackage pkg) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: colors.surfaceSubtle,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        pkg.isInstalledFromThisRepo
            ? 'v${pkg.installedVersion ?? pkg.version}'
            : 'v${pkg.version}',
        style: TextStyle(fontSize: 11, color: colors.textSecondary),
      ),
    );
  }

  Widget _buildUpdateChip(CartridgePackage pkg, Color amberAccent) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: amberAccent.withValues(alpha: 0.2),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: amberAccent.withValues(alpha: 0.5)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.arrow_upward, size: 10, color: amberAccent),
          const SizedBox(width: 2),
          Text(
            context.l10n.marketplaceVersionAvailable(pkg.version),
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: amberAccent,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRepoVersionChip(BuildContext context, CartridgePackage pkg) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: Colors.blue.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.blue.withValues(alpha: 0.4)),
      ),
      child: Text(
        context.l10n.marketplaceRepoVersion(pkg.version),
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: colors.isDark ? Colors.blue[200] : Colors.blue[800],
        ),
      ),
    );
  }

  Widget _buildRepoProvenanceChip(
    BuildContext context,
    CartridgePackage pkg,
  ) {
    final colors = context.colors;
    final color = pkg.isOfficial ? Colors.green : Colors.orange;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: colors.isDark ? 0.16 : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            pkg.isOfficial ? Icons.verified_outlined : Icons.public,
            size: 10,
            color: colors.isDark ? color[200] : color[800],
          ),
          const SizedBox(width: 3),
          Text(
            pkg.isOfficial ? context.l10n.marketplaceOfficial : pkg.repoName,
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: colors.isDark ? color[200] : color[800],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCartridgeCard(
    CartridgePackage pkg,
    Color primaryColor, {
    required bool isMobile,
  }) {
    final isBusy = _busyCartridgeKeys.contains(pkg.catalogKey);
    final prefs = context.read<PreferencesProvider>();
    final colors = context.colors;
    final amberAccent = colors.isDark ? Colors.amber : Colors.amber[800]!;
    final hasUpdate = pkg.hasUpdate;
    final isInstalledHere = pkg.isInstalledFromThisRepo;
    final isInstalledElsewhere = pkg.isInstalledFromDifferentRepo;
    final showRepoChip =
        !hasUpdate &&
        isInstalledHere &&
        pkg.installedVersion != null &&
        CartridgePackage.isNewerVersion(pkg.installedVersion!, pkg.version);

    Widget buildActionButton({required bool fullWidth}) {
      if (!pkg.isCompatible) {
        return Tooltip(
          message: context.l10n.marketplaceRequiresShort(
            pkg.minAppVersion ?? '',
          ),
          child: GenericFilledButton.icon(
            onPressed: null,
            backgroundColor: colors.surfaceSubtle,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            icon: const Icon(Icons.block, size: 16),
            label: Text(context.l10n.marketplaceIncompatible),
          ),
        );
      }

      if (isInstalledElsewhere) {
        final btn = GenericFilledButton.icon(
          onPressed: () => _installOrUpdate(pkg),
          backgroundColor: Colors.orange[700],
          foregroundColor: Colors.white,
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          icon: const Icon(Icons.swap_horiz, size: 16),
          label: Text(context.l10n.marketplaceSwitch),
        );
        return fullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
      }

      final btn = GenericFilledButton.icon(
        onPressed: () => _installOrUpdate(pkg),
        backgroundColor: primaryColor,
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        icon: const Icon(Icons.download, size: 16),
        label: Text(context.l10n.marketplaceInstall),
      );
      return fullWidth ? SizedBox(width: double.infinity, child: btn) : btn;
    }

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(isMobile ? 14 : 16),
        border: Border.all(
          color: hasUpdate
              ? amberAccent.withValues(alpha: 0.7)
              : colors.borderSubtle,
          width: hasUpdate ? 1.5 : 1.0,
        ),
      ),
      padding: EdgeInsets.all(isMobile ? 14 : 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildCartridgeIconBox(context, pkg, primaryColor, amberAccent),
              SizedBox(width: isMobile ? 12 : 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (isMobile) ...[
                      Text(
                        pkg.name,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                          color: colors.textPrimary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            context.l10n.marketplaceByAuthor(pkg.author),
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.textMuted,
                            ),
                          ),
                          _buildVersionChip(context, pkg),
                          _buildRepoProvenanceChip(context, pkg),
                          if (hasUpdate)
                            _buildUpdateChip(pkg, amberAccent)
                          else if (showRepoChip)
                            _buildRepoVersionChip(context, pkg),
                        ],
                      ),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            pkg.name,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: colors.textPrimary,
                            ),
                          ),
                          _buildVersionChip(context, pkg),
                          _buildRepoProvenanceChip(context, pkg),
                          if (hasUpdate)
                            _buildUpdateChip(pkg, amberAccent)
                          else if (showRepoChip)
                            _buildRepoVersionChip(context, pkg),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        context.l10n.marketplaceByAuthor(pkg.author),
                        style: TextStyle(fontSize: 12, color: colors.textMuted),
                      ),
                    ],
                  ],
                ),
              ),
              if (!isMobile) ...[
                const SizedBox(width: 12),
                if (isBusy)
                  const WispSpinner(size: 28, strokeWidth: 2)
                else if (!isInstalledHere)
                  buildActionButton(fullWidth: false)
                else if (hasUpdate)
                  GenericFilledButton.icon(
                    onPressed: () => _installOrUpdate(pkg),
                    backgroundColor: Colors.amber[700],
                    foregroundColor: Colors.black,
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    icon: const Icon(Icons.system_update_alt, size: 16),
                    label: Text(
                      context.l10n.marketplaceUpdate,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  )
                else
                  _buildCartridgeToggleRow(
                    pkg,
                    primaryColor,
                    prefs,
                    isMobile: false,
                  ),
              ],
            ],
          ),
          SizedBox(height: isMobile ? 10 : 12),
          Text(
            pkg.description,
            style: TextStyle(
              fontSize: 13,
              color: colors.textSecondary,
              height: 1.35,
            ),
            maxLines: isMobile ? 3 : null,
            overflow: isMobile ? TextOverflow.ellipsis : null,
          ),
          SizedBox(height: isMobile ? 10 : 12),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _buildBadge(
                _localizedCartridgeType(context.l10n, pkg.type).toUpperCase(),
                Colors.blueGrey,
              ),
              _buildBadge(
                context.l10n.marketplacePriorityBadge(pkg.priority),
                Colors.deepPurple,
              ),
              if (!pkg.isCompatible && pkg.minAppVersion != null)
                _buildBadge(
                  context.l10n.marketplaceRequiresShort(pkg.minAppVersion!),
                  Colors.red,
                ),
              if (isInstalledElsewhere)
                _buildBadge(
                  context.l10n.marketplaceInstalledFrom(
                    pkg.installedRepoName ??
                        pkg.installedRepoId ??
                        context.l10n.marketplaceAnotherRepo,
                  ),
                  Colors.orange,
                ),
              ...pkg.supportedSyncModes.map(
                (mode) => _buildBadge(
                  switch (mode) {
                    'word' => context.l10n.lyricsWordSyncedShort,
                    'line' => context.l10n.lyricsLineSyncedShort,
                    'unsynced' => context.l10n.lyricsSyncUnsynced,
                    _ => mode,
                  },
                  mode == 'word'
                      ? Colors.teal
                      : mode == 'line'
                      ? Colors.indigo
                      : Colors.grey,
                ),
              ),
            ],
          ),
          if (isMobile) ...[
            const SizedBox(height: 12),
            Divider(height: 1, color: colors.borderSubtle),
            const SizedBox(height: 10),
            if (isBusy)
              Row(
                children: [
                  const WispSpinner(size: 18, strokeWidth: 2),
                  const SizedBox(width: 10),
                  Text(
                    hasUpdate
                        ? context.l10n.marketplaceUpdating
                        : context.l10n.marketplaceInstalling,
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
                ],
              )
            else if (!isInstalledHere)
              buildActionButton(fullWidth: true)
            else if (hasUpdate)
              Row(
                children: [
                  Expanded(
                    child: GenericFilledButton.icon(
                      onPressed: () => _installOrUpdate(pkg),
                      backgroundColor: Colors.amber[700],
                      foregroundColor: Colors.black,
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      icon: const Icon(Icons.system_update_alt, size: 16),
                      label: Text(
                        context.l10n.marketplaceUpdate,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GenericIconButton(
                    tooltip: context.l10n.marketplaceUninstall,
                    icon: Icon(
                      Icons.delete_outline,
                      color: colors.isDark ? Colors.redAccent : Colors.red[700],
                      size: 20,
                    ),
                    onPressed: () => _uninstall(pkg),
                  ),
                ],
              )
            else
              _buildCartridgeToggleRow(
                pkg,
                primaryColor,
                prefs,
                isMobile: true,
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildCartridgeToggleRow(
    CartridgePackage pkg,
    Color primaryColor,
    PreferencesProvider prefs, {
    required bool isMobile,
  }) {
    final colors = context.colors;
    final destructiveRed = colors.isDark ? Colors.redAccent : Colors.red[700]!;
    return Selector<PreferencesProvider, bool>(
      selector: (_, p) => p.isCartridgeEnabled(pkg.id, type: pkg.type),
      builder: (context, isEnabled, _) {
        if (!isMobile) {
          return Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GenericSwitch(
                value: isEnabled,
                onChanged: (val) => _toggleCartridgeEnabled(pkg, val, prefs),
              ),
              GenericIconButton(
                tooltip: context.l10n.marketplaceUninstall,
                icon: Icon(
                  Icons.delete_outline,
                  color: destructiveRed,
                  size: 20,
                ),
                onPressed: () => _uninstall(pkg),
              ),
            ],
          );
        }

        return Row(
          children: [
            GenericSwitch(
              value: isEnabled,
              onChanged: (val) => _toggleCartridgeEnabled(pkg, val, prefs),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                isEnabled
                    ? context.l10n.marketplaceEnabled
                    : context.l10n.marketplaceDisabled,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: isEnabled ? colors.textPrimary : colors.textMuted,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            GenericTextButton.icon(
              onPressed: () => _uninstall(pkg),
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(
                horizontal: 8,
                vertical: 6,
              ),
              icon: Icon(
                Icons.delete_outline,
                color: destructiveRed,
                size: 18,
              ),
              label: Text(
                context.l10n.marketplaceUninstall,
                style: TextStyle(
                  color: destructiveRed,
                  fontSize: 12,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildBadge(String label, MaterialColor color) {
    final isDark = context.colors.isDark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: isDark ? color[200] : color[800],
        ),
      ),
    );
  }

  void _showPriorityOrderDialog(BuildContext context) {
    showDialog(
      context: context,
      builder: (ctx) => _CartridgePriorityDialog(
        packages: _packages.where((p) => p.isInstalled).toList(),
      ),
    );
  }
}

class _InstallReviewDialog extends StatefulWidget {
  final CartridgeInstallPlan plan;
  final bool canOfferTrustRepo;

  const _InstallReviewDialog({
    required this.plan,
    required this.canOfferTrustRepo,
  });

  @override
  State<_InstallReviewDialog> createState() => _InstallReviewDialogState();
}

class _InstallReviewDialogState extends State<_InstallReviewDialog> {
  bool _trustRepo = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final plan = widget.plan;
    final target = plan.target;
    final deps = plan.packagesToInstall
        .where((p) => p.packageKey != target.packageKey)
        .toList();

    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      title: Row(
        children: [
          Icon(
            Icons.security_rounded,
            color: colors.isDark ? Colors.orange[300] : Colors.orange[800],
            size: 22,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              plan.replacements.isNotEmpty
                  ? context.l10n.marketplaceReviewSwitchTitle(target.name)
                  : context.l10n.marketplaceReviewInstallTitle(target.name),
              style: TextStyle(color: colors.textPrimary, fontSize: 17),
            ),
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: WispSingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.orange.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: Colors.orange.withValues(alpha: 0.4),
                  ),
                ),
                child: Text(
                  context.l10n.marketplaceReviewWarning,
                  style: TextStyle(
                    fontSize: 12,
                    color: colors.textPrimary,
                    height: 1.35,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                context.l10n.marketplaceReviewAuthor(target.author),
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
              const SizedBox(height: 3),
              Text(
                context.l10n.marketplaceReviewRepo(
                  target.repoName,
                  target.isOfficial
                      ? context.l10n.marketplaceOfficial
                      : context.l10n.marketplaceThirdParty,
                ),
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
              const SizedBox(height: 3),
              Text(
                context.l10n.marketplaceReviewVersion(target.version),
                style: TextStyle(fontSize: 13, color: colors.textSecondary),
              ),
              if (target.service != null && target.service!.isNotEmpty) ...[
                const SizedBox(height: 3),
                Text(
                  context.l10n.marketplaceReviewVault(target.service!),
                  style: TextStyle(fontSize: 13, color: colors.textSecondary),
                ),
              ],
              if (deps.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  context.l10n.marketplaceReviewDeps,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.textPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                for (final dep in deps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 2),
                    child: Text(
                      context.l10n.marketplaceDepFromRepo(
                        dep.name,
                        dep.packageKey,
                        dep.version,
                        dep.repoName,
                      ),
                      style: TextStyle(
                        fontSize: 12,
                        color: colors.textSecondary,
                      ),
                    ),
                  ),
              ],
              if (plan.externalReposToAdd.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  context.l10n.marketplaceReviewExternalRepos,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.isDark
                        ? Colors.orange[300]
                        : Colors.orange[800],
                  ),
                ),
                const SizedBox(height: 4),
                for (final repo in plan.externalReposToAdd)
                  Text(
                    '• ${repo.shortLocation}',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
              ],
              if (plan.replacements.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  context.l10n.marketplaceReviewReplacements,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.isDark
                        ? Colors.orange[300]
                        : Colors.orange[800],
                  ),
                ),
                const SizedBox(height: 4),
                for (final rep in plan.replacements)
                  Text(
                    '• ${rep.nextPackage.packageKey}: ${rep.previousRepoName} (v${rep.previousVersion ?? "?"}) -> ${rep.nextPackage.repoName} (v${rep.nextPackage.version})',
                    style: TextStyle(fontSize: 12, color: colors.textSecondary),
                  ),
              ],
              if (widget.canOfferTrustRepo) ...[
                const SizedBox(height: 10),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: _trustRepo,
                  onChanged: (val) => setState(() => _trustRepo = val ?? false),
                  title: Text(
                    context.l10n.marketplaceTrustRepoCheckbox(target.repoName),
                    style: TextStyle(fontSize: 12.5, color: colors.textPrimary),
                  ),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        GenericTextButton(
          onPressed: () => Navigator.of(context).pop((
            confirmed: false,
            trustRepo: false,
          )),
          child: Text(
            context.l10n.commonCancel,
            style: TextStyle(color: colors.textSecondary),
          ),
        ),
        GenericFilledButton(
          onPressed: () => Navigator.of(context).pop((
            confirmed: true,
            trustRepo: _trustRepo,
          )),
          child: Text(
            plan.replacements.isNotEmpty
                ? context.l10n.marketplaceSwitchAndInstall
                : context.l10n.marketplaceInstall,
            style: TextStyle(color: Theme.of(context).colorScheme.onPrimary),
          ),
        ),
      ],
    );
  }
}

class _RepositoriesManagerDialog extends StatefulWidget {
  final Map<String, String> repoErrors;

  const _RepositoriesManagerDialog({required this.repoErrors});

  @override
  State<_RepositoriesManagerDialog> createState() =>
      _RepositoriesManagerDialogState();
}

class _RepositoriesManagerDialogState
    extends State<_RepositoriesManagerDialog> {
  final TextEditingController _inputController = TextEditingController();
  String? _inputError;

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _handleAddRepository() async {
    final raw = _inputController.text.trim();
    CartridgeRepository parsed;
    try {
      parsed = CartridgeRepository.parseUserInput(raw);
    } on FormatException catch (e) {
      setState(() => _inputError = e.message);
      return;
    }

    final prefs = context.read<PreferencesProvider>();
    if (prefs.cartridgeRepositories.any((r) => r.id == parsed.id)) {
      setState(() => _inputError = context.l10n.marketplaceRepoAlreadyAdded);
      return;
    }
    setState(() => _inputError = null);

    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final dialogColors = ctx.colors;
        return AlertDialog(
          backgroundColor: dialogColors.surfaceElevated,
          title: Text(
            ctx.l10n.marketplaceAddThirdPartyRepoTitle,
            style: TextStyle(color: dialogColors.textPrimary),
          ),
          content: Text(
            ctx.l10n.marketplaceAddThirdPartyRepoBody(parsed.shortLocation),
            style: TextStyle(color: dialogColors.textSecondary, fontSize: 13),
          ),
          actions: [
            GenericTextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(
                ctx.l10n.commonCancel,
                style: TextStyle(color: dialogColors.textSecondary),
              ),
            ),
            GenericFilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(
                ctx.l10n.marketplaceAddRepository,
                style: TextStyle(
                  color: Theme.of(ctx).colorScheme.onPrimary,
                ),
              ),
            ),
          ],
        );
      },
    );

    if (confirm == true && mounted) {
      await prefs.addCartridgeRepository(parsed);
      _inputController.clear();
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final repos = context.select<
      PreferencesProvider,
      List<CartridgeRepository>
    >((p) => p.cartridgeRepositories);

    return Dialog(
      backgroundColor: colors.surfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.marketplaceRepositoriesTitle,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  GenericIconButton(
                    icon: Icon(Icons.close, color: colors.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.marketplaceRepositoriesSubtitle,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: _inputController,
                      style: TextStyle(color: colors.textPrimary, fontSize: 13),
                      decoration: InputDecoration(
                        hintText: context.l10n.marketplaceRepositoriesHint,
                        hintStyle: TextStyle(color: colors.textMuted, fontSize: 12),
                        errorText: _inputError,
                        filled: true,
                        fillColor: colors.inputFill,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: BorderSide.none,
                        ),
                      ),
                      onSubmitted: (_) => _handleAddRepository(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  GenericFilledButton(
                    onPressed: _handleAddRepository,
                    child: Text(context.l10n.marketplaceAdd),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: WispListView.separated(
                  itemCount: repos.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (ctx, index) {
                    final repo = repos[index];
                    final error = widget.repoErrors[repo.id];
                    return Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surface,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: colors.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            repo.isOfficial ? Icons.verified : Icons.public,
                            size: 20,
                            color: repo.isOfficial
                                ? (colors.isDark
                                      ? Colors.greenAccent
                                      : Colors.green[700])
                                : colors.textSecondary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        repo.displayLabel,
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w600,
                                          color: colors.textPrimary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (repo.isOfficial) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        ctx.l10n.marketplaceOfficial,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: colors.isDark
                                              ? Colors.green[400]
                                              : Colors.green[700],
                                        ),
                                      ),
                                    ] else if (repo.isTrusted) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        ctx.l10n.marketplaceTrusted,
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.bold,
                                          color: colors.isDark
                                              ? Colors.blue[300]
                                              : Colors.blue[700],
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                Text(
                                  repo.shortLocation,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.textMuted,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (error != null)
                                  Text(
                                    error,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: colors.isDark
                                          ? Colors.redAccent
                                          : Colors.red[700],
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                              ],
                            ),
                          ),
                          if (!repo.isOfficial) ...[
                            GenericIconButton(
                              tooltip: repo.isTrusted
                                  ? ctx.l10n.marketplaceRevokeTrust
                                  : ctx.l10n.marketplaceMarkTrusted,
                              icon: Icon(
                                repo.isTrusted
                                    ? Icons.verified_user
                                    : Icons.verified_user_outlined,
                                size: 18,
                                color: repo.isTrusted
                                    ? (colors.isDark
                                          ? Colors.blue[300]
                                          : Colors.blue[700])
                                    : colors.textMuted,
                              ),
                              onPressed: () => context
                                  .read<PreferencesProvider>()
                                  .setCartridgeRepositoryTrusted(
                                    repo.id,
                                    !repo.isTrusted,
                                  ),
                            ),
                            GenericSwitch(
                              value: repo.isEnabled,
                              onChanged: (val) => context
                                  .read<PreferencesProvider>()
                                  .setCartridgeRepositoryEnabled(repo.id, val),
                            ),
                            GenericIconButton(
                              tooltip: ctx.l10n.marketplaceRemoveRepo,
                              icon: Icon(
                                Icons.delete_outline,
                                color: colors.isDark
                                    ? Colors.redAccent
                                    : Colors.red[700],
                                size: 18,
                              ),
                              onPressed: () => context
                                  .read<PreferencesProvider>()
                                  .removeCartridgeRepository(repo.id),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CartridgePriorityDialog extends StatefulWidget {
  final List<CartridgePackage> packages;

  const _CartridgePriorityDialog({required this.packages});

  @override
  State<_CartridgePriorityDialog> createState() =>
      _CartridgePriorityDialogState();
}

class _CartridgePriorityDialogState extends State<_CartridgePriorityDialog>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final isMobile = context.isCompactWidth;
    return Dialog(
      backgroundColor: colors.surfaceElevated,
      insetPadding: isMobile
          ? const EdgeInsets.symmetric(horizontal: 16, vertical: 24)
          : const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 500, maxHeight: 550),
        child: Padding(
          padding: EdgeInsets.all(isMobile ? 16 : 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.l10n.marketplacePriorityTitle,
                      style: TextStyle(
                        fontSize: isMobile ? 16 : 18,
                        fontWeight: FontWeight.bold,
                        color: colors.textPrimary,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  GenericIconButton(
                    icon: Icon(Icons.close, color: colors.textSecondary),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                context.l10n.marketplacePrioritySubtitle,
                style: TextStyle(fontSize: 12, color: colors.textSecondary),
              ),
              const SizedBox(height: 12),
              TabBar(
                controller: _tabController,
                indicatorColor: Theme.of(context).colorScheme.primary,
                tabs: isMobile
                    ? [
                        Tab(text: context.l10n.marketplaceFilterMetadata),
                        Tab(text: context.l10n.marketplaceFilterAudio),
                        Tab(text: context.l10n.marketplaceFilterLyrics),
                      ]
                    : [
                        Tab(text: context.l10n.marketplaceTabMetadataLong),
                        Tab(text: context.l10n.marketplaceTabAudioLong),
                        Tab(text: context.l10n.marketplaceTabLyricsLong),
                      ],
              ),
              const SizedBox(height: 12),
              Expanded(
                child: TabBarView(
                  controller: _tabController,
                  children: [
                    _buildOrderTab('metadata'),
                    _buildOrderTab('audio'),
                    _buildOrderTab('lyrics'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildOrderTab(String type) {
    final customOrder = context.select<PreferencesProvider, List<String>>(
      (p) => p.getCartridgeOrder(type),
    );
    final prefs = context.read<PreferencesProvider>();

    final List<_CartridgePriorityItem> items = [];
    final seenIds = <String>{};

    for (final p in widget.packages.where((p) => p.type == type)) {
      final id = p.id.toLowerCase();
      seenIds.add(id);
      items.add(
        _CartridgePriorityItem(
          id: id,
          name: p.name,
          type: p.type,
          priority: p.priority,
          uniqueKey: p.packageKey,
        ),
      );
    }

    if (type == 'metadata') {
      try {
        final cartridges = context.select<MetadataManager, List<dynamic>>(
          (m) => m.allCartridges,
        );
        for (final cartridge in cartridges) {
          final id = cartridge.cartridgeId.toLowerCase();
          if (!seenIds.contains(id)) {
            seenIds.add(id);
            items.add(
              _CartridgePriorityItem(
                id: id,
                name: cartridge.displayName.isNotEmpty
                    ? cartridge.displayName
                    : cartridge.name,
                type: 'metadata',
                priority: 50,
                uniqueKey: 'metadata/$id',
              ),
            );
          }
        }
      } catch (_) {}

      if (!seenIds.contains('youtube')) {
        seenIds.add('youtube');
        items.add(
          const _CartridgePriorityItem(
            id: 'youtube',
            name: 'YouTube',
            type: 'metadata',
            priority: 50,
            uniqueKey: 'metadata/youtube',
          ),
        );
      }
    }

    if (type == 'audio') {
      try {
        final audioManager = AudioSourceManager.instance;
        for (final source in audioManager.allSources) {
          final id = source.id.toLowerCase();
          if (!seenIds.contains(id)) {
            seenIds.add(id);
            items.add(
              _CartridgePriorityItem(
                id: id,
                name: source.name,
                type: 'audio',
                priority: source.priority,
                uniqueKey: 'audio/$id',
              ),
            );
          }
        }
      } catch (_) {}
    }

    if (items.isEmpty) {
      return Center(
        child: Text(
          context.l10n.marketplaceNoInstalledOfType(
            _localizedCartridgeType(context.l10n, type),
          ),
          style: TextStyle(color: context.colors.textSecondary),
        ),
      );
    }

    items.sort((a, b) {
      if (customOrder.isNotEmpty) {
        final aIdx = customOrder.indexOf(a.id.toLowerCase());
        final bIdx = customOrder.indexOf(b.id.toLowerCase());
        if (aIdx != -1 && bIdx != -1) return aIdx.compareTo(bIdx);
        if (aIdx != -1) return -1;
        if (bIdx != -1) return 1;
      }
      return b.priority.compareTo(a.priority);
    });

    return Column(
      children: [
        Expanded(
          child: ReorderableListView.builder(
            buildDefaultDragHandles: false,
            itemCount: items.length,
            onReorderItem: (oldIndex, newIndex) {
              final list = List<_CartridgePriorityItem>.from(items);
              final moved = list.removeAt(oldIndex);
              list.insert(newIndex, moved);
              final newOrder = list.map((p) => p.id.toLowerCase()).toList();
              prefs.setCartridgeOrder(type, newOrder);
              if (type == 'audio') {
                try {
                  context.read<WispAudioHandler>().invalidatePrefetchedSources();
                } catch (_) {}
              }
            },
            itemBuilder: (context, index) {
              final item = items[index];
              final isActive = index == 0;
              final colors = context.colors;
              return Container(
                key: ValueKey(item.uniqueKey),
                margin: const EdgeInsets.symmetric(vertical: 4),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: isActive
                        ? Colors.green.withValues(alpha: 0.6)
                        : colors.borderSubtle,
                  ),
                ),
                child: ListTile(
                  dense: true,
                  leading: CartridgeIcon(
                    cartridgeId: item.id,
                    type: item.type,
                    size: 22,
                    fallbackIcon: type == 'lyrics'
                        ? Icons.mic
                        : type == 'audio'
                        ? Icons.graphic_eq
                        : Icons.extension,
                  ),
                  title: Text(
                    item.name,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  subtitle: Text(
                    isActive
                        ? context.l10n.marketplaceActivePrimary
                        : context.l10n.marketplaceFallbackIndex(index),
                    style: TextStyle(
                      fontSize: 11,
                      color: isActive
                          ? (colors.isDark
                                ? Colors.greenAccent
                                : Colors.green[700])
                          : colors.textMuted,
                      fontWeight: isActive ? FontWeight.bold : FontWeight.normal,
                    ),
                  ),
                  trailing: ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: Icon(Icons.drag_handle, color: colors.textMuted),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (customOrder.isNotEmpty)
          Align(
            alignment: Alignment.centerRight,
            child: GenericTextButton.icon(
              icon: const Icon(Icons.restore, size: 14),
              label: Text(
                context.l10n.marketplaceResetDefaults,
                style: const TextStyle(fontSize: 12),
              ),
              onPressed: () {
                prefs.resetCartridgeOrder(type);
                if (type == 'audio') {
                  try {
                    context
                        .read<WispAudioHandler>()
                        .invalidatePrefetchedSources();
                  } catch (_) {}
                }
              },
            ),
          ),
      ],
    );
  }
}

class _CartridgePriorityItem {
  final String id;
  final String name;
  final String type;
  final int priority;
  final String uniqueKey;

  const _CartridgePriorityItem({
    required this.id,
    required this.name,
    required this.type,
    required this.priority,
    required this.uniqueKey,
  });
}
