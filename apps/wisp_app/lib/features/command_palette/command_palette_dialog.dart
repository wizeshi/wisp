// Copyright © 2026 wizeshi

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/features/navigation/router/app_router.dart';

import 'command_palette_models.dart';
import 'command_palette_registry.dart';

/// Spotlight-style keyboard-first command palette modal overlay.
class CommandPaletteDialog extends StatefulWidget {
  const CommandPaletteDialog({super.key});

  static final ValueNotifier<bool> isOpenNotifier = ValueNotifier<bool>(false);
  static bool get isOpen => isOpenNotifier.value;
  static BuildContext? _activeDialogContext;
  static ModalRoute<dynamic>? _activeRoute;
  static bool _isClosing = false;
  static KeyEvent? _lastCloseEvent;

  static Future<void> toggle(BuildContext fallbackContext) async {
    if (isOpen) {
      close();
      return;
    }
    if (_isClosing) return;
    final targetContext =
        AppRouter.rootNavigatorKey.currentContext ?? fallbackContext;
    isOpenNotifier.value = true;
    _isClosing = false;
    try {
      await showGeneralDialog<void>(
        context: targetContext,
        barrierDismissible: true,
        barrierLabel: targetContext.l10n.paletteDismiss,
        barrierColor: Colors.black.withValues(alpha: 0.45),
        transitionDuration: const Duration(milliseconds: 140),
        pageBuilder: (dialogContext, _, _) {
          _activeDialogContext = dialogContext;
          _activeRoute = ModalRoute.of(dialogContext);
          return const CommandPaletteDialog();
        },
        transitionBuilder: (context, animation, _, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, -0.04),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      );
    } finally {
      _activeDialogContext = null;
      _activeRoute = null;
      _isClosing = false;
      isOpenNotifier.value = false;
    }
  }

  static bool consumeJustClosedOnEvent(KeyEvent event) {
    final last = _lastCloseEvent;
    if (last == null) return false;
    if (identical(last, event) ||
        (last.timeStamp == event.timeStamp &&
            event.logicalKey == LogicalKeyboardKey.escape)) {
      _lastCloseEvent = null;
      return true;
    }
    return false;
  }

  static void close({KeyEvent? sourceEvent}) {
    if (_isClosing) return;
    final ctx = _activeDialogContext;
    if (ctx == null) return;
    final route = _activeRoute;
    _isClosing = true;
    _activeDialogContext = null;
    _activeRoute = null;
    isOpenNotifier.value = false;
    _lastCloseEvent = sourceEvent;
    if (ctx.mounted && (route == null || route.isCurrent)) {
      Navigator.of(ctx).pop();
    }
  }

  @override
  State<CommandPaletteDialog> createState() => _CommandPaletteDialogState();
}

