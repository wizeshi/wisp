// Copyright © 2026 wizeshi

library;

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/shared/widgets/cartridges/cartridge_selector.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/rows/generic_row.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Right-sidebar panel (desktop) and modal sheet (mobile) showing friends'
/// live and recent listening activity using wisp's existing sidebar design tokens.
class FriendsActivityPanel extends StatefulWidget {
  final VoidCallback? onClose;
  final bool isModalSheet;

  const FriendsActivityPanel({
    super.key,
    this.onClose,
    this.isModalSheet = false,
  });

  static Future<void> showSheet(BuildContext context) {
    final colors = context.colors;
    return showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: colors.sidebar,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (sheetCtx) => FractionallySizedBox(
        heightFactor: 0.78,
        child: FriendsActivityPanel(
          isModalSheet: true,
          onClose: () => Navigator.of(sheetCtx).pop(),
        ),
      ),
    );
  }

  @override
  State<FriendsActivityPanel> createState() => _FriendsActivityPanelState();
}

class _FriendsActivityPanelState extends State<FriendsActivityPanel> {
  static const String _prefsKeySelectedCartridge = 'selected_cartridge_friends';

  List<FriendActivityItem> _items = const [];
  bool _loading = true;
  String? _error;
  String? _selectedCartridgeId;
  int _loadSeq = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_initAndLoad());
  }

  Future<void> _initAndLoad() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_prefsKeySelectedCartridge);
      if (mounted && saved != null && saved.trim().isNotEmpty) {
        _selectedCartridgeId = saved.trim().toLowerCase();
      }
    } catch (_) {}
    if (mounted) {
      await _load();
    }
  }

  List<MetadataCartridge> _socialCartridges(MetadataManager metadata) =>
      metadata.getCartridgesWithCapability(MetadataCapability.userSocial);

  String _resolveCartridgeId(List<MetadataCartridge> cartridges) {
    final saved = _selectedCartridgeId;
    if (saved != null &&
        cartridges.any((c) => c.cartridgeId.toLowerCase() == saved)) {
      return saved;
    }
    return cartridges.isNotEmpty
        ? cartridges.first.cartridgeId.toLowerCase()
        : '';
  }

  void _selectCartridge(String cartridgeId) {
    final clean = cartridgeId.trim().toLowerCase();
    if (_selectedCartridgeId == clean) return;
    setState(() {
      _selectedCartridgeId = clean;
    });
    SharedPreferences.getInstance()
        .then((prefs) => prefs.setString(_prefsKeySelectedCartridge, clean))
        .catchError((_) => false);
    unawaited(_load());
  }

  Future<void> _load() async {
    final seq = ++_loadSeq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final metadata = context.read<MetadataManager>();
      final cartridges = _socialCartridges(metadata);
      final targetId = _resolveCartridgeId(cartridges);
      final items = targetId.isEmpty
          ? const <FriendActivityItem>[]
          : await metadata.getFriendsActivity(cartridgeId: targetId);
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || seq != _loadSeq) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  String _formatRelativeTime(int timestampMs) {
    if (timestampMs <= 0) return '';
    final timestamp = DateTime.fromMillisecondsSinceEpoch(timestampMs);
    final diff = DateTime.now().difference(timestamp);
    if (diff.inSeconds < 60) return context.l10n.socialNow;
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    context.select<MetadataManager, String>(
      (m) => _socialCartridges(m).map((c) => c.cartridgeId.toLowerCase()).join(','),
    );
    final metadata = context.read<MetadataManager>();
    final socialCartridges = _socialCartridges(metadata);
    final effectiveCartridgeId = _resolveCartridgeId(socialCartridges);
    return ColoredBox(
      color: colors.sidebar,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.isModalSheet)
            Center(
              child: Container(
                width: 36,
                height: 4,
                margin: const EdgeInsets.only(top: 10, bottom: 4),
                decoration: BoxDecoration(
                  color: colors.borderSubtle,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
            child: Row(
              children: [
                Icon(
                  Icons.group_outlined,
                  size: 18,
                  color: colors.textSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    context.l10n.socialFriendsActivity,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (socialCartridges.length > 1) ...[
                  CartridgeSelector(
                    cartridges: socialCartridges,
                    selectedId: effectiveCartridgeId,
                    compact: true,
                    onChanged: _selectCartridge,
                  ),
                  const SizedBox(width: 4),
                ],
                GenericIconButton(
                  tooltip: context.l10n.socialRefresh,
                  onPressed: _loading ? null : _load,
                  icon: Icon(
                    Icons.refresh_rounded,
                    size: 18,
                    color: colors.textSecondary,
                  ),
                ),
                if (widget.onClose != null)
                  GenericIconButton(
                    tooltip: context.l10n.socialClose,
                    onPressed: widget.onClose,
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
      ),
    );
  }

  Widget _buildBody(WispColors colors) {
    if (_loading && _items.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.group_off_outlined, size: 32, color: colors.textMuted),
              const SizedBox(height: 10),
              Text(
                context.l10n.socialFriendsLoadError,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _error!,
                textAlign: TextAlign.center,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: colors.textMuted, fontSize: 11),
              ),
              const SizedBox(height: 12),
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
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.headphones_outlined, size: 32, color: colors.textMuted),
              const SizedBox(height: 10),
              Text(
                context.l10n.socialNoRecentFriendActivity,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                context.l10n.socialNoRecentFriendActivityHint,
                textAlign: TextAlign.center,
                style: TextStyle(color: colors.textMuted, fontSize: 11),
              ),
            ],
          ),
        ),
      );
    }

    return WispListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
      itemCount: _items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 2),
      itemBuilder: (context, index) {
        final item = _items[index];
        final isLive = item.isPlaying;
        final timeLabel = isLive
            ? context.l10n.socialLive
            : _formatRelativeTime(item.timestampMs);
        final subtitleParts = <String>[
          if (item.trackTitle.isNotEmpty) item.trackTitle,
          if (item.artistName.isNotEmpty) item.artistName,
        ];
        final subtitle = subtitleParts.join(' • ');

        return GenericRow(
          title: item.userName.isNotEmpty
              ? item.userName
              : context.l10n.socialFriendFallback,
          subtitle: subtitle,
          height: 52,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          playPosition: GenericRowPlayPosition.none,
          artwork: ArtworkThumbnail(
            source: ArtworkSource.fromUrl(
              item.avatarUrl.isNotEmpty ? item.avatarUrl : item.coverUrl,
            ),
            size: ArtworkSize.small,
            sizeOverride: 40,
            shape: ArtworkShape.circle,
            fallbackIcon: Icons.person_outline,
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (item.coverUrl.isNotEmpty) ...[
                ArtworkThumbnail(
                  source: ArtworkSource.fromUrl(item.coverUrl),
                  size: ArtworkSize.tiny,
                  sizeOverride: 28,
                  borderRadius: BorderRadius.circular(4),
                  fallbackIcon: Icons.music_note,
                ),
                const SizedBox(width: 8),
              ],
              if (isLive) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: const BoxDecoration(
                    color: Color(0xFF1DB954),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
              ],
              if (timeLabel.isNotEmpty)
                Text(
                  timeLabel,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: isLive ? FontWeight.w700 : FontWeight.w500,
                    color: isLive
                        ? const Color(0xFF1DB954)
                        : colors.textMuted,
                  ),
                ),
            ],
          ),
          onTap: () {
            if (widget.isModalSheet) {
              Navigator.of(context).pop();
            }
            if (item.userId.isNotEmpty) {
              AppNavigation.instance.openUser(
                context,
                userId: item.userId,
                source: item.source.isNotEmpty ? item.source : null,
              );
            } else if (item.artistId.isNotEmpty) {
              final socialCartridges = _socialCartridges(
                context.read<MetadataManager>(),
              );
              final fallbackSource = _resolveCartridgeId(socialCartridges);
              AppNavigation.instance.openArtist(
                context,
                artistId: item.artistId,
                source: item.source.isNotEmpty
                    ? item.source
                    : (fallbackSource.isNotEmpty ? fallbackSource : null),
              );
            }
          },
        );
      },
    );
  }
}
