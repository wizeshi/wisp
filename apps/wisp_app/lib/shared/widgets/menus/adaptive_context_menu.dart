// Copyright © 2026 wizeshi

library;

import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/l10n/l10n.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// Test-only override to force mobile bottom-sheet or desktop menu rendering.
@visibleForTesting
bool? debugForceMobileContextMenu;

typedef ContextMenuActionCallback =
    FutureOr<void> Function(BuildContext context);
typedef ContextMenuHeaderBuilder = Widget Function(BuildContext context);

class ContextMenuAction {
  final String id;
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final Widget? customLeading;
  final Widget? customTrailing;
  final WidgetBuilder? customTrailingBuilder;
  final bool enabled;
  final bool destructive;
  final bool keepOpenOnSelect;
  final bool dividerBefore;
  final double? submenuMaxHeightFactor;
  final List<ContextMenuAction> children;
  final ContextMenuActionCallback? onSelected;

  const ContextMenuAction({
    required this.id,
    required this.label,
    this.icon,
    this.iconColor,
    this.customLeading,
    this.customTrailing,
    this.customTrailingBuilder,
    this.enabled = true,
    this.destructive = false,
    this.keepOpenOnSelect = false,
    this.dividerBefore = false,
    this.submenuMaxHeightFactor,
    this.children = const [],
    this.onSelected,
  });

  bool get hasChildren => children.isNotEmpty;
}

Future<void> showAdaptiveContextMenu({
  required BuildContext context,
  required List<ContextMenuAction> actions,
  Offset? globalPosition,
  Rect? anchorRect,
  ContextMenuHeaderBuilder? mobileHeaderBuilder,
  String? barrierLabel,
}) async {
  if (actions.isEmpty) return;
  final desktop = debugForceMobileContextMenu == true
      ? false
      : (debugForceMobileContextMenu == false ? true : _isDesktop);
  if (desktop) {
    final overlay =
        Overlay.of(context, rootOverlay: true).context.findRenderObject()
            as RenderBox;
    final Rect anchor;
    if (anchorRect != null) {
      anchor = anchorRect;
    } else if (globalPosition != null) {
      anchor = Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1);
    } else {
      final box = context.findRenderObject();
      if (box is RenderBox && box.hasSize) {
        anchor = Rect.fromPoints(
          box.localToGlobal(Offset.zero, ancestor: overlay),
          box.localToGlobal(
            box.size.bottomRight(Offset.zero),
            ancestor: overlay,
          ),
        );
      } else {
        anchor = const Rect.fromLTWH(0, 0, 1, 1);
      }
    }
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: barrierLabel ?? context.l10n.commonDismiss,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (dialogContext, animation, secondaryAnimation) {
        return _DesktopContextMenuDialog(
          anchorRect: anchor,
          overlaySize: overlay.size,
          actions: actions,
        );
      },
    );
    return;
  }

  await _showMobileContextMenu(
    context,
    actions: actions,
    headerBuilder: mobileHeaderBuilder,
  );
}

bool get _isDesktop => isDesktopPlatform;

Future<void> _showMobileContextMenu(
  BuildContext context, {
  required List<ContextMenuAction> actions,
  ContextMenuHeaderBuilder? headerBuilder,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    useSafeArea: true,
    isScrollControlled: true,
    isDismissible: true,
    enableDrag: true,
    backgroundColor: context.colors.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
    ),
    builder: (sheetContext) {
      return _MobileContextMenuSheet(
        parentContext: context,
        actions: actions,
        headerBuilder: headerBuilder,
      );
    },
  );
}

class _MobileMenuPage {
  final List<ContextMenuAction> actions;
  final ContextMenuHeaderBuilder? headerBuilder;
  final String? title;

  const _MobileMenuPage({
    required this.actions,
    this.headerBuilder,
    this.title,
  });
}

class _MobileContextMenuSheet extends StatefulWidget {
  final BuildContext parentContext;
  final List<ContextMenuAction> actions;
  final ContextMenuHeaderBuilder? headerBuilder;

  const _MobileContextMenuSheet({
    required this.parentContext,
    required this.actions,
    this.headerBuilder,
  });

  @override
  State<_MobileContextMenuSheet> createState() =>
      _MobileContextMenuSheetState();
}

