import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_innertubex_manager/wisp_innertubex_manager.dart';

class _FakeIOSink implements IOSink {
  final List<String> lines = [];
  final Completer<void> _done = Completer<void>();
  bool closed = false;

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {}

  @override
  void addError(Object error, [StackTrace? stackTrace]) {}

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.drain<void>();
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!_done.isCompleted) _done.complete();
  }

  @override
  Future<void> get done => _done.future;

  @override
  Future<void> flush() async {}

  @override
  void write(Object? object) {
    lines.add(object?.toString() ?? '');
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    lines.add(objects.join(separator));
  }

  @override
  void writeCharCode(int charCode) {
    lines.add(String.fromCharCode(charCode));
  }

  @override
  void writeln([Object? object = '']) {
    lines.add(object?.toString() ?? '');
  }
}

class _FakeProcess implements Process {
  final StreamController<List<int>> _stdout = StreamController<List<int>>();
  final StreamController<List<int>> _stderr = StreamController<List<int>>();
  final Completer<int> _exitCode = Completer<int>();
  final _FakeIOSink _stdin = _FakeIOSink();
  int killCalls = 0;

  void emitStdoutLine(String line) {
    _stdout.add(utf8.encode('$line\n'));
  }

  void exitWith([int code = 0]) {
    if (!_exitCode.isCompleted) {
      _exitCode.complete(code);
    }
    unawaited(_stdout.close());
    unawaited(_stderr.close());
  }

  @override
  Future<int> get exitCode => _exitCode.future;

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killCalls++;
    exitWith(0);
    return true;
  }

  @override
  int get pid => 12345;

  @override
  IOSink get stdin => _stdin;

  @override
  Stream<List<int>> get stderr => _stderr.stream;

  @override
  Stream<List<int>> get stdout => _stdout.stream;
}

void main() {
  group('InnerTubeXBackend startup mutex and shutdown', () {
    late Directory tempDir;
    late File fakeJar;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('wisp_innertubex_test_');
      fakeJar = File('${tempDir.path}/innertubexstreamextractor.jar')
        ..writeAsBytesSync([0x50, 0x4b]);
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test('concurrent ensureStarted spawns only one JVM with -Xmx128m and SerialGC', () async {
      var startCalls = 0;
      List<String>? capturedArgs;
      final fakeProcess = _FakeProcess();

      final backend = InnerTubeXBackend.forTesting(
        javaExecutableResolver: () async => 'java',
        jarFileResolver: () async => fakeJar,
        processStarter: (executable, arguments) async {
          startCalls++;
          capturedArgs = arguments;
          return fakeProcess;
        },
      );

      final f1 = backend.ensureStarted();
      final f2 = backend.ensureStarted();
      final f3 = backend.ensureStarted();

      // Wait until the process starter has run, then emit ready handshake.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      fakeProcess.emitStdoutLine('{"status":"ready","port":48123}');

      await Future.wait([f1, f2, f3]);

      expect(startCalls, 1);
      expect(capturedArgs, containsAll([
        '-Xmx128m',
        '-XX:+UseSerialGC',
        '-XX:MaxHeapFreeRatio=30',
        '-XX:MinHeapFreeRatio=10',
      ]));
      expect(capturedArgs, contains('-jar'));
      expect(backend.isRunning, isTrue);
      expect(backend.localPort, 48123);

      await backend.shutdown();
      expect(backend.isRunning, isFalse);
      expect(backend.localPort, isNull);
      expect(fakeProcess.killCalls, greaterThanOrEqualTo(1));
    });

    test('shutdown during in-flight processStarter kills spawned process', () async {
      final starterCompleter = Completer<Process>();
      final fakeProcess = _FakeProcess();

      final backend = InnerTubeXBackend.forTesting(
        javaExecutableResolver: () async => 'java',
        jarFileResolver: () async => fakeJar,
        processStarter: (executable, arguments) => starterCompleter.future,
      );

      final startFuture = backend.ensureStarted();
      final expectation = expectLater(
        startFuture,
        throwsA(isA<InnerTubeXBackendException>()),
      );

      await Future<void>.delayed(const Duration(milliseconds: 20));
      await backend.shutdown();

      starterCompleter.complete(fakeProcess);
      await expectation;

      expect(backend.isRunning, isFalse);
      expect(backend.localPort, isNull);
      expect(fakeProcess.killCalls, greaterThanOrEqualTo(1));
    });

    test('resolveJarFile prefers innertubex.jar over legacy jar', () async {
      final sep = Platform.pathSeparator;
      final innertubexDir = Directory('${tempDir.path}${sep}innertubex')
        ..createSync(recursive: true);
      final legacyJar = File(
        '${innertubexDir.path}${sep}innertubexstreamextractor.jar',
      )..writeAsBytesSync([1, 2]);

      final backend = InnerTubeXBackend.forTesting();

      // Legacy fallback when innertubex.jar does not exist yet
      final fallbackResolved = await backend.resolveJarFile(
        supportDirOverride: tempDir,
      );
      expect(fallbackResolved.path, legacyJar.path);

      // Once innertubex.jar exists, it must win over the legacy file
      final modernJar = File('${innertubexDir.path}${sep}innertubex.jar')
        ..writeAsBytesSync([3, 4]);
      final modernResolved = await backend.resolveJarFile(
        supportDirOverride: tempDir,
      );
      expect(modernResolved.path, modernJar.path);
    });

    test('idle auto-shutdown stops daemon and next ensureStarted respawns it', () async {
      var startCalls = 0;
      final processes = <_FakeProcess>[];

      final backend = InnerTubeXBackend.forTesting(
        idleTimeout: const Duration(milliseconds: 80),
        javaExecutableResolver: () async => 'java',
        jarFileResolver: () async => fakeJar,
        processStarter: (executable, arguments) async {
          startCalls++;
          final proc = _FakeProcess();
          processes.add(proc);
          Future<void>.delayed(const Duration(milliseconds: 5), () {
            proc.emitStdoutLine('{"status":"ready","port":${48200 + startCalls}}');
          });
          return proc;
        },
      );

      await backend.ensureStarted();
      expect(startCalls, 1);
      expect(backend.isRunning, isTrue);

      await Future<void>.delayed(const Duration(milliseconds: 140));
      expect(backend.isRunning, isFalse);
      expect(processes[0].killCalls, greaterThanOrEqualTo(1));

      await backend.ensureStarted();
      expect(startCalls, 2);
      expect(backend.isRunning, isTrue);
      await backend.shutdown();
    });
  });
}
