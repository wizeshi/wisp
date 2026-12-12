// Copyright © 2026 wizeshi

import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/logger.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/cache/cache_manager.dart';
import 'package:wisp/data/cache/metadata_cache.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/youtube/youtube_audio.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

class _CacheCategory {
  final String key;
  final String title;
  final String Function(AudioCacheManager cacheManager) subtitleBuilder;
  final IconData icon;

  const _CacheCategory({
    required this.key,
    required this.title,
    required this.subtitleBuilder,
    required this.icon,
  });
}

class CacheDeletionDialog extends StatefulWidget {
  final void Function(String message)? showSnackBar;
  final bool isBottomSheet;

  const CacheDeletionDialog({
    super.key,
    this.showSnackBar,
    this.isBottomSheet = false,
  });

  static Future<void> show(
    BuildContext context, {
    void Function(String message)? showSnackBar,
  }) {
    if (isMobilePlatform) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        isDismissible: true,
        enableDrag: true,
        backgroundColor: context.colors.surfaceElevated,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (_) => CacheDeletionDialog(
          showSnackBar: showSnackBar,
          isBottomSheet: true,
        ),
      );
    }

    return showDialog<void>(
      context: context,
      builder: (_) => CacheDeletionDialog(
        showSnackBar: showSnackBar,
        isBottomSheet: false,
      ),
    );
  }

  @override
  State<CacheDeletionDialog> createState() => _CacheDeletionDialogState();
}

class _CacheDeletionDialogState extends State<CacheDeletionDialog> {
  static final List<_CacheCategory> _categories = [
    _CacheCategory(
      key: 'auto_audio',
      title: 'Streaming Audio Cache',
      subtitleBuilder: (cm) =>
          'Cached while streaming · ${cm.autoCacheSizeMB} MB',
      icon: Icons.cached_rounded,
    ),
    _CacheCategory(
      key: 'user_audio',
      title: 'Offline Downloads',
      subtitleBuilder: (cm) =>
          'Saved offline tracks · ${cm.userDownloadsSizeMB} MB',
      icon: Icons.download_done_rounded,
    ),
    _CacheCategory(
      key: 'artwork',
      title: 'Artwork & Cover Images',
      subtitleBuilder: (_) => 'Album art and thumbnails',
      icon: Icons.image_outlined,
    ),
    _CacheCategory(
      key: 'lyrics',
      title: 'Lyrics & Sync Offsets',
      subtitleBuilder: (_) => 'Saved synced and plain lyrics',
      icon: Icons.lyrics_outlined,
    ),
    _CacheCategory(
      key: 'metadata',
      title: 'Metadata & Catalog Data',
      subtitleBuilder: (_) => 'Cached playlists and track info',
      icon: Icons.dataset_outlined,
    ),
    _CacheCategory(
      key: 'yt_link',
      title: 'YouTube Audio Match Cache',
      subtitleBuilder: (_) => 'Saved track-to-video matches',
      icon: Icons.link_rounded,
    ),
  ];

  late final Map<String, bool> _cacheDeleteEnabled;
  bool _isDeleting = false;

  @override
  void initState() {
    super.initState();
    _cacheDeleteEnabled = {
      for (final cat in _categories) cat.key: false,
    };
  }

  int get _selectedCount =>
      _cacheDeleteEnabled.values.where((selected) => selected).length;

  bool get _allSelected =>
      _cacheDeleteEnabled.values.every((selected) => selected);

  void _toggleSelectAll() {
    if (_isDeleting) return;
    final target = !_allSelected;
    setState(() {
      for (final key in _cacheDeleteEnabled.keys) {
        _cacheDeleteEnabled[key] = target;
      }
    });
  }

  Future<bool> _deleteCacheByType(String type) async {
    try {
      switch (type) {
        case 'auto_audio':
          await AudioCacheManager.instance.clearAutoCache();
          return true;

        case 'user_audio':
          await AudioCacheManager.instance.clearUserDownloads();
          return true;

        case 'artwork':
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
          await DefaultCacheManager().emptyCache();
          return true;

        case 'metadata':
          await MetadataCacheStore.instance.clearCartridge('spotify');
          await MetadataCacheStore.instance.clearCartridge('spotify_internal');
          await MetadataCacheStore.instance.clearCartridge('youtube');
          return true;

        case 'yt_link':
          await YouTubeCartridge.clearVideoIdCache();
          return true;

        case 'lyrics':
          if (!mounted) return false;
          await context.read<LyricsCartridge>().clearCache();
          return true;
      }
    } catch (e) {
      logger.e('[Views/Settings] Failed to delete $type cache: $e');
      return false;
    }
    return false;
  }

