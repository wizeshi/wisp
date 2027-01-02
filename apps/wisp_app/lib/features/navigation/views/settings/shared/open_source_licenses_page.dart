// Copyright © 2026 wizeshi

import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/legal/wisp_licenses.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/views/settings/shared/settings_actions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';
import 'package:wisp_assets/wisp_assets.dart';

/// Displays wisp's GPL-3.0-or-later legal notice and all registered third-party
/// open-source licenses with live search filtering.
class OpenSourceLicensesPage extends StatefulWidget {
  const OpenSourceLicensesPage({super.key});

  /// Pushes the [OpenSourceLicensesPage] onto the nearest navigator.
  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => const OpenSourceLicensesPage(),
      ),
    );
  }

  @override
  State<OpenSourceLicensesPage> createState() => _OpenSourceLicensesPageState();
}

class _PackageLicenseGroup {
  final String packageName;
  final List<LicenseEntry> entries;

  const _PackageLicenseGroup({
    required this.packageName,
    required this.entries,
  });
}

class _OpenSourceLicensesPageState extends State<OpenSourceLicensesPage> {
  final TextEditingController _searchController = TextEditingController();
  late final Future<List<_PackageLicenseGroup>> _licensesFuture;
  String _query = '';

  @override
  void initState() {
    super.initState();
    registerWispThirdPartyLicenses();
    _licensesFuture = _loadLicenseGroups();
    _searchController.addListener(_onSearchChanged);
  }

  @override
  void dispose() {
    _searchController.removeListener(_onSearchChanged);
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged() {
    final next = _searchController.text.trim().toLowerCase();
    if (next == _query) return;
    setState(() => _query = next);
  }

  Future<List<_PackageLicenseGroup>> _loadLicenseGroups() async {
    final grouped = SplayTreeMap<String, List<LicenseEntry>>(
      (a, b) => a.toLowerCase().compareTo(b.toLowerCase()),
    );

    await for (final entry in LicenseRegistry.licenses) {
      for (final package in entry.packages) {
        grouped.putIfAbsent(package, () => <LicenseEntry>[]).add(entry);
      }
    }

    return grouped.entries
        .map(
          (e) => _PackageLicenseGroup(packageName: e.key, entries: e.value),
        )
        .toList(growable: false);
  }

  void _openDetail(_PackageLicenseGroup group) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PackageLicenseDetailPage(group: group),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final l10n = context.l10n;
    final primary = Theme.of(context).colorScheme.primary;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          l10n.settingsLicensesTitle,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: FutureBuilder<List<_PackageLicenseGroup>>(
        future: _licensesFuture,
        builder: (context, snapshot) {
          final allGroups = snapshot.data ?? const <_PackageLicenseGroup>[];
          final filteredGroups = _query.isEmpty
              ? allGroups
              : allGroups
                    .where((g) => g.packageName.toLowerCase().contains(_query))
                    .toList(growable: false);

          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 820),
              child: CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _GplNoticeCard(
                            title: l10n.settingsLicensesGplNoticeTitle,
                            body: l10n.settingsLicensesGplNoticeBody,
                            actionLabel: l10n.settingsLicensesViewFullGpl,
                            onOpenFullLicense: () => launchExternalSettingsUrl(
                              '${WispInfo.github}/blob/main/LICENSE.md',
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextField(
                            controller: _searchController,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 14,
                            ),
                            decoration: InputDecoration(
                              hintText: l10n.settingsLicensesSearchHint,
                              hintStyle: TextStyle(color: colors.textMuted),
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 20,
                                color: colors.textMuted,
                              ),
                              suffixIcon: _query.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: l10n.commonClear,
                                      icon: Icon(
                                        Icons.close_rounded,
                                        size: 18,
                                        color: colors.textMuted,
                                      ),
                                      onPressed: () =>
                                          _searchController.clear(),
                                    ),
                              filled: true,
                              fillColor: colors.inputFill,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: colors.borderSubtle,
                                ),
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(
                                  color: colors.borderSubtle,
                                ),
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: BorderSide(color: primary),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    const SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(child: WispSpinner()),
                    )
                  else if (filteredGroups.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Text(
                          l10n.settingsLicensesNoResults,
                          style: TextStyle(
                            color: colors.textMuted,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        20,
                        4,
                        20,
                        bottomInset + 24,
                      ),
                      sliver: SliverList.separated(
                        itemCount: filteredGroups.length,
                        separatorBuilder: (_, _) => Divider(
                          height: 1,
                          thickness: 1,
                          color: colors.borderSubtle,
                        ),
                        itemBuilder: (context, index) {
                          final group = filteredGroups[index];
                          return Material(
                            color: colors.surface,
                            borderRadius: BorderRadius.vertical(
                              top: index == 0
                                  ? const Radius.circular(12)
                                  : Radius.zero,
                              bottom: index == filteredGroups.length - 1
                                  ? const Radius.circular(12)
                                  : Radius.zero,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _openDetail(group),
                              hoverColor: colors.hoverOverlay,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            group.packageName,
                                            style: TextStyle(
                                              color: colors.textPrimary,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            l10n.settingsLicensesCount(
                                              group.entries.length,
                                            ),
                                            style: TextStyle(
                                              color: colors.textSecondary,
                                              fontSize: 12.5,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 20,
                                      color: colors.textMuted,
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
              ),
            ),
          );
        },
      ),
    );
  }
}

class _GplNoticeCard extends StatelessWidget {
  final String title;
  final String body;
  final String actionLabel;
  final VoidCallback onOpenFullLicense;

  const _GplNoticeCard({
    required this.title,
    required this.body,
    required this.actionLabel,
    required this.onOpenFullLicense,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.gavel_rounded, size: 18, color: primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            body,
            style: TextStyle(
              color: colors.textSecondary,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 10),
          InkWell(
            borderRadius: BorderRadius.circular(6),
            onTap: onOpenFullLicense,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    actionLabel,
                    style: TextStyle(
                      color: primary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(Icons.open_in_new_rounded, size: 14, color: primary),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PackageLicenseDetailPage extends StatelessWidget {
  final _PackageLicenseGroup group;

  const _PackageLicenseDetailPage({required this.group});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: colors.canvas,
      appBar: AppBar(
        backgroundColor: colors.canvas,
        foregroundColor: colors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: Text(
          group.packageName,
          style: TextStyle(
            color: colors.textPrimary,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 820),
          child: WispListView(
            padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 24),
            children: [
              for (int i = 0; i < group.entries.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: Divider(
                      height: 1,
                      thickness: 1,
                      color: colors.borderSubtle,
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final paragraph in group.entries[i].paragraphs)
                        Padding(
                          padding: EdgeInsets.only(
                            left: paragraph.indent == LicenseParagraph.centeredIndent
                                ? 0
                                : paragraph.indent * 16.0,
                            bottom: 10,
                          ),
                          child: SelectableText(
                            paragraph.text,
                            textAlign:
                                paragraph.indent == LicenseParagraph.centeredIndent
                                ? TextAlign.center
                                : TextAlign.start,
                            style: TextStyle(
                              color: colors.textPrimary,
                              fontSize: 13,
                              height: 1.45,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
