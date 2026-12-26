// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/core/utils/platform_utils.dart';
import 'package:wisp/shared/widgets/display/smooth_scroll.dart';
import 'package:wisp/shared/widgets/style/generic_button.dart';

/// A horizontally scrolling row of cards, with a title header, edge fade,
/// and hover-revealed scroll arrows on desktop.
///
/// This replaces three near-identical, independently built horizontal
/// scrollers (`_ScrollableCardSection` in home.dart, `_HorizontalRailSection`
/// in search.dart, `_HorizontalScrollableSection` in user_detail.dart) —
/// none of which virtualized their contents. All three laid every card out
/// via `SingleChildScrollView` + `Row`, so every card in every rail stayed
/// alive and laid out even while scrolled far off-screen.
///
/// `CardRail` builds items lazily with `ListView.builder` instead: pass
/// raw [items] and an [itemBuilder] that constructs a card from one item,
/// rather than a pre-built `List<Widget>`. Building cards is deferred to
/// exactly the items near the viewport — swap in `TrackCard`/`AlbumCard`/
/// etc. as the builder for each entity type.
class CardRail<T> extends StatefulWidget {
  final String title;
  final bool showTitle;
  final List<T> items;
  final Widget Function(BuildContext context, T item) itemBuilder;

  /// Width of each item. Used to size scroll steps and, when
  /// [expandItemsToRailWidth] is set, ignored in favor of the rail's own
  /// width. Should match the width the [itemBuilder]'s cards render at.
  final double itemWidth;

  /// Height reserved for the horizontally-scrolling row itself. A
  /// horizontal `ListView` (unlike `SingleChildScrollView`) always defers
  /// to whatever height its parent provides rather than sizing itself to
  /// its children — and since `CardRail` normally sits inside a vertically
  /// scrolling parent (which gives it *unbounded* height), it must be told
  /// an explicit height rather than trying to infer one.
  ///
  /// Defaults to a value that fits [GenericCard] at [itemWidth] (its
  /// square artwork, plus its padding/title/subtitle rows below). If the
  /// [itemBuilder] renders a different shape — e.g. [SpecialCard] via
  /// [expandItemsToRailWidth] — pass the height that shape actually needs
  /// instead of relying on the default.
  final double itemHeight;

  final double itemSpacing;

  /// When true, each item takes the full width of the rail instead of
  /// [itemWidth] — for a rail that's really just one full-bleed item at a
  /// time (e.g. a single promotional `SpecialCard`) rather than a strip of
  /// same-size cards.
  final bool expandItemsToRailWidth;

  const CardRail({
    super.key,
    required this.title,
    required this.items,
    required this.itemBuilder,
    this.showTitle = true,
    this.itemWidth = 200,
    double? itemHeight,
    this.itemSpacing = 16,
    this.expandItemsToRailWidth = false,
  }) : itemHeight = itemHeight ?? itemWidth + 57;

  @override
  State<CardRail<T>> createState() => _CardRailState<T>();
}

class _CardRailState<T> extends State<CardRail<T>> {
  final ScrollController _controller = ScrollController(
    keepScrollOffset: false,
  );
  final ValueNotifier<({bool canLeft, bool canRight, bool hovered})>
      _overlayNotifier = ValueNotifier<({bool canLeft, bool canRight, bool hovered})>(
        (canLeft: false, canRight: false, hovered: false),
      );

