// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/navigation/views/list/view.dart'
    show SharedListType;
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Displays new releases (albums/singles/episodes) from followed artists and shows.
class WhatsNewSheet extends StatefulWidget {
  final VoidCallback? onMarkedSeen;

  const WhatsNewSheet({super.key, this.onMarkedSeen});

  static Future<void> show(
    BuildContext context, {
    VoidCallback? onMarkedSeen,
  }) {
    final colors = context.colors;
    if (isMobilePlatform) {
      return showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (_) => FractionallySizedBox(
          heightFactor: 0.8,
          child: WhatsNewSheet(onMarkedSeen: onMarkedSeen),
        ),
      );
    }
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => Dialog(
        backgroundColor: colors.surfaceElevated,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: SizedBox(
          width: 440,
          height: 540,
          child: WhatsNewSheet(onMarkedSeen: onMarkedSeen),
        ),
      ),
    );
  }

  @override
  State<WhatsNewSheet> createState() => _WhatsNewSheetState();
}

class _WhatsNewSheetState extends State<WhatsNewSheet> {
  List<WhatsNewItem> _items = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final metadata = context.read<MetadataManager>();
      final items = await metadata.getWhatsNewFeed(limit: 40);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
      final unreadIds = items
          .where((e) => e.isNew && e.id.isNotEmpty)
          .map((e) => e.id)
          .toList();
      if (unreadIds.isNotEmpty) {
        unawaited(
          metadata
              .markWhatsNewSeen(itemIds: unreadIds)
              .then((_) => widget.onMarkedSeen?.call())
              .catchError((_) {}),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  void _openItem(WhatsNewItem item) {
    Navigator.of(context).pop();
    final src = item.source.isNotEmpty ? item.source : null;
    if (item.type == 'episode') {
      AppNavigation.instance.openEpisode(
        context,
        episodeId: item.id,
        source: src,
      );
    } else if (item.type == 'show') {
      AppNavigation.instance.openShow(
        context,
        showId: item.id,
        source: src,
      );
    } else {
      AppNavigation.instance.openSharedList(
        context,
        id: item.id,
        type: SharedListType.album,
        initialTitle: item.title,
        initialThumbnailUrl: item.thumbnailUrl,
        source: src,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 10, 10),
          child: Row(
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 20,
                color: colors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  context.l10n.socialWhatsNew,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              GenericIconButton(
                tooltip: context.l10n.socialRefresh,
                onPressed: _loading ? null : _load,
                icon: Icon(
                  Icons.refresh_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
              GenericIconButton(
                tooltip: context.l10n.socialClose,
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(
                  Icons.close_rounded,
                  size: 18,
                  color: colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
        Divider(height: 1, color: colors.borderSubtle),
        Expanded(child: _buildBody(colors)),
      ],
    );
  }

  Widget _buildBody(WispColors colors) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                context.l10n.socialWhatsNewLoadError,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              GenericOutlinedButton(
                onPressed: _load,
                child: Text(context.l10n.commonRetry),
              ),
            ],
          ),
        ),
      );
    }
    if (_items.isEmpty) {
      return Center(
        child: Text(
          context.l10n.socialNoNewReleases,
          style: TextStyle(color: colors.textSecondary, fontSize: 13),
        ),
      );
    }
    final accent = Theme.of(context).colorScheme.primary;
    return WispListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) {
        final item = _items[index];
        final subtitleParts = <String>[
          if (item.subtitle.isNotEmpty) item.subtitle,
          if (item.type.isNotEmpty) item.type,
        ];
        return GenericRow(
          title: item.title,
          subtitle: subtitleParts.join(' • '),
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          playPosition: GenericRowPlayPosition.none,
          artwork: ArtworkThumbnail(
            source: ArtworkSource.fromUrl(item.thumbnailUrl),
            size: ArtworkSize.small,
            sizeOverride: 44,
            borderRadius: BorderRadius.circular(6),
            fallbackIcon: item.type == 'episode'
                ? Icons.podcasts_rounded
                : Icons.album_rounded,
          ),
          trailing: item.isNew
              ? Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(right: 4),
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                )
              : null,
          onTap: () => _openItem(item),
        );
      },
    );
  }
}
