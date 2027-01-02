// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';
import 'package:wisp/data/sources/lyrics/lyrics_timing.dart';
import 'package:wisp/services/audio/wisp_audio_handler.dart';
import 'package:wisp/shared/widgets/alert/wisp_alert_extensions.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/display/wisp_spinner.dart';

import 'lyrics_share_card.dart';
import 'lyrics_share_exporter.dart';

/// Resolves the best available fetched lyrics for [track] from [cartridge].
LyricsResult? resolveShareableLyrics(
  LyricsCartridge cartridge,
  GenericSong track,
) {
  final word = cartridge.getState(track, LyricsSyncMode.word).lyrics;
  if (word != null && word.lines.isNotEmpty) return word;
  final line = cartridge.getState(track, LyricsSyncMode.line).lyrics;
  if (line != null && line.lines.isNotEmpty) return line;
  final unsynced = cartridge.getState(track, LyricsSyncMode.unsynced).lyrics;
  if (unsynced != null && unsynced.lines.isNotEmpty) return unsynced;
  return null;
}

/// Opens the Share Lyrics image exporter modal for [track] and [lyrics].
Future<void> openLyricsShareDialog(
  BuildContext context, {
  required GenericSong track,
  required LyricsResult lyrics,
  int? initialLineIndex,
}) async {
  final cleaned = removeEmptyLyricsLines(lyrics);
  if (cleaned.lines.isEmpty) {
    context.showErrorAlert(context.l10n.lyricsNoneToShare);
    return;
  }

  final effectiveAttribution = lyrics.attribution ?? cleaned.attribution;
  final useFullScreenModal =
      isMobilePlatform || MediaQuery.sizeOf(context).width < 760;

  if (useFullScreenModal) {
    await Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => LyricsShareDialog(
          track: track,
          lines: cleaned.lines,
          attribution: effectiveAttribution,
          initialLineIndex: initialLineIndex,
          fullScreenMobile: true,
        ),
      ),
    );
    return;
  }

  await showDialog<void>(
    context: context,
    builder: (_) => LyricsShareDialog(
      track: track,
      lines: cleaned.lines,
      attribution: effectiveAttribution,
      initialLineIndex: initialLineIndex,
    ),
  );
}

/// Compact Share Lyrics icon button usable in standalone lyrics headers and
/// beside `InlineDelayEditor` in full-player lyrics views.
class LyricsShareButton extends StatelessWidget {
  final GenericSong? track;
  final LyricsResult? lyrics;
  final Color? color;
  final double iconSize;
  final double minSize;
  final bool glassPill;
  final bool visible;

  const LyricsShareButton({
    super.key,
    this.track,
    this.lyrics,
    this.color,
    this.iconSize = 18,
    this.minSize = 32,
    this.glassPill = false,
    this.visible = true,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedTrack =
        track ?? context.select<WispAudioHandler, GenericSong?>((p) => p.currentTrack);
    final resolvedLyrics =
        lyrics ??
        ((resolvedTrack == null || resolvedTrack.isNarration)
            ? null
            : context.select<LyricsCartridge, LyricsResult?>(
                (c) => resolveShareableLyrics(c, resolvedTrack),
              ));

    final enabled = resolvedTrack != null &&
        !resolvedTrack.isNarration &&
        resolvedLyrics != null &&
        resolvedLyrics.lines.isNotEmpty;
    final fg = color ?? Colors.white;

    final button = Tooltip(
      message: context.l10n.lyricsShareAsImage,
      child: Material(
        color: glassPill
            ? Colors.black.withValues(alpha: 0.34)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: enabled
              ? () => unawaited(
                  openLyricsShareDialog(
                    context,
                    track: resolvedTrack,
                    lyrics: resolvedLyrics,
                  ),
                )
              : null,
          child: Container(
            constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
            padding: EdgeInsets.all(glassPill ? 6 : 4),
            alignment: Alignment.center,
            child: Icon(
              Icons.ios_share_rounded,
              size: iconSize,
              color: enabled ? fg : fg.withValues(alpha: 0.35),
            ),
          ),
        ),
      ),
    );

    if (!glassPill) return button;
    return AnimatedOpacity(
      opacity: visible ? 1.0 : 0.0,
      duration: const Duration(milliseconds: 160),
      child: IgnorePointer(ignoring: !visible, child: button),
    );
  }
}

