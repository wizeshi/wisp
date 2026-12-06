import 'package:flutter_test/flutter_test.dart';
import 'package:wisp/data/models/metadata_models.dart';
import 'package:wisp/data/sources/lyrics/js_lyrics_source.dart';

void main() {
  test('JsLyricsSource parses raw TTML payload with TtmlParser XML DOM', () {
    final source = JsLyricsSource(
      id: 'betterlyrics',
      name: 'BetterLyrics',
      supportedSyncModes: const {
        LyricsSyncMode.word,
        LyricsSyncMode.line,
        LyricsSyncMode.unsynced,
      },
      script: '',
    );

    const sampleTtml = '''
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
  <body>
    <div>
      <p begin="00:01.000" end="00:03.000">
        <span begin="00:01.000" end="00:01.500">Hello </span>
        <span begin="00:01.500" end="00:03.000">world</span>
      </p>
    </div>
  </body>
</tt>
''';

    final result = source.parseJsResultForTesting(
      {
        'format': 'ttml',
        'ttml': sampleTtml,
        'cartridge': 'betterlyrics',
        'cartridgeName': 'BetterLyrics',
      },
      LyricsSyncMode.word,
    );

    expect(result, isNotNull);
    expect(result!.cartridge, equals(LyricsCartridgeType.betterlyrics));
    expect(result.syncMode, equals(LyricsSyncMode.word));
    expect(result.lines.length, equals(1));
    expect(result.lines.first.words.length, equals(2));
    expect(result.lines.first.words.first.startTimeMs, equals(1000));
    expect(result.lines.first.words.last.endTimeMs, equals(3000));
  });

  test('JsLyricsSource stays backward-compatible with pre-parsed WLF lines JSON', () {
    final source = JsLyricsSource(
      id: 'lrclib',
      name: 'LRCLIB',
      script: '',
    );

    final result = source.parseJsResultForTesting(
      {
        'version': '1.0',
        'cartridge': 'lrclib',
        'syncMode': 'line',
        'lines': [
          {'content': 'Test line', 'startTimeMs': 2500},
        ],
      },
      LyricsSyncMode.line,
    );

    expect(result, isNotNull);
    expect(result!.cartridge, equals(LyricsCartridgeType.lrclib));
    expect(result.syncMode, equals(LyricsSyncMode.line));
    expect(result.lines.single.content, equals('Test line'));
  });
}