class _MobileContextMenuSheetState extends State<_MobileContextMenuSheet> {
  late final List<_MobileMenuPage> _stack;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();
    _stack = [
      _MobileMenuPage(
        actions: widget.actions,
        headerBuilder: widget.headerBuilder,
      ),
    ];
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _openSubmenu(ContextMenuAction action) {
    setState(() {
      _stack.add(
        _MobileMenuPage(
          actions: action.children,
          title: action.label,
        ),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  void _popSubmenu() {
    if (_stack.length <= 1) return;
    setState(() {
      _stack.removeLast();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }
    });
  }

  Future<void> _handleActionTap(ContextMenuAction action) async {
    if (!action.enabled) return;
    if (action.hasChildren) {
      _openSubmenu(action);
      return;
    }

    final actionContext =
        action.keepOpenOnSelect ? context : widget.parentContext;
    if (!action.keepOpenOnSelect) {
      Navigator.of(context).pop();
    }
    await action.onSelected?.call(actionContext);
    if (action.keepOpenOnSelect && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final currentPage = _stack.last;
    final isSubmenu = _stack.length > 1;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return SafeArea(
      top: false,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              margin: const EdgeInsets.only(top: 10, bottom: 8),
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: colors.textMuted,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            if (isSubmenu) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 12, 4),
                child: Row(
                  children: [
                    GenericIconButton(
                      icon: Icon(Icons.arrow_back, color: colors.textPrimary),
                      onPressed: _popSubmenu,
                      tooltip: context.l10n.commonBack,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        currentPage.title ?? '',
                        style: TextStyle(
                          color: colors.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: colors.borderSubtle),
            ] else if (currentPage.headerBuilder != null) ...[
              currentPage.headerBuilder!(context),
              const SizedBox(height: 10),
              Divider(height: 1, color: colors.borderSubtle),
            ],
            Flexible(
              child: WispListView.builder(
                controller: _scrollController,
                shrinkWrap: true,
                primary: false,
                physics: const ClampingScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 6),
                itemCount: currentPage.actions.length,
                itemBuilder: (itemContext, index) {
                  final action = currentPage.actions[index];
                  final tile = _MobileMenuTile(
                    action: action,
                    onSelected: () => _handleActionTap(action),
                  );
                  if (index > 0 && action.dividerBefore) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Divider(
                          height: 9,
                          thickness: 1,
                          indent: 12,
                          endIndent: 12,
                          color: colors.borderSubtle,
                        ),
                        tile,
                      ],
                    );
                  }
                  return tile;
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MobileMenuTile extends StatelessWidget {
  final ContextMenuAction action;
  final Future<void> Function() onSelected;

  const _MobileMenuTile({required this.action, required this.onSelected});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = action.destructive ? Colors.redAccent : colors.textPrimary;
    final resolvedIconColor = action.iconColor ?? color;

    final leading = action.customLeading ??
        (action.icon != null
            ? Icon(
                action.icon,
                color: action.enabled ? resolvedIconColor : colors.textMuted,
              )
            : null);

    final trailing = action.customTrailingBuilder?.call(context) ??
        action.customTrailing ??
        (action.hasChildren
            ? Icon(Icons.chevron_right, color: colors.textSecondary)
            : null);

    return ListTile(
      enabled: action.enabled,
      leading: leading,
      title: Text(
        action.label,
        style: TextStyle(color: action.enabled ? color : colors.textMuted),
      ),
      trailing: trailing,
      onTap: onSelected,
    );
  }
}

class _DesktopContextMenuDialog extends StatefulWidget {
  final Rect anchorRect;
  final Size overlaySize;
  final List<ContextMenuAction> actions;

  const _DesktopContextMenuDialog({
    required this.anchorRect,
    required this.overlaySize,
    required this.actions,
  });

  @override
  State<_DesktopContextMenuDialog> createState() =>
      _DesktopContextMenuDialogState();
}

class _DesktopContextMenuDialogState extends State<_DesktopContextMenuDialog> {
  static const double _menuWidth = 260;
  static const double _itemHeight = 42;
  static const double _menuVerticalPadding = 8;
  static const double _screenMargin = 8;

  final List<_DesktopMenuLevelState> _levels = [];
  final Set<int> _hoveredLevels = <int>{};

  Timer? _closeSubmenuTimer;
  Timer? _pendingHoverTimer;
  Offset _pointerPosition = Offset.zero;

  @override
  void initState() {
    super.initState();
    final double proposedX;
    if (widget.anchorRect.width > 1) {
      if (widget.anchorRect.center.dx > widget.overlaySize.width / 2) {
        proposedX = widget.anchorRect.right - _menuWidth;
      } else {
        proposedX = widget.anchorRect.left;
      }
    } else {
      proposedX = widget.anchorRect.left;
    }

    final double proposedY;
    final dividerCount = widget.actions
        .skip(1)
        .where((a) => a.dividerBefore)
        .length;
    final menuH = _menuHeight(
      widget.actions.length,
      dividerCount: dividerCount,
    );
    if (widget.anchorRect.bottom + menuH >
            widget.overlaySize.height - _screenMargin &&
        widget.anchorRect.top - menuH >= _screenMargin) {
      proposedY = widget.anchorRect.top - menuH;
    } else {
      proposedY = widget.anchorRect.bottom;
    }

    final rootPosition = _clampMenuPosition(
      Offset(proposedX, proposedY),
      itemCount: widget.actions.length,
    );
    _levels.add(
      _DesktopMenuLevelState(
        level: 0,
        actions: widget.actions,
        position: rootPosition,
        rect: _menuRect(rootPosition, widget.actions.length),
      ),
    );
  }

  @override
  void dispose() {
    _closeSubmenuTimer?.cancel();
    _pendingHoverTimer?.cancel();
    super.dispose();
  }

  Rect _menuRect(Offset position, int itemCount, {double? maxHeight}) {
    final height = _menuHeight(itemCount, maxHeight: maxHeight);
    return Rect.fromLTWH(position.dx, position.dy, _menuWidth, height);
  }

  double _menuHeight(int itemCount, {double? maxHeight, int dividerCount = 0}) {
    final naturalHeight =
        itemCount * _itemHeight + dividerCount * 9.0 + (_menuVerticalPadding * 2);
    if (maxHeight != null) {
      return math.min(naturalHeight, maxHeight);
    }
    return naturalHeight;
  }

  Offset _clampMenuPosition(
    Offset proposed, {
    required int itemCount,
    double? maxHeight,
  }) {
    final height = _menuHeight(itemCount, maxHeight: maxHeight);
    final maxLeft = math.max(
      _screenMargin,
      widget.overlaySize.width - _menuWidth - _screenMargin,
    );
    final maxTop = math.max(
      _screenMargin,
      widget.overlaySize.height - height - _screenMargin,
    );
    return Offset(
      proposed.dx.clamp(_screenMargin, maxLeft),
      proposed.dy.clamp(_screenMargin, maxTop),
    );
  }

  void _onActionHovered({
    required int level,
    required ContextMenuAction action,
    required Rect rowRect,
  }) {
    _closeSubmenuTimer?.cancel();

    // If a submenu is currently open at level + 1
    if (_levels.length > level + 1) {
      final activeSubmenu = _levels[level + 1];
      if (activeSubmenu.parentRowRect == rowRect) {
        _pendingHoverTimer?.cancel();
        return;
      }

      final parentRect = activeSubmenu.parentRowRect;
      if (parentRect != null &&
          _isPointerInGraceZone(
            pointer: _pointerPosition,
            parentRect: parentRect,
            submenuRect: activeSubmenu.rect,
          )) {
        _pendingHoverTimer?.cancel();
        _pendingHoverTimer = Timer(const Duration(milliseconds: 280), () {
          if (!mounted) return;
          if (!_hoveredLevels.contains(level + 1)) {
            _applyActionHovered(
              level: level,
              action: action,
              rowRect: rowRect,
            );
          }
        });
        return;
      }
    }

    _pendingHoverTimer?.cancel();
    _applyActionHovered(level: level, action: action, rowRect: rowRect);
  }

  void _applyActionHovered({
    required int level,
    required ContextMenuAction action,
    required Rect rowRect,
  }) {
    if (!action.hasChildren) {
      if (_levels.length > level + 1) {
        setState(() {
          _levels.removeRange(level + 1, _levels.length);
        });
      }
      return;
    }

    final openRightX = rowRect.right + 2;
    final openLeftX = rowRect.left - _menuWidth - 2;
    final submenuItems = action.children;
    final double? maxHeight = action.submenuMaxHeightFactor != null
        ? widget.overlaySize.height * action.submenuMaxHeightFactor!
        : null;

    var target = Offset(openRightX, rowRect.top - _menuVerticalPadding);
    if (openRightX + _menuWidth > widget.overlaySize.width - _screenMargin) {
      target = Offset(openLeftX, target.dy);
    }
    target = _clampMenuPosition(
      target,
      itemCount: submenuItems.length,
      maxHeight: maxHeight,
    );

    final submenu = _DesktopMenuLevelState(
      level: level + 1,
      actions: submenuItems,
      position: target,
      parentRowRect: rowRect,
      rect: _menuRect(target, submenuItems.length, maxHeight: maxHeight),
      maxHeight: maxHeight,
    );

    setState(() {
      if (_levels.length > level + 1) {
        _levels.removeRange(level + 1, _levels.length);
      }
      _levels.add(submenu);
    });
  }

  void _scheduleSubmenuClose({
    required int level,
    required Rect parentRowRect,
  }) {
    _closeSubmenuTimer?.cancel();
    _closeSubmenuTimer = Timer(const Duration(milliseconds: 220), () {
      final submenuLevel = level + 1;
      if (_hoveredLevels.contains(submenuLevel)) {
        return;
      }

      _DesktopMenuLevelState? submenu;
      for (final entry in _levels) {
        if (entry.level == submenuLevel) {
          submenu = entry;
          break;
        }
      }
      if (submenu == null) {
        return;
      }

      final shouldKeepOpen = _isPointerInGraceZone(
        pointer: _pointerPosition,
        parentRect: parentRowRect,
        submenuRect: submenu.rect,
      );
      if (shouldKeepOpen) {
        _scheduleSubmenuClose(level: level, parentRowRect: parentRowRect);
        return;
      }

      if (!mounted) return;
      setState(() {
        _levels.removeWhere((entry) => entry.level >= submenuLevel);
      });
    });
  }

  bool _isPointerInGraceZone({
    required Offset pointer,
    required Rect parentRect,
    required Rect submenuRect,
  }) {
    if (submenuRect.contains(pointer)) return true;

    final isSubmenuOnRight = submenuRect.left >= parentRect.right - 10;
    final parentTop =
        isSubmenuOnRight ? parentRect.topRight : parentRect.topLeft;
    final parentBottom =
        isSubmenuOnRight ? parentRect.bottomRight : parentRect.bottomLeft;
    final submenuTop =
        isSubmenuOnRight ? submenuRect.topLeft : submenuRect.topRight;
    final submenuBottom =
        isSubmenuOnRight ? submenuRect.bottomLeft : submenuRect.bottomRight;

    final bridgeRect = Rect.fromLTRB(
      math.min(parentTop.dx, submenuTop.dx) - 10,
      math.min(parentRect.top, submenuRect.top) - 12,
      math.max(parentTop.dx, submenuTop.dx) + 10,
      math.max(parentRect.bottom, submenuRect.bottom) + 12,
    );

    if (bridgeRect.contains(pointer)) return true;

    final upperTriangle = _Triangle(parentTop, parentBottom, submenuTop);
    final lowerTriangle = _Triangle(parentTop, parentBottom, submenuBottom);

    return upperTriangle.contains(pointer) || lowerTriangle.contains(pointer);
  }

  Future<void> _onActionSelected(ContextMenuAction action) async {
    if (!action.enabled || action.hasChildren) return;
    if (!action.keepOpenOnSelect) {
      Navigator.of(context).pop();
    }
    await action.onSelected?.call(context);
    if (action.keepOpenOnSelect && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      onHover: (event) {
        _pointerPosition = event.position;
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
          for (final levelState in _levels)
            Positioned(
              left: levelState.position.dx,
              top: levelState.position.dy,
              width: _menuWidth,
              child: RepaintBoundary(
                key: ValueKey('menu_level_${levelState.level}'),
                child: MouseRegion(
                  onEnter: (_) {
                    _hoveredLevels.add(levelState.level);
                    _closeSubmenuTimer?.cancel();
                    _pendingHoverTimer?.cancel();
                  },
                  onExit: (_) {
                    _hoveredLevels.remove(levelState.level);
                  },
                  child: Material(
                    color: context.colors.surfaceElevated,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                      side: BorderSide(color: context.colors.borderSubtle),
                    ),
                    elevation: 14,
                    clipBehavior: Clip.antiAlias,
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxHeight: levelState.maxHeight ?? double.infinity,
                      ),
                      child: WispSingleChildScrollView(
                        padding: const EdgeInsets.symmetric(
                          vertical: _menuVerticalPadding,
                        ),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var i = 0; i < levelState.actions.length; i++) ...[
                              if (i > 0 && levelState.actions[i].dividerBefore)
                                Divider(
                                  height: 9,
                                  thickness: 1,
                                  indent: 8,
                                  endIndent: 8,
                                  color: context.colors.borderSubtle,
                                ),
                              _DesktopActionTile(
                                action: levelState.actions[i],
                                onHovered: (rowRect) {
                                  _onActionHovered(
                                    level: levelState.level,
                                    action: levelState.actions[i],
                                    rowRect: rowRect,
                                  );
                                },
                                onExit: (rowRect) {
                                  if (!levelState.actions[i].hasChildren) return;
                                  _scheduleSubmenuClose(
                                    level: levelState.level,
                                    parentRowRect: rowRect,
                                  );
                                },
                                onTap: () =>
                                    _onActionSelected(levelState.actions[i]),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DesktopActionTile extends StatelessWidget {
  final ContextMenuAction action;
  final ValueChanged<Rect> onHovered;
  final ValueChanged<Rect> onExit;
  final VoidCallback onTap;

  const _DesktopActionTile({
    required this.action,
    required this.onHovered,
    required this.onExit,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final color = action.destructive ? Colors.redAccent : colors.textPrimary;
    final iconColor = action.enabled
        ? (action.iconColor ?? color.withValues(alpha: 0.9))
        : colors.textMuted;

    final leading = action.customLeading ??
        (action.icon != null
            ? Icon(action.icon, color: iconColor, size: 18)
            : const SizedBox(width: 18));

    final trailing = action.customTrailingBuilder?.call(context) ??
        action.customTrailing ??
        (action.hasChildren
            ? Icon(
                Icons.chevron_right,
                color: action.enabled ? colors.textSecondary : colors.textMuted,
                size: 18,
              )
            : null);

    return Builder(
      builder: (tileContext) {
        return MouseRegion(
          cursor: action.enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) {
            final box = tileContext.findRenderObject() as RenderBox?;
            if (box == null) return;
            final rect = Rect.fromPoints(
              box.localToGlobal(Offset.zero),
              box.localToGlobal(box.size.bottomRight(Offset.zero)),
            );
            onHovered(rect);
          },
          onExit: (_) {
            final box = tileContext.findRenderObject() as RenderBox?;
            if (box == null) return;
            final rect = Rect.fromPoints(
              box.localToGlobal(Offset.zero),
              box.localToGlobal(box.size.bottomRight(Offset.zero)),
            );
            onExit(rect);
          },
          child: InkWell(
            mouseCursor: action.enabled
                ? SystemMouseCursors.click
                : SystemMouseCursors.basic,
            onTap: action.enabled ? onTap : null,
            child: SizedBox(
              height: _DesktopContextMenuDialogState._itemHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Row(
                  children: [
                    leading,
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        action.label,
                        style: TextStyle(
                          color: action.enabled ? color : colors.textMuted,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: 8),
                      trailing,
                    ],
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _DesktopMenuLevelState {
  final int level;
  final List<ContextMenuAction> actions;
  final Offset position;
  final Rect rect;
  final Rect? parentRowRect;
  final double? maxHeight;

  _DesktopMenuLevelState({
    required this.level,
    required this.actions,
    required this.position,
    required this.rect,
    this.parentRowRect,
    this.maxHeight,
  });
}

class _Triangle {
  final Offset a;
  final Offset b;
  final Offset c;

  const _Triangle(this.a, this.b, this.c);

  bool contains(Offset point) {
    final denominator =
        ((b.dy - c.dy) * (a.dx - c.dx) + (c.dx - b.dx) * (a.dy - c.dy));
    if (denominator == 0) return false;
    final w1 =
        ((b.dy - c.dy) * (point.dx - c.dx) +
            (c.dx - b.dx) * (point.dy - c.dy)) /
        denominator;
    final w2 =
        ((c.dy - a.dy) * (point.dx - c.dx) +
            (a.dx - c.dx) * (point.dy - c.dy)) /
        denominator;
    final w3 = 1 - w1 - w2;
    return w1 >= 0 && w2 >= 0 && w3 >= 0;
  }
}
