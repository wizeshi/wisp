// Copyright © 2026 wizeshi

library;

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/metadata/metadata_manager.dart';
import 'package:wisp/features/shell/navigation/app_navigation.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Modal displaying grouped credits (performers, songwriters, producers) for a
/// track, with clickable artist links and source attribution.
class TrackCreditsModal extends StatefulWidget {
  final GenericSong track;

  const TrackCreditsModal({super.key, required this.track});

  static Future<void> show(BuildContext context, GenericSong track) {
    return showDialog<void>(
      context: context,
      useRootNavigator: true,
      builder: (_) => TrackCreditsModal(track: track),
    );
  }

  @override
  State<TrackCreditsModal> createState() => _TrackCreditsModalState();
}

class _TrackCreditsModalState extends State<TrackCreditsModal> {
  TrackCredits? _credits;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await context.read<MetadataManager>().getTrackCredits(
        widget.track.id,
        source: widget.track.source,
      );
      if (!mounted) return;
      setState(() {
        _credits = res;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final artistsLabel = widget.track.artists.map((a) => a.name).join(', ');
    return AlertDialog(
      backgroundColor: colors.surfaceElevated,
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 12, 0),
      title: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.l10n.modalCreditsTitle,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  widget.track.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (artistsLabel.isNotEmpty)
                  Text(
                    artistsLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: colors.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
              ],
            ),
          ),
          GenericIconButton(
            icon: Icon(Icons.close, color: colors.textSecondary),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
      content: SizedBox(
        width: 440,
        height: 360,
        child: _buildBody(context),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    final colors = context.colors;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Credits unavailable',
              style: TextStyle(
                color: colors.textPrimary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            GenericOutlinedButton(
              onPressed: _load,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final credits = _credits;
    if (credits == null || credits.groups.isEmpty) {
      return Center(
        child: Text(
          'No credits available for this track.',
          style: TextStyle(color: colors.textSecondary),
        ),
      );
    }

    return WispListView(
      children: [
        for (final group in credits.groups) ...[
          Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(
              group.name.toUpperCase(),
              style: TextStyle(
                color: Theme.of(context).colorScheme.primary,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.8,
              ),
            ),
          ),
          for (final person in group.people)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: (person.artistId != null && person.artistId!.isNotEmpty)
                  ? () {
                      Navigator.of(context).pop();
                      AppNavigation.instance.openArtist(
                        context,
                        artistId: person.artistId!,
                        source: widget.track.source,
                      );
                    }
                  : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        person.name,
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    if (person.role.isNotEmpty)
                      Flexible(
                        child: Text(
                          person.role,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            color: colors.textSecondary,
                            fontSize: 12,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
        if (credits.sources.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text(
              'Source: ${credits.sources.join(' · ')}',
              style: TextStyle(color: colors.textMuted, fontSize: 11),
            ),
          ),
      ],
    );
  }
}
