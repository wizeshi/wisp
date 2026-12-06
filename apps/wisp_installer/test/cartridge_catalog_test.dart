import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_installer/installation/services/cartridge_catalog_service.dart';
import 'package:wisp_installer/utils/theme.dart';
import 'package:wisp_installer/views/cartridge_select.dart';

void main() {
  group('CartridgeCatalogService Tests', () {
    List<InstallerCartridgeItem> buildSampleCartridges() {
      return [
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify Auth',
          type: 'auth',
          version: '1.0.0',
          description: 'Auth',
          author: 'wizeshi',
          path: 'auth/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const [],
          isSelected: true,
        ),
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify',
          type: 'metadata',
          version: '1.3.2',
          description: 'Metadata',
          author: 'wizeshi',
          path: 'metadata/spotify',
          files: const ['manifest.json', 'index.js', 'icon.svg'],
          capabilities: const ['search'],
          dependencies: const ['auth/spotify'],
          isSelected: true,
        ),
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify Audio',
          type: 'audio',
          version: '1.0.0',
          description: 'Audio',
          author: 'wizeshi',
          path: 'audio/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const [],
          dependencies: const ['auth/spotify'],
          isSelected: true,
        ),
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify Lyrics',
          type: 'lyrics',
          version: '1.0.0',
          description: 'Lyrics',
          author: 'wizeshi',
          path: 'lyrics/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const ['word'],
          dependencies: const ['auth/spotify'],
          isSelected: true,
        ),
      ];
    }

    test('uniqueKey distinguishes cartridges with same id across types', () {
      final cartridges = buildSampleCartridges();
      final map = {for (final p in cartridges) p.uniqueKey: p};

      expect(map.length, 4);
      expect(map.keys, containsAll([
        'auth/spotify',
        'metadata/spotify',
        'audio/spotify',
        'lyrics/spotify',
      ]));
    });

    test('deselecting auth/spotify cascades to dependent spotify cartridges', () {
      final cartridges = buildSampleCartridges();

      CartridgeCatalogService.toggleCartridgeWithDependencies(
        cartridges,
        'auth/spotify',
        false,
      );

      for (final p in cartridges) {
        expect(p.isSelected, isFalse, reason: '${p.uniqueKey} should be deselected');
      }
    });

    test('selecting metadata/spotify automatically selects auth/spotify', () {
      final cartridges = buildSampleCartridges();
      for (final p in cartridges) {
        p.isSelected = false;
      }

      CartridgeCatalogService.toggleCartridgeWithDependencies(
        cartridges,
        'metadata/spotify',
        true,
      );

      final byKey = {for (final p in cartridges) p.uniqueKey: p};
      expect(byKey['metadata/spotify']!.isSelected, isTrue);
      expect(byKey['auth/spotify']!.isSelected, isTrue);
      expect(byKey['audio/spotify']!.isSelected, isFalse);
    });

    test('parses object dependencies in InstallerCartridgeItem.fromJson', () {
      final item = InstallerCartridgeItem.fromJson({
        'id': 'apple-music',
        'name': 'Apple Music',
        'type': 'metadata',
        'version': '1.0.0',
        'entry': 'bundle.js',
        'dependencies': [
          {'id': 'auth/apple-music', 'repo': 'bob/cartridges@main', 'minVersion': '1.0.0'},
        ],
      });
      expect(item.dependencies, ['auth/apple-music']);
      expect(item.files, ['manifest.json', 'bundle.js']);
    });
  });

  testWidgets(
    'CartridgeSelectStep renders trust disclaimer banner and dispatches toggle',
    (tester) async {
      final cartridges = [
        InstallerCartridgeItem(
          id: 'spotify',
          name: 'Spotify',
          type: 'metadata',
          version: '1.3.2',
          description: 'Metadata',
          author: 'wizeshi',
          path: 'metadata/spotify',
          files: const ['manifest.json', 'index.js'],
          capabilities: const ['search'],
          dependencies: const ['auth/spotify'],
          isSelected: true,
        ),
      ];
      String? toggledKey;
      bool? toggledVal;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.dark(),
          home: Scaffold(
            body: CartridgeSelectStep(
              cartridges: cartridges,
              installedCartridgeKeys: const {},
              isLoading: false,
              errorMessage: null,
              onRetry: () {},
              onToggleCartridge: (key, selected) {
                toggledKey = key;
                toggledVal = selected;
              },
              onSelectAll: () {},
              onDeselectAll: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      expect(
        find.text(
          'Cartridges execute JavaScript code inside wisp. Only install cartridges from trusted authors.',
        ),
        findsOneWidget,
      );
      expect(find.text('Spotify'), findsOneWidget);
      await tester.tap(find.text('Spotify'));
      await tester.pump();
      expect(toggledKey, 'metadata/spotify');
      expect(toggledVal, isFalse);
    },
  );
}
