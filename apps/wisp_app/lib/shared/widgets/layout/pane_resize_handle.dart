// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';

/// Shared subtle vertical divider handle used to resize desktop sidebars.
class PaneResizeHandle extends StatefulWidget {
  final ValueChanged<double> onResize;
  final bool drawSeparator;

  const PaneResizeHandle({
    super.key,
    required this.onResize,
    this.drawSeparator = true,
  });

  @override
  State<PaneResizeHandle> createState() => _PaneResizeHandleState();
}

class _PaneResizeHandleState extends State<PaneResizeHandle> {
  bool _hovering = false;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: MouseRegion(
        cursor: SystemMouseCursors.resizeColumn,
        onEnter: (_) {
          if (!_hovering) setState(() => _hovering = true);
        },
        onExit: (_) {
          if (_hovering) setState(() => _hovering = false);
        },
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragUpdate: (details) => widget.onResize(details.delta.dx),
          child: SizedBox(
            width: 8,
            child: widget.drawSeparator
                ? Center(
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 120),
                      width: _hovering ? 2 : 1,
                      color: _hovering ? colors.border : colors.borderSubtle,
                    ),
                  )
                : null,
          ),
        ),
      ),
    );
  }
}