  Future<void> _handleDeleteSelected() async {
    if (_isDeleting || _selectedCount == 0) return;

    setState(() => _isDeleting = true);

    var hadFailure = false;
    for (final entry in _cacheDeleteEnabled.entries) {
      if (entry.value) {
        final success = await _deleteCacheByType(entry.key);
        if (!success) hadFailure = true;
      }
    }

    if (!mounted) return;
    final message = hadFailure
        ? 'Some selected caches could not be deleted.'
        : 'Selected caches cleared.';
    if (hadFailure) {
      context.showWarningAlert(message);
    } else {
      context.showSuccessAlert(message);
    }
    widget.showSnackBar?.call(message);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    if (widget.isBottomSheet) {
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: _buildContent(context),
      );
    }

    return Dialog(
      backgroundColor: colors.surfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 460,
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        child: _buildContent(context),
      ),
    );
  }

  Widget _buildContent(BuildContext context) {
    final colors = context.colors;
    final selectedCount = _selectedCount;
    final deleteLabel = selectedCount > 0
        ? 'Delete ($selectedCount)'
        : 'Delete';

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.isBottomSheet) ...[
          const SizedBox(height: 10),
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
        ],
        Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            widget.isBottomSheet ? 14 : 20,
            12,
            10,
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Clear cache',
                      style: TextStyle(
                        color: colors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Choose what to remove',
                      style: TextStyle(
                        color: colors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              GenericTextButton(
                onPressed: _isDeleting ? null : _toggleSelectAll,
                child: Text(
                  _allSelected ? 'Clear all' : 'Select all',
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        Flexible(
          child: ListenableBuilder(
            listenable: AudioCacheManager.instance,
            builder: (context, _) {
              final cacheManager = AudioCacheManager.instance;
              return WispSingleChildScrollView(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: _categories.map((cat) {
                    final isSelected = _cacheDeleteEnabled[cat.key] ?? false;
                    return _CacheCategoryRow(
                      icon: cat.icon,
                      title: cat.title,
                      subtitle: cat.subtitleBuilder(cacheManager),
                      isSelected: isSelected,
                      enabled: !_isDeleting,
                      onTap: () {
                        setState(() {
                          _cacheDeleteEnabled[cat.key] = !isSelected;
                        });
                      },
                    );
                  }).toList(growable: false),
                ),
              );
            },
          ),
        ),
        Divider(height: 1, thickness: 1, color: colors.borderSubtle),
        SafeArea(
          top: false,
          bottom: widget.isBottomSheet,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 20, 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                GenericTextButton(
                  onPressed: _isDeleting
                      ? null
                      : () => Navigator.of(context).pop(),
                  child: Text(
                    'Cancel',
                    style: TextStyle(color: colors.textSecondary),
                  ),
                ),
                const SizedBox(width: 8),
                GenericButton.filled(
                  onPressed: (!_isDeleting && selectedCount > 0)
                      ? _handleDeleteSelected
                      : null,
                  backgroundColor: Colors.redAccent,
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: colors.trackInactive,
                  disabledForegroundColor: colors.textMuted,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 10,
                  ),
                  child: _isDeleting
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Text(deleteLabel),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _CacheCategoryRow extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final bool isSelected;
  final bool enabled;
  final VoidCallback onTap;

  const _CacheCategoryRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.enabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return InkWell(
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: isSelected
                    ? Colors.redAccent.withValues(alpha: 0.14)
                    : colors.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                icon,
                size: 20,
                color: isSelected ? Colors.redAccent : colors.textSecondary,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                color: isSelected ? Colors.redAccent : Colors.transparent,
                shape: BoxShape.circle,
                border: Border.all(
                  color: isSelected ? Colors.redAccent : colors.border,
                  width: 1.5,
                ),
              ),
              child: isSelected
                  ? const Icon(
                      Icons.check_rounded,
                      size: 14,
                      color: Colors.white,
                    )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
