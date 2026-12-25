// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';

/// A [CircularProgressIndicator] isolated in its own [RepaintBoundary] so
/// spinner frames never dirty enclosing rows, buttons, or viewports.
class WispSpinner extends StatelessWidget {
  final double? size;
  final double strokeWidth;
  final Color? color;
  final double? value;

  const WispSpinner({
    super.key,
    this.size,
    this.strokeWidth = 2.0,
    this.color,
    this.value,
  });

  @override
  Widget build(BuildContext context) {
    Widget indicator = CircularProgressIndicator(
      strokeWidth: strokeWidth,
      color: color,
      value: value,
    );
    if (size != null) {
      indicator = SizedBox(width: size, height: size, child: indicator);
    }
    return RepaintBoundary(child: indicator);
  }
}
