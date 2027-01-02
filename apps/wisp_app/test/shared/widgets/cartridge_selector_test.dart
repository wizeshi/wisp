// Copyright © 2026 wizeshi

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wisp/core/theme/app_theme.dart';
import 'package:wisp/data/models/metadata_cartridge.dart';
import 'package:wisp/shared/widgets/cartridges/cartridge_selector.dart';

class _NamedCartridge extends Fake implements MetadataCartridge {
  @override
  final String cartridgeId;
  @override
  final String displayName;

  _NamedCartridge(this.cartridgeId, this.displayName);
}

void main() {
  testWidgets(
    'CartridgeSelector opens popup wide enough to show full cartridge names without truncation',
    (tester) async {
      final cartridges = [
        _NamedCartridge('spotify', 'Spotify'),
        _NamedCartridge('youtube_music', 'YouTube Music Extended'),
      ];

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(appStyle: AppStyle.Spotify),
          home: Scaffold(
            body: Center(
              child: CartridgeSelector(
                cartridges: cartridges,
                selectedId: 'spotify',
                compact: true,
                onChanged: (_) {},
              ),
            ),
          ),
        ),
      );

      final triggerRect = tester.getRect(find.byType(CartridgeSelector));
      expect(triggerRect.width, lessThan(100));

      await tester.tap(find.byType(CartridgeSelector));
      await tester.pumpAndSettle();

      final menuLabel = find.text('YouTube Music Extended');
      expect(menuLabel, findsOneWidget);
      final menuLabelRect = tester.getRect(menuLabel);
      expect(menuLabelRect.width, greaterThan(120));
    },
  );
}
