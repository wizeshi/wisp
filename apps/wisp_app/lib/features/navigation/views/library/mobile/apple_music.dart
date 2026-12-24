// Copyright © 2026 wizeshi

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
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
    final entries = buildLibraryEntries(context);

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
                        'Library',
                        style: TextStyle(
                          fontSize: 34,
                          fontWeight: FontWeight.bold,
                          letterSpacing: -0.5,
                          color: colors.textPrimary,
                        ),
                      ),
                    ),
                    buildSortMenuButton(folderState, library, isMobile: true),
                    buildCreateMenuButton(isMobile: true),
                  ],
                ),
              ),
            ),
            if (library.isRefreshing)
              const SliverToBoxAdapter(
                child: SizedBox(
                  height: 2,
                  child: LinearProgressIndicator(minHeight: 2),
                ),
              ),
            SliverToBoxAdapter(
              child: Column(
                children: [
                  Divider(height: 1, color: colors.borderSubtle),
                  buildCategoryRow(
                    LibraryView.playlists,
                    'Playlists',
                    CupertinoIcons.music_note_list,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 56),
                    child: Divider(height: 1, color: colors.borderSubtle),
                  ),
                  buildCategoryRow(
                    LibraryView.albums,
                    'Albums',
                    CupertinoIcons.square_stack,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 56),
                    child: Divider(height: 1, color: colors.borderSubtle),
                  ),
                  buildCategoryRow(
                    LibraryView.artists,
                    'Artists',
                    CupertinoIcons.music_mic,
                  ),
                  Divider(height: 1, color: colors.borderSubtle),
                ],
              ),
            ),
            if (errorMessage != null && entries.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: buildErrorWidget(errorMessage!, () => forceRefresh()),
              )
            else if (library.isLoading && entries.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (entries.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: buildEmptyState(emptyMessageFor(selectedTab)),
              )
            else
              SliverPadding(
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
              ),
            const MobileBottomPaddingSliver(extra: 16),
          ],
        ),
      ),
    );
  }
}