  @override
  void initState() {
    super.initState();
    _controller.addListener(_updateArrows);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrows());
  }

  @override
  void didUpdateWidget(CardRail<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateArrows());
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_updateArrows);
    _controller.dispose();
    _overlayNotifier.dispose();
    super.dispose();
  }

  void _updateArrows() {
    if (!_controller.hasClients) return;
    final maxExtent = _controller.position.maxScrollExtent;
    final offset = _controller.offset;
    final canLeft = offset > 4;
    final canRight = offset < (maxExtent - 4);
    final current = _overlayNotifier.value;
    if (canLeft == current.canLeft && canRight == current.canRight) return;
    _overlayNotifier.value = (
      canLeft: canLeft,
      canRight: canRight,
      hovered: current.hovered,
    );
  }

  void _setHovered(bool hovered) {
    final current = _overlayNotifier.value;
    if (current.hovered == hovered) return;
    _overlayNotifier.value = (
      canLeft: current.canLeft,
      canRight: current.canRight,
      hovered: hovered,
    );
  }

  void _scrollBy(double delta) {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + delta).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  bool get _isDesktop => isDesktopPlatform;

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final isDesktop = _isDesktop;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (widget.showTitle)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              widget.title,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: context.colors.textPrimary,
              ),
            ),
          ),
        SizedBox(
          height: widget.itemHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final itemExtent = widget.expandItemsToRailWidth
                  ? constraints.maxWidth
                  : widget.itemWidth + widget.itemSpacing;
              return MouseRegion(
                cursor: SystemMouseCursors.basic,
                onEnter: isDesktop ? (_) => _setHovered(true) : null,
                onExit: isDesktop ? (_) => _setHovered(false) : null,
                child: Stack(
                  children: [
                    WispListView.builder(
                      controller: _controller,
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.only(bottom: 4),
                      itemCount: widget.items.length,
                      itemExtent: itemExtent,
                      addAutomaticKeepAlives: false,
                      itemBuilder: (context, index) {
                        final card = widget.itemBuilder(
                          context,
                          widget.items[index],
                        );
                        if (widget.expandItemsToRailWidth) {
                          return card;
                        }
                        return Padding(
                          padding: EdgeInsets.only(right: widget.itemSpacing),
                          child: card,
                        );
                      },
                    ),
                    RepaintBoundary(
                      child: ValueListenableBuilder<
                        ({bool canLeft, bool canRight, bool hovered})
                      >(
                        valueListenable: _overlayNotifier,
                        builder: (context, state, _) {
                          final showArrows = isDesktop && state.hovered;
                          if (!state.canRight && !showArrows) {
                            return const SizedBox.shrink();
                          }
                          return Stack(
                            children: [
                              if (state.canRight)
                                Positioned(
                                  top: 0,
                                  bottom: 0,
                                  right: 0,
                                  child: IgnorePointer(
                                    child: Container(
                                      width: 52,
                                      decoration: BoxDecoration(
                                        gradient: LinearGradient(
                                          begin: Alignment.centerLeft,
                                          end: Alignment.centerRight,
                                          colors: [
                                            Colors.transparent,
                                            context.colors.canvas.withValues(
                                              alpha: 0.78,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              if (showArrows && state.canLeft)
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  child: Center(
                                    child: _ScrollArrowButton(
                                      icon: Icons.chevron_left,
                                      onPressed: () =>
                                          _scrollBy(-widget.itemWidth * 1.5),
                                    ),
                                  ),
                                ),
                              if (showArrows && state.canRight)
                                Positioned(
                                  right: 0,
                                  top: 0,
                                  bottom: 0,
                                  child: Center(
                                    child: _ScrollArrowButton(
                                      icon: Icons.chevron_right,
                                      onPressed: () =>
                                          _scrollBy(widget.itemWidth * 1.5),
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
              );
            },
          ),
        ),
        SizedBox(height: isDesktop ? 16 : 4),
      ],
    );
  }
}

class _ScrollArrowButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onPressed;

  const _ScrollArrowButton({required this.icon, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Material(
      color: colors.isDark
          ? Colors.black.withValues(alpha: 0.5)
          : colors.surfaceElevated.withValues(alpha: 0.92),
      shape: const CircleBorder(),
      child: GenericIconButton(
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        minimumSize: const Size(40, 40),
        padding: EdgeInsets.zero,
        iconSize: 24,
        icon: Icon(icon, color: colors.textPrimary),
        onPressed: onPressed,
        splashRadius: 18,
      ),
    );
  }
}
