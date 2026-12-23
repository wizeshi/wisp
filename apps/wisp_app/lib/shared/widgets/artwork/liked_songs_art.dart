// Copyright © 2026 wizeshi

/// Liked Songs thumbnail widget
library;

import 'package:material_ui/material_ui.dart';

class LikedSongsArt extends StatelessWidget {
  final double? size;

  const LikedSongsArt({super.key, this.size});

  @override
  Widget build(BuildContext context) {
    final Widget iconChild;
    if (size != null) {
      iconChild = Icon(Icons.favorite, color: Colors.white, size: size! * 0.5);
    } else {
      iconChild = LayoutBuilder(
        builder: (context, constraints) {
          final hasFiniteBounds =
              constraints.maxWidth.isFinite && constraints.maxHeight.isFinite;
          final iconSize = hasFiniteBounds
              ? (constraints.maxWidth < constraints.maxHeight
                        ? constraints.maxWidth
                        : constraints.maxHeight) *
                    0.5
              : 24.0;
          return Icon(Icons.favorite, color: Colors.white, size: iconSize);
        },
      );
    }

    final child = Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF7B2FF7), Color(0xFFF6F0FF)],
        ),
      ),
      child: Center(child: iconChild),
    );

    if (size == null) return child;
    return SizedBox(width: size, height: size, child: child);
  }
}