class _CommandPaletteDialogState extends State<CommandPaletteDialog> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();
  final ScrollController _scrollController = ScrollController();

  late List<CommandPaletteItem> _allItems;
  bool _itemsInitialized = false;
  List<CommandPaletteItem> _results = const [];
  int _selectedIndex = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() => _recomputeResults(_controller.text));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_itemsInitialized) {
      _itemsInitialized = true;
      _allItems = buildCommandPaletteItems(context);
      _recomputeResults(_controller.text);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _recomputeResults(String rawQuery) {
    final filtered = filterAndRankCommandPaletteItems(_allItems, rawQuery);
    final parsed = ParsedCommandQuery.parse(rawQuery);
    final next = <CommandPaletteItem>[...filtered];
    if (parsed.term.isNotEmpty &&
        parsed.mode == CommandPalettePrefixMode.all) {
      next.add(buildSearchFallbackItem(context, parsed.term));
    }
    setState(() {
      _results = next;
      _selectedIndex = 0;
    });
  }

  void _moveSelection(int delta) {
    if (_results.isEmpty) return;
    setState(() {
      _selectedIndex =
          (_selectedIndex + delta + _results.length) % _results.length;
    });
    _ensureSelectedVisible();
  }

  void _ensureSelectedVisible() {
    if (!_scrollController.hasClients) return;
    const approxRowHeight = 48.0;
    final target = _selectedIndex * approxRowHeight;
    final current = _scrollController.offset;
    final viewport = _scrollController.position.viewportDimension;
    if (target < current) {
      _scrollController.jumpTo(target);
    } else if (target + approxRowHeight > current + viewport) {
      _scrollController.jumpTo(target + approxRowHeight - viewport);
    }
  }

  void _execute(CommandPaletteItem item) {
    CommandPaletteDialog.close();
    unawaited(Future.sync(item.onExecute));
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (event is KeyRepeatEvent) {
        return KeyEventResult.handled;
      }
      CommandPaletteDialog.close(sourceEvent: event);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _moveSelection(1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _moveSelection(-1);
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.enter) {
      if (_results.isNotEmpty && _selectedIndex < _results.length) {
        _execute(_results[_selectedIndex]);
      }
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final primary = Theme.of(context).colorScheme.primary;
    final screen = MediaQuery.sizeOf(context);
    final dialogWidth = (screen.width - 32).clamp(280.0, 620.0);
    final maxListHeight = (screen.height * 0.56).clamp(180.0, 420.0);

    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: (screen.height * 0.12).clamp(40.0, 96.0)),
        child: Focus(
          onKeyEvent: _handleKey,
          child: Material(
            color: colors.surfaceElevated,
            elevation: 20,
            borderRadius: BorderRadius.circular(18),
            child: Container(
              width: dialogWidth,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: colors.borderSubtle),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 12, 12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          color: primary,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: _controller,
                            focusNode: _focusNode,
                            style: TextStyle(
                              fontSize: 15,
                              color: colors.textPrimary,
                            ),
                            decoration: InputDecoration(
                              isDense: true,
                              border: InputBorder.none,
                              hintText: context.l10n.palettePlaceholder,
                              hintStyle: TextStyle(
                                fontSize: 14,
                                color: colors.textMuted,
                              ),
                            ),
                          ),
                        ),
                        if (_controller.text.isNotEmpty)
                          IconButton(
                            onPressed: _controller.clear,
                            icon: const Icon(Icons.close_rounded, size: 18),
                            color: colors.textSecondary,
                            visualDensity: VisualDensity.compact,
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.inputFill,
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(
                              color: colors.borderSubtle,
                              width: 0.8,
                            ),
                          ),
                          child: Text(
                            'Esc',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.textMuted,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: colors.borderSubtle),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: maxListHeight),
                    child: _results.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 32),
                            child: Text(
                              context.l10n.paletteNoMatches,
                              style: TextStyle(
                                fontSize: 13,
                                color: colors.textMuted,
                              ),
                            ),
                          )
                        : ListView.builder(
                            controller: _scrollController,
                            shrinkWrap: true,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 8,
                            ),
                            itemCount: _results.length,
                            itemBuilder: (context, index) {
                              final item = _results[index];
                              final selected = index == _selectedIndex;
                              final prevCategory = index > 0
                                  ? _results[index - 1].category
                                  : null;
                              final showCategoryHeader =
                                  item.category != prevCategory;

                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (showCategoryHeader)
                                    Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        10,
                                        8,
                                        10,
                                        4,
                                      ),
                                      child: Text(
                                        item.category.label.toUpperCase(),
                                        style: TextStyle(
                                          fontSize: 10.5,
                                          fontWeight: FontWeight.w700,
                                          letterSpacing: 0.6,
                                          color: colors.textMuted,
                                        ),
                                      ),
                                    ),
                                  MouseRegion(
                                    onEnter: (_) {
                                      if (_selectedIndex != index) {
                                        setState(() => _selectedIndex = index);
                                      }
                                    },
                                    child: Material(
                                      color: selected
                                          ? primary.withValues(alpha: 0.14)
                                          : Colors.transparent,
                                      borderRadius: BorderRadius.circular(10),
                                      child: InkWell(
                                        borderRadius: BorderRadius.circular(10),
                                        onTap: () => _execute(item),
                                        child: Padding(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 9,
                                          ),
                                          child: Row(
                                            children: [
                                              Icon(
                                                item.icon,
                                                size: 18,
                                                color: selected
                                                    ? primary
                                                    : colors.textSecondary,
                                              ),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Text(
                                                      item.title,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: TextStyle(
                                                        fontSize: 13.5,
                                                        fontWeight: selected
                                                            ? FontWeight.w600
                                                            : FontWeight.w500,
                                                        color:
                                                            colors.textPrimary,
                                                      ),
                                                    ),
                                                    if (item.subtitle != null &&
                                                        item
                                                            .subtitle!
                                                            .isNotEmpty)
                                                      Text(
                                                        item.subtitle!,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          fontSize: 11.5,
                                                          color: colors
                                                              .textSecondary,
                                                        ),
                                                      ),
                                                  ],
                                                ),
                                              ),
                                              if (item.shortcutLabel != null)
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 6,
                                                        vertical: 2,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color: colors.inputFill,
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          6,
                                                        ),
                                                    border: Border.all(
                                                      color:
                                                          colors.borderSubtle,
                                                      width: 0.7,
                                                    ),
                                                  ),
                                                  child: Text(
                                                    item.shortcutLabel!,
                                                    style: TextStyle(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: colors.textMuted,
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