class LyricsShareDialog extends StatefulWidget {
  final GenericSong track;
  final List<LyricsLine> lines;
  final String? attribution;
  final int? initialLineIndex;
  final bool fullScreenMobile;

  const LyricsShareDialog({
    super.key,
    required this.track,
    required this.lines,
    this.attribution,
    this.initialLineIndex,
    this.fullScreenMobile = false,
  });

  @override
  State<LyricsShareDialog> createState() => _LyricsShareDialogState();
}

class _LyricsShareDialogState extends State<LyricsShareDialog> {
  static const int _maxSelectedLines = 6;

  final GlobalKey _cardBoundaryKey = GlobalKey();
  late final ScrollController _lineScrollController;
  late int _startIndex;
  late int _endIndex;
  LyricsShareBackgroundStyle _bgStyle = LyricsShareBackgroundStyle.blurredCover;
  LyricsShareAspect _aspect = LyricsShareAspect.auto;
  bool _includeBgVocals = true;
  bool _isExporting = false;
  int _mobileStep = 0; // 0 = pick lines, 1 = preview & export

  @override
  void initState() {
    super.initState();
    final maxIdx = widget.lines.length - 1;
    final anchor = (widget.initialLineIndex ?? 0).clamp(0, maxIdx);
    _startIndex = anchor;
    _endIndex = (anchor + 2).clamp(anchor, maxIdx);
    _lineScrollController = ScrollController(
      initialScrollOffset: anchor > 3 ? (anchor - 2) * 52.0 : 0.0,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          LyricsShareExporter.precacheCover(context, widget.track.thumbnailUrl),
        );
      }
    });
  }

  @override
  void dispose() {
    _lineScrollController.dispose();
    super.dispose();
  }

  List<LyricsLine> get _selectedLines =>
      widget.lines.sublist(_startIndex, _endIndex + 1);

  void _toggleLine(int index) {
    setState(() {
      if (index >= _startIndex && index <= _endIndex) {
        // Keep at least one selected line.
        if (_startIndex == _endIndex) return;
        if (index == _startIndex) {
          _startIndex++;
        } else if (index == _endIndex) {
          _endIndex--;
        } else {
          // Clicking inside trims to [start..index].
          _endIndex = index;
        }
        return;
      }

      if (index < _startIndex) {
        _startIndex = index;
        if (_endIndex - _startIndex + 1 > _maxSelectedLines) {
          _endIndex = _startIndex + _maxSelectedLines - 1;
        }
      } else {
        _endIndex = index;
        if (_endIndex - _startIndex + 1 > _maxSelectedLines) {
          _startIndex = _endIndex - _maxSelectedLines + 1;
        }
      }
    });
  }

  Future<void> _runExport(Future<void> Function() action) async {
    if (_isExporting) return;
    setState(() => _isExporting = true);
    try {
      await LyricsShareExporter.precacheCover(
        context,
        widget.track.thumbnailUrl,
      );
      await action();
    } catch (e) {
      if (mounted) {
        context.showErrorAlert(context.l10n.lyricsExportFailed('$e'));
      }
    } finally {
      if (mounted) {
        setState(() => _isExporting = false);
      }
    }
  }

  Future<void> _handleCopyImage() => _runExport(() async {
    final bytes = await LyricsShareExporter.capturePng(_cardBoundaryKey);
    await LyricsShareExporter.copyImageToClipboard(bytes);
    if (mounted) {
      context.showSuccessAlert(context.l10n.lyricsShareCopied);
    }
  });

  Future<void> _handleSavePng() => _runExport(() async {
    final bytes = await LyricsShareExporter.capturePng(_cardBoundaryKey);
    final saved = await LyricsShareExporter.savePng(
      pngBytes: bytes,
      track: widget.track,
    );
    if (saved && mounted) {
      context.showSuccessAlert(context.l10n.lyricsShareSaved);
    }
  });

  final GlobalKey _shareButtonKey = GlobalKey();

  Future<void> _handleShare() => _runExport(() async {
    Rect? sharePositionOrigin;
    final renderObject = _shareButtonKey.currentContext?.findRenderObject();
    if (renderObject is RenderBox && renderObject.hasSize) {
      sharePositionOrigin =
          renderObject.localToGlobal(Offset.zero) & renderObject.size;
    }
    final bytes = await LyricsShareExporter.capturePng(_cardBoundaryKey);
    await LyricsShareExporter.sharePng(
      pngBytes: bytes,
      track: widget.track,
      sharePositionOrigin: sharePositionOrigin,
    );
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final screen = MediaQuery.sizeOf(context);
    final isWide = !widget.fullScreenMobile && screen.width >= 760;

    if (widget.fullScreenMobile) {
      return _buildMobileFullScreen(context);
    }

    return Dialog(
      backgroundColor: colors.surfaceElevated,
      insetPadding: const EdgeInsets.all(16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.borderSubtle),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: isWide ? 860 : 480,
          maxHeight: (screen.height * 0.88).clamp(420.0, 760.0),
        ),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.l10n.lyricsShareTitle,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          context.l10n.lyricsShareSelectionHint(
                            _maxSelectedLines,
                            _endIndex - _startIndex + 1,
                          ),
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!isWide)
                    SegmentedButton<int>(
                      segments: [
                        ButtonSegment(
                          value: 0,
                          label: Text(context.l10n.lyricsShareLinesTab),
                        ),
                        ButtonSegment(
                          value: 1,
                          label: Text(context.l10n.lyricsShareCardTab),
                        ),
                      ],
                      selected: {_mobileStep},
                      onSelectionChanged: (s) =>
                          setState(() => _mobileStep = s.first),
                      style: ButtonStyle(
                        visualDensity: VisualDensity.compact,
                        textStyle: WidgetStatePropertyAll(
                          const TextStyle(fontSize: 12),
                        ),
                      ),
                    ),
                  const SizedBox(width: 8),
                  IconButton(
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Expanded(
                child: isWide
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            child: _buildLinePicker(context, isWide: true),
                          ),
                          const SizedBox(width: 20),
                          SizedBox(
                            width: 392,
                            child: _buildPreviewPane(context),
                          ),
                        ],
                      )
                    : _mobileStep == 0
                    ? _buildLinePicker(context, isWide: false)
                    : _buildPreviewPane(context),
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: colors.borderSubtle),
              const SizedBox(height: 12),
              _buildActionBar(context, isWide: isWide),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMobileFullScreen(BuildContext context) {
    final colors = context.colors;
    final selectedCount = _endIndex - _startIndex + 1;
    final isPreviewStep = _mobileStep == 1;

    return Scaffold(
      backgroundColor: colors.surfaceElevated,
      appBar: AppBar(
        backgroundColor: colors.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        leading: isPreviewStep
            ? IconButton(
                tooltip: context.l10n.commonBack,
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => setState(() => _mobileStep = 0),
              )
            : IconButton(
                tooltip: context.l10n.commonClose,
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.l10n.lyricsShareTitle,
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: colors.textPrimary,
              ),
            ),
            Text(
              context.l10n.lyricsShareSelectionHint(
                _maxSelectedLines,
                selectedCount,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                color: colors.textSecondary,
                fontWeight: FontWeight.w400,
              ),
            ),
          ],
        ),
        actions: [
          if (isPreviewStep)
            IconButton(
              tooltip: context.l10n.commonClose,
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(context).pop(),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Divider(height: 1, color: colors.borderSubtle),
            Expanded(
              child: isPreviewStep
                  ? _buildMobilePreviewPane(context)
                  : _buildLinePicker(context, isWide: false, edgeToEdge: true),
            ),
            Divider(height: 1, color: colors.borderSubtle),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
              child: isPreviewStep
                  ? _buildMobilePreviewActions(context)
                  : SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        onPressed: () => setState(() => _mobileStep = 1),
                        icon: const Icon(Icons.preview_rounded, size: 19),
                        label: Text(context.l10n.lyricsSharePreviewCard),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobilePreviewPane(BuildContext context) {
    final colors = context.colors;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: FittedBox(
                fit: BoxFit.contain,
                child: RepaintBoundary(
                  key: _cardBoundaryKey,
                  child: LyricsShareCard(
                    track: widget.track,
                    selectedLines: _selectedLines,
                    attribution: widget.attribution,
                    backgroundStyle: _bgStyle,
                    aspect: _aspect,
                    includeBackgroundVocals: _includeBgVocals,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final bg in LyricsShareBackgroundStyle.values) ...[
                  ChoiceChip(
                    label: Text(
                      bg == LyricsShareBackgroundStyle.blurredCover
                          ? context.l10n.lyricsShareStyleBlurred
                          : context.l10n.lyricsShareStyleGradient,
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _bgStyle == bg,
                    onSelected: (_) => setState(() => _bgStyle = bg),
                  ),
                  const SizedBox(width: 8),
                ],
                FilterChip(
                  label: Text(
                    context.l10n.lyricsShareBackingVocals,
                    style: TextStyle(fontSize: 12, color: colors.textPrimary),
                  ),
                  selected: _includeBgVocals,
                  onSelected: (v) => setState(() => _includeBgVocals = v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final aspect in LyricsShareAspect.values) ...[
                  ChoiceChip(
                    label: Text(
                      aspect == LyricsShareAspect.auto
                          ? context.l10n.settingsLocaleRegionAutoShort
                          : aspect.label,
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _aspect == aspect,
                    onSelected: (_) => setState(() => _aspect = aspect),
                  ),
                  if (aspect != LyricsShareAspect.values.last)
                    const SizedBox(width: 8),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMobilePreviewActions(BuildContext context) {
    return Row(
      children: [
        if (_isExporting)
          const Padding(
            padding: EdgeInsets.only(right: 10),
            child: WispSpinner(size: 18, strokeWidth: 2),
          ),
        Expanded(
          child: SizedBox(
            height: 46,
            child: FilledButton.icon(
              key: _shareButtonKey,
              onPressed: _isExporting ? null : _handleShare,
              icon: const Icon(Icons.ios_share_rounded, size: 18),
              label: Text(
                context.l10n.commonShare,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: context.l10n.lyricsShareSavePng,
          onPressed: _isExporting ? null : _handleSavePng,
          icon: const Icon(Icons.download_rounded, size: 20),
          style: IconButton.styleFrom(fixedSize: const Size(46, 46)),
        ),
        const SizedBox(width: 8),
        IconButton.outlined(
          tooltip: context.l10n.lyricsShareCopyImage,
          onPressed: _isExporting ? null : _handleCopyImage,
          icon: const Icon(Icons.copy_rounded, size: 19),
          style: IconButton.styleFrom(fixedSize: const Size(46, 46)),
        ),
      ],
    );
  }

  Widget _buildLinePicker(
    BuildContext context, {
    required bool isWide,
    bool edgeToEdge = false,
  }) {
    final colors = context.colors;
    final list = WispSmoothScroll(
      controller: _lineScrollController,
      builder: (context, controller, physics) => ListView.separated(
        controller: controller,
        physics: physics,
        padding: EdgeInsets.symmetric(
          horizontal: edgeToEdge ? 12 : 14,
          vertical: edgeToEdge ? 12 : 14,
        ),
        itemCount: widget.lines.length,
        separatorBuilder: (_, _) => const SizedBox(height: 4),
        itemBuilder: (context, index) {
          final line = widget.lines[index];
          final selected = index >= _startIndex && index <= _endIndex;
          return _SelectableLyricLine(
            line: line,
            selected: selected,
            isWide: isWide,
            includeBackgroundVocals: _includeBgVocals,
            onTap: () => _toggleLine(index),
          );
        },
      ),
    );

    if (edgeToEdge) {
      return ColoredBox(color: colors.surface, child: list);
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.borderSubtle),
      ),
      child: list,
    );
  }

  Widget _buildPreviewPane(BuildContext context) {
    final colors = context.colors;

    return SingleChildScrollView(
      child: Column(
        children: [
          Center(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: RepaintBoundary(
                key: _cardBoundaryKey,
                child: LyricsShareCard(
                  track: widget.track,
                  selectedLines: _selectedLines,
                  attribution: widget.attribution,
                  backgroundStyle: _bgStyle,
                  aspect: _aspect,
                  includeBackgroundVocals: _includeBgVocals,
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              for (final bg in LyricsShareBackgroundStyle.values)
                ChoiceChip(
                  label: Text(
                    bg == LyricsShareBackgroundStyle.blurredCover
                        ? context.l10n.lyricsShareStyleBlurred
                        : context.l10n.lyricsShareStyleGradient,
                    style: const TextStyle(fontSize: 12),
                  ),
                  selected: _bgStyle == bg,
                  onSelected: (_) => setState(() => _bgStyle = bg),
                ),
              for (final aspect in LyricsShareAspect.values)
                ChoiceChip(
                  label: Text(
                    aspect == LyricsShareAspect.auto
                        ? context.l10n.settingsLocaleRegionAutoShort
                        : aspect.label,
                    style: const TextStyle(fontSize: 12),
                  ),
                  selected: _aspect == aspect,
                  onSelected: (_) => setState(() => _aspect = aspect),
                ),
              FilterChip(
                label: Text(
                  context.l10n.lyricsShareBackingVocals,
                  style: TextStyle(fontSize: 12, color: colors.textPrimary),
                ),
                selected: _includeBgVocals,
                onSelected: (v) => setState(() => _includeBgVocals = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActionBar(BuildContext context, {required bool isWide}) {
    if (!isWide && _mobileStep == 0) {
      return Align(
        alignment: Alignment.centerRight,
        child: FilledButton.icon(
          onPressed: () => setState(() => _mobileStep = 1),
          icon: const Icon(Icons.preview_rounded, size: 18),
          label: Text(context.l10n.lyricsSharePreviewCard),
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 8,
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (_isExporting)
          const Padding(
            padding: EdgeInsets.only(right: 6),
            child: WispSpinner(size: 18, strokeWidth: 2),
          ),
        OutlinedButton.icon(
          onPressed: _isExporting ? null : _handleCopyImage,
          icon: const Icon(Icons.copy_rounded, size: 17),
          label: Text(context.l10n.lyricsShareCopyImage),
        ),
        OutlinedButton.icon(
          onPressed: _isExporting ? null : _handleSavePng,
          icon: const Icon(Icons.download_rounded, size: 17),
          label: Text(context.l10n.lyricsShareSavePng),
        ),
        FilledButton.icon(
          key: _shareButtonKey,
          onPressed: _isExporting ? null : _handleShare,
          icon: const Icon(Icons.ios_share_rounded, size: 17),
          label: Text(context.l10n.commonShare),
        ),
      ],
    );
  }
}

class _SelectableLyricLine extends StatefulWidget {
  final LyricsLine line;
  final bool selected;
  final bool isWide;
  final bool includeBackgroundVocals;
  final VoidCallback onTap;

  const _SelectableLyricLine({
    required this.line,
    required this.selected,
    required this.isWide,
    required this.includeBackgroundVocals,
    required this.onTap,
  });

  @override
  State<_SelectableLyricLine> createState() => _SelectableLyricLineState();
}

class _SelectableLyricLineState extends State<_SelectableLyricLine> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final isRight = widget.line.isRightSpeaker;
    final textAlign = isRight ? TextAlign.right : TextAlign.left;
    final fontSize = widget.isWide ? 22.0 : 20.0;

    final targetColor = widget.selected
        ? colors.textPrimary
        : colors.textPrimary.withValues(alpha: _hovered ? 0.72 : 0.38);

    final mainStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: fontSize,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.22,
        color: targetColor,
      ),
    );

    final bgStyle = DefaultTextStyle.of(context).style.merge(
      TextStyle(
        fontSize: (fontSize * 0.72).clamp(12.0, 16.0),
        fontWeight: FontWeight.w600,
        letterSpacing: -0.3,
        height: 1.2,
        color: widget.selected
            ? colors.textPrimary.withValues(alpha: 0.72)
            : colors.textPrimary.withValues(alpha: _hovered ? 0.50 : 0.28),
      ),
    );

    final backgroundColor = widget.selected
        ? primary.withValues(alpha: 0.16)
        : (_hovered ? colors.hoverOverlay : Colors.transparent);

    final borderColor = widget.selected
        ? primary.withValues(alpha: 0.35)
        : Colors.transparent;

    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: backgroundColor,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: isRight
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
                style: mainStyle,
                child: Text(widget.line.content, textAlign: textAlign),
              ),
              if (widget.includeBackgroundVocals &&
                  widget.line.hasBackground) ...[
                const SizedBox(height: 2),
                for (final bg in widget.line.background)
                  AnimatedDefaultTextStyle(
                    duration: const Duration(milliseconds: 140),
                    curve: Curves.easeOutCubic,
                    style: bgStyle,
                    child: Text(
                      bg.content.trim().startsWith('(')
                          ? bg.content.trim()
                          : '(${bg.content.trim()})',
                      textAlign: textAlign,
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
