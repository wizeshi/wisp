// Copyright © 2026 wizeshi

import 'dart:async' show Timer, unawaited;
import 'package:liquid_glass_easy/liquid_glass_easy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/data/sources/lyrics/lyrics_cartridge.dart';

class InlineDelayEditor extends StatefulWidget {
  final LyricsCartridge lyricsCartridge;
  final String trackId;
  final bool visible;
  final bool liquidGlass;
  final bool showLabel;

  const InlineDelayEditor({
    super.key,
    required this.lyricsCartridge,
    required this.trackId,
    required this.visible,
    this.liquidGlass = false,
    this.showLabel = true,
  });

  @override
  State<InlineDelayEditor> createState() => _InlineDelayEditorState();
}

class _InlineDelayEditorState extends State<InlineDelayEditor> {
  late TextEditingController _controller;
  late FocusNode _focusNode;
  Timer? _debounceTimer;
  bool _isDirty = false;

  void _syncControllerFromCache() {
    final cached = widget.lyricsCartridge.getDelaySecondsCached(widget.trackId);
    final formatted = cached.toStringAsFixed(2);
    if (_controller.text != formatted) {
      _controller.text = formatted;
      _controller.selection = TextSelection.collapsed(
        offset: formatted.length,
      );
    }
  }

  void _handleCartridgeChanged() {
    if (!mounted || _isDirty || _focusNode.hasFocus) return;
    _syncControllerFromCache();
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.lyricsCartridge.getDelaySecondsCached(widget.trackId);
    _controller = TextEditingController(text: initial.toStringAsFixed(2));
    _focusNode = FocusNode();
    _focusNode.addListener(_handleFocusChanged);
    widget.lyricsCartridge.addListener(_handleCartridgeChanged);
    unawaited(widget.lyricsCartridge.ensureDelayLoaded(widget.trackId));
  }

  @override
  void didUpdateWidget(InlineDelayEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lyricsCartridge != widget.lyricsCartridge) {
      oldWidget.lyricsCartridge.removeListener(_handleCartridgeChanged);
      widget.lyricsCartridge.addListener(_handleCartridgeChanged);
    }
    if (oldWidget.trackId != widget.trackId) {
      if (_isDirty || (_debounceTimer?.isActive ?? false)) {
        _debounceTimer?.cancel();
        unawaited(_commit(trackId: oldWidget.trackId));
      }
      _isDirty = false;
      _syncControllerFromCache();
      unawaited(widget.lyricsCartridge.ensureDelayLoaded(widget.trackId));
    }
  }

  @override
  void dispose() {
    if (_isDirty || (_debounceTimer?.isActive ?? false)) {
      _debounceTimer?.cancel();
      unawaited(_commit());
    }
    widget.lyricsCartridge.removeListener(_handleCartridgeChanged);
    _focusNode.removeListener(_handleFocusChanged);
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  Future<void> _commit({bool formatText = false, String? trackId}) async {
    final targetTrackId = trackId ?? widget.trackId;
    final parsed = double.tryParse(_controller.text.trim());
    if (parsed == null) return;
    _isDirty = false;
    await widget.lyricsCartridge.setDelaySeconds(targetTrackId, parsed);
    if (!mounted) return;
    if (formatText) {
      setState(() {
        _controller.text = parsed.toStringAsFixed(2);
        _controller.selection = TextSelection.collapsed(
          offset: _controller.text.length,
        );
      });
    }
  }

  void _handleFocusChanged() {
    if (!_focusNode.hasFocus) {
      _debounceTimer?.cancel();
      if (_isDirty) {
        unawaited(_commit(formatText: true));
      } else {
        _syncControllerFromCache();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final inputField = IntrinsicWidth(
      child: ConstrainedBox(
        constraints: widget.showLabel
            ? const BoxConstraints(minWidth: 44, maxWidth: 120)
            : const BoxConstraints(minWidth: 48, maxWidth: 88),
        child: TextField(
          controller: _controller,
          focusNode: _focusNode,
          textAlign: widget.showLabel ? TextAlign.right : TextAlign.center,
          onChanged: (_) {
            _isDirty = true;
            _debounceTimer?.cancel();
            _debounceTimer = Timer(
              const Duration(milliseconds: 350),
              () => unawaited(_commit()),
            );
          },
          onSubmitted: (_) {
            if (_isDirty) {
              unawaited(_commit(formatText: true));
            } else {
              _syncControllerFromCache();
            }
          },
          onEditingComplete: () {
            if (_isDirty) {
              unawaited(_commit(formatText: true));
            } else {
              _syncControllerFromCache();
            }
          },
          style: const TextStyle(color: Colors.white, fontSize: 13),
          keyboardType: const TextInputType.numberWithOptions(
            decimal: true,
            signed: true,
          ),
          decoration: InputDecoration(
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 8,
              vertical: 6,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(widget.showLabel ? 6 : 10),
              borderSide: BorderSide.none,
            ),
            filled: widget.showLabel,
            fillColor: widget.showLabel ? Colors.white10 : null,
          ),
        ),
      ),
    );

    final delayTooltip = context.l10n.lyricsDelayPrefix.replaceFirst(
      RegExp(r':\s*$'),
      '',
    );

    final editor = Container(
      decoration: widget.liquidGlass
          ? null
          : BoxDecoration(
              color: Colors.black.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(widget.showLabel ? 8 : 10),
              border: Border.all(color: Colors.white12),
            ),
      padding: widget.showLabel
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 6)
          : EdgeInsets.zero,
      child: widget.showLabel
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  context.l10n.lyricsDelayPrefix,
                  style: const TextStyle(color: Colors.white70, fontSize: 13),
                ),
                const SizedBox(width: 6),
                inputField,
              ],
            )
          : Tooltip(
              message: delayTooltip,
              child: inputField,
            ),
    );
    final cornerRadius = widget.showLabel ? 8.0 : 10.0;
    final surface = widget.liquidGlass
        ? LiquidGlassLens(
            style: LiquidGlassStyle(
              shape: LiquidGlassShape.continuousRoundedRectangle(
                cornerRadius: cornerRadius,
              ),
              blur: 16,
            ),
            child: editor,
          )
        : DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.45),
              borderRadius: BorderRadius.circular(cornerRadius),
            ),
            child: editor,
          );

    return RepaintBoundary(
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 240),
        opacity: widget.visible ? 1.0 : 0.0,
        child: IgnorePointer(ignoring: !widget.visible, child: surface),
      ),
    );
  }
}
