import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_installer/installation/services/provider_catalog_service.dart';

void main() {
  group('ProviderCatalogService Tests', () {
    List<InstallerProviderItem> buildSampleProviders() {
      return [
        InstallerProviderItem(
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
        InstallerProviderItem(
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
        InstallerProviderItem(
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
        InstallerProviderItem(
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

    test('uniqueKey distinguishes providers with same id across types', () {
      final providers = buildSampleProviders();
      final map = {for (final p in providers) p.uniqueKey: p};

      expect(map.length, 4);
      expect(map.keys, containsAll([
        'auth/spotify',
        'metadata/spotify',
        'audio/spotify',
        'lyrics/spotify',
      ]));
    });

    test('deselecting auth/spotify cascades to dependent spotify providers', () {
      final providers = buildSampleProviders();

      ProviderCatalogService.toggleProviderWithDependencies(
        providers,
        'auth/spotify',
        false,
      );

      for (final p in providers) {
        expect(p.isSelected, isFalse, reason: '${p.uniqueKey} should be deselected');
      }
    });

    test('selecting metadata/spotify automatically selects auth/spotify', () {
      final providers = buildSampleProviders();
      for (final p in providers) {
        p.isSelected = false;
      }

      ProviderCatalogService.toggleProviderWithDependencies(
        providers,
        'metadata/spotify',
        true,
      );

      final byKey = {for (final p in providers) p.uniqueKey: p};
      expect(byKey['metadata/spotify']!.isSelected, isTrue);
      expect(byKey['auth/spotify']!.isSelected, isTrue);
      expect(byKey['audio/spotify']!.isSelected, isFalse);
    });
  });
}
