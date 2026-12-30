import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wisp/features/settings/state/shortcut_registry.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await WispShortcutRegistry.instance.resetAll();
  });

  group('KeyShortcutBinding & WispShortcutRegistry', () {
    test('parse, serialize, and displayLabel round-trip', () {
      final b = KeyShortcutBinding.parse('Ctrl+Shift+Left');
      expect(b, isNotNull);
      expect(b!.ctrl, isTrue);
      expect(b.shift, isTrue);
      expect(b.alt, isFalse);
      expect(b.serialize(), equals('Ctrl+Shift+Left'));
      expect(b.displayLabel(), contains('←'));
    });

    test('setBinding displaces conflicting action and resetAll restores defaults', () async {
      final reg = WispShortcutRegistry.instance;
      final qBinding = reg.bindingFor(WispShortcutAction.toggleQueue)!;

      final displaced = await reg.setBinding(
        WispShortcutAction.toggleLyrics,
        qBinding,
      );
      expect(displaced, equals(WispShortcutAction.toggleQueue));
      expect(reg.bindingFor(WispShortcutAction.toggleQueue), isNull);
      expect(reg.bindingFor(WispShortcutAction.toggleLyrics), equals(qBinding));
      expect(reg.hasAnyOverrides, isTrue);

      await reg.resetAll();
      expect(reg.hasAnyOverrides, isFalse);
      expect(
        reg.bindingFor(WispShortcutAction.toggleQueue)?.key,
        equals(LogicalKeyboardKey.keyQ),
      );
      expect(
        reg.bindingFor(WispShortcutAction.toggleLyrics)?.key,
        equals(LogicalKeyboardKey.keyL),
      );
    });

    test('worksWhileTyping is true only for search and zoom', () {
      expect(WispShortcutAction.search.worksWhileTyping, isTrue);
      expect(WispShortcutAction.zoomIn.worksWhileTyping, isTrue);
      expect(WispShortcutAction.playPause.worksWhileTyping, isFalse);
      expect(WispShortcutAction.mute.worksWhileTyping, isFalse);
    });
  });
}
