// Copyright © 2026 wizeshi

import 'package:material_ui/material_ui.dart';

/// Owns a [TextEditingController] tied to this widget's lifecycle so the
/// controller is disposed after modal/dialog exit animations complete.
class OwnedTextControllerBuilder extends StatefulWidget {
  final String initialText;
  final Widget Function(
    BuildContext context,
    TextEditingController controller,
  ) builder;

  const OwnedTextControllerBuilder({
    super.key,
    this.initialText = '',
    required this.builder,
  });

  @override
  State<OwnedTextControllerBuilder> createState() =>
      _OwnedTextControllerBuilderState();
}

class _OwnedTextControllerBuilderState
    extends State<OwnedTextControllerBuilder> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initialText,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _controller);
}
