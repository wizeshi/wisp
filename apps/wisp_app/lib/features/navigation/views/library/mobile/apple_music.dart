// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/library/state/library_folders.dart';
import 'package:wisp/features/library/state/library_state.dart';
import 'package:wisp/features/navigation/shell/navigation_state.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/layout/mobile_bottom_padding.dart';
import '../view.dart';

extension MobileAppleMusicLibraryStyle on LibraryTabViewState {
  Widget buildMobileAppleMusicLibraryView(
    BuildContext context,
    LibraryFolderState folderState,
    LibraryState library,
    double padding,
  ) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;

    Widget buildCategoryRow(LibraryView tab, String label, IconData icon) {
      final isSelected = selectedTab == tab;
      return InkWell(
        onTap: () => toggleTab(tab),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
          color: isSelected
              ? primary.withValues(alpha: 0.12)
              : Colors.transparent,
          child: Row(
            children: [
              Icon(icon, color: primary, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
                    color: isSelected ? primary : colors.textPrimary,
                  ),
                ),
              ),
              Icon(
                CupertinoIcons.chevron_forward,
                size: 16,
                color: colors.textMuted,
              ),
            ],
          ),
        ),
      );
    }

    return SafeArea(
      bottom: false,
      child: RefreshIndicator(
        onRefresh: () => forceRefresh(),
        child: WispCustomScrollView(
          key: ValueKey('library-apple-mobile-${selectedTab.name}'),
          controller: scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        context.l10n.libraryTitle,
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    buildLibraryCartridgeSelector(context),
                    buildHabitsButton(context, isMobile: true),
                    buildReactiveSortMenuButton(isMobile: true),
                    buildCreateMenuButton(isMobile: true),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(child: buildRefreshingIndicator()),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Divider(height: 1, color: colors.borderSubtle),
                  buildCategoryRow(
                    LibraryView.playlists,
                    context.l10n.libraryPlaylists,
                    CupertinoIcons.music_note_list,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 56),
                    child: Divider(height: 1, color: colors.borderSubtle),
                  ),
                  buildCategoryRow(
                    LibraryView.albums,
                    context.l10n.libraryAlbums,
                    CupertinoIcons.square_stack,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 56),
                    child: Divider(height: 1, color: colors.borderSubtle),
                  ),
                  buildCategoryRow(
                    LibraryView.artists,
                    context.l10n.libraryArtists,
                    CupertinoIcons.music_mic,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 56),
                    child: Divider(height: 1, color: colors.borderSubtle),
                  ),
                  buildCategoryRow(
                    LibraryView.podcasts,
                    context.l10n.libraryPodcasts,
                    CupertinoIcons.mic_fill,
                  ),
                  Divider(height: 1, color: colors.borderSubtle),
                ],
              ),
            ),
            buildReactiveEntriesBody((ctx, lib, folders, entries) {
              if (errorMessage != null && entries.isEmpty) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: buildErrorWidget(errorMessage!, () => forceRefresh()),
                );
              }
              if (lib.isLoading && entries.isEmpty) {
                return const SliverFillRemaining(
                  hasScrollBody: false,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (entries.isEmpty) {
                return SliverFillRemaining(
                  hasScrollBody: false,
                  child: buildEmptyState(emptyMessageFor(selectedTab)),
                );
              }
              return SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                sliver: SliverGrid(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.78,
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) =>
                        buildGridCardForEntry(context, entries[index]),
                    childCount: entries.length,
                  ),
                ),
              );
            }),
            const MobileBottomPaddingSliver(extra: 16),
          ],
        ),
      ),
    );
  }
}
