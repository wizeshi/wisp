import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

class DownloadService {
  Future<File> download({
    required String url,
    required File destination,
    required void Function(int received, int? total) onProgress,
  }) async {
    final client = http.Client();
    IOSink? sink;

    try {
      await destination.parent.create(recursive: true);
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);

      if (response.statusCode != 200) {
        throw HttpException(
          'Download failed with HTTP ${response.statusCode}',
          uri: Uri.parse(url),
        );
      }

      final total = response.contentLength;
      sink = destination.openWrite();
      var received = 0;
      var lastEmitMs = 0;
      var lastEmittedFraction = -1.0;
      final clock = Stopwatch()..start();

      final progressTransformer =
          StreamTransformer<List<int>, List<int>>.fromHandlers(
        handleData: (chunk, out) {
          received += chunk.length;
          final nowMs = clock.elapsedMilliseconds;
          final hasTotal = total != null && total > 0;
          final fraction = hasTotal ? received / total : -1.0;
          final shouldEmit =
              (hasTotal &&
                  (received >= total ||
                      (fraction - lastEmittedFraction) >= 0.01)) ||
              (nowMs - lastEmitMs) >= 100 ||
              lastEmitMs == 0;
          if (shouldEmit) {
            lastEmitMs = nowMs;
            if (hasTotal) {
              lastEmittedFraction = fraction;
            }
            onProgress(received, total);
          }
          out.add(chunk);
        },
        handleDone: (out) {
          onProgress(received, total);
          out.close();
        },
      );

      await sink.addStream(response.stream.transform(progressTransformer));
      await sink.close();
      sink = null;
      return destination;
    } finally {
      await sink?.close();
      client.close();
    }
  }
}
