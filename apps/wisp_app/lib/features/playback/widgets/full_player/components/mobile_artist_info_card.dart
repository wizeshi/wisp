// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/utils/text_parser.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/artwork/artwork_thumbnail.dart';

class MobileArtistInfoCard extends StatefulWidget {
  final GenericSimpleArtist artist;
  final String? trackId;

  const MobileArtistInfoCard({super.key, required this.artist, this.trackId});

  @override
  State<MobileArtistInfoCard> createState() => _MobileArtistInfoCardState();
}

class _MobileArtistInfoCardState extends State<MobileArtistInfoCard> {
  Future<GenericArtist?>? _artistFuture;
  String? _artistId;
  String? _trackId;

  @override
  Widget build(BuildContext context) {
    if (_artistId != widget.artist.id || _trackId != widget.trackId) {
      _artistId = widget.artist.id;
      _trackId = widget.trackId;
      final metadataManager = context.read<MetadataManager>();
      _artistFuture = _loadArtist(
        metadataManager,
        widget.artist,
        widget.trackId,
      );
    }

    return FutureBuilder<GenericArtist?>(
      future: _artistFuture,
      builder: (context, snapshot) {
        final data = snapshot.data;
        final imageUrl = data?.thumbnailUrl.isNotEmpty == true
            ? data!.thumbnailUrl
            : widget.artist.thumbnailUrl;

        return GestureDetector(
          onTap: () => _openArtist(data, widget.artist),
          child: Container(
            decoration: BoxDecoration(
              color: const Color(0xFF1A1A1A).withValues(alpha: 0.85),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                  child: Stack(
                    children: [
                      ArtworkThumbnail(
                        source: ArtworkSource.fromUrl(imageUrl),
                        size: ArtworkSize.full,
                        height: 320,
                        width: double.infinity,
                        borderRadius: BorderRadius.zero,
                        placeholderColor: Colors.grey[850],
                        errorWidget: Container(color: Colors.grey[850]),
                      ),
                      Positioned(
                        left: 16,
                        top: 16,
                        child: Text(
                          context.l10n.playerArtistProfile,
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            shadows: [
                              Shadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Text(
                              data?.name ?? widget.artist.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        data == null
                            ? context.l10n.sidebarLoadingArtist
                            : context.l10n.commonMonthlyListeners(
                                _formatNumber(data.followers),
                              ),
                        style: TextStyle(color: Colors.grey[400], fontSize: 12),
                      ),
                      if (data != null) ...[
                        const SizedBox(height: 6),
                        (data.description?.trim().isNotEmpty == true)
                            ? buildParsedText(
                                context,
                                data.description!.trim(),
                                style: TextStyle(
                                  color: Colors.grey[200],
                                  fontSize: 13,
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              )
                            : Text(
                                context.l10n.playerNoArtistDescription,
                                style: TextStyle(
                                  color: Colors.grey[200],
                                  fontSize: 13,
                                ),
                                maxLines: 4,
                                overflow: TextOverflow.ellipsis,
                              ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<GenericArtist?> _loadArtist(
    MetadataManager metadataManager,
    GenericSimpleArtist artist,
    String? trackId,
  ) async {
    try {
      if (trackId != null && trackId.isNotEmpty) {
        return await metadataManager.getNpvArtistInfo(
          artist.id,
          trackId,
          source: artist.source,
        );
      }
      return await metadataManager.getArtistInfo(
        artist.id,
        source: artist.source,
      );
    } catch (_) {
      return null;
    }
  }

  String _formatNumber(int value) {
    if (value >= 1000000000) {
      return '${(value / 1000000000).toStringAsFixed(1)}B';
    }
    if (value >= 1000000) {
      return '${(value / 1000000).toStringAsFixed(1)}M';
    }
    if (value >= 1000) {
      return '${(value / 1000).toStringAsFixed(1)}K';
    }
    return value.toString();
  }

  Future<void> _openArtist(
    GenericArtist? data,
    GenericSimpleArtist fallback,
  ) async {
    final artist = data == null
        ? fallback
        : GenericSimpleArtist(
            id: data.id,
            source: data.source,
            name: data.name,
            thumbnailUrl: data.thumbnailUrl,
          );

    await AppNavigation.instance.disableFullPlayerDesktopMode();
    if (!mounted) return;

    await AppNavigation.instance.closeFullPlayer();
    if (!mounted) return;

    AppNavigation.instance.openArtist(
      context,
      artistId: artist.id,
      initialArtist: artist,
      source: artist.source,
    );
  }
}
