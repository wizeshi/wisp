import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:wisp_installer/installation/models/install_log_entry.dart';
import 'package:wisp_installer/utils/theme.dart';

class InstallConsole extends StatefulWidget {
  const InstallConsole({
    super.key,
    required this.logs,
  });

  final List<InstallLogEntry> logs;

  @override
  State<InstallConsole> createState() => _InstallConsoleState();
}

class _InstallConsoleState extends State<InstallConsole> {
  final ScrollController _scrollController = ScrollController();

  @override
  void didUpdateWidget(covariant InstallConsole oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.logs.length != oldWidget.logs.length) {
      _scrollToBottom();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 150),
        curve: Curves.easeOut,
      );
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.installerColors;

    return Container(
      decoration: BoxDecoration(
        color: colors.chrome,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.borderSubtle),
      ),
      padding: const EdgeInsets.all(10),
      child: widget.logs.isEmpty
          ? Center(
              child: Text(
                'Waiting for output...',
                style: TextStyle(
                  fontSize: 12,
                  color: colors.textMuted,
                  fontFamily: Platform.isMacOS ? 'Menlo' : 'monospace',
                ),
              ),
            )
          : SelectionArea(
              child: ListView.builder(
                controller: _scrollController,
                itemCount: widget.logs.length,
                itemBuilder: (context, index) {
                  final entry = widget.logs[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1.5),
                    child: Text(
                      entry.formattedLine,
                      style: TextStyle(
                        fontSize: 11.5,
                        height: 1.4,
                        color: entry.isError
                            ? colors.danger
                            : colors.textSecondary,
                        fontFamily: Platform.isMacOS ? 'Menlo' : 'monospace',
                      ),
                    ),
                  );
                },
              ),
            ),
    );
  }
}
