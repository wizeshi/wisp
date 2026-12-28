// Copyright © 2026 wizeshi

library;

import 'dart:async' show unawaited;
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import 'package:wasm_run/wasm_run.dart';

final RegExp _windowsDrivePrefixRegex = RegExp(r'^[A-Za-z]:');

/// Validates and resolves a cartridge-relative `.wasm` module path strictly
/// inside [cartridgeDir].
///
/// Rejects empty paths, absolute paths, `..` traversal, non-`.wasm` files, and
/// symlinks whose resolved target escapes [cartridgeDir].
Future<String> resolveCartridgeWasmPath({
  required String cartridgeDir,
  required String wasmModule,
}) async {
  final trimmed = wasmModule.trim();
  if (trimmed.isEmpty) {
    throw ArgumentError.value(wasmModule, 'wasmModule', 'must not be empty');
  }
  if (p.isAbsolute(trimmed) ||
      trimmed.startsWith('/') ||
      trimmed.startsWith(r'\') ||
      _windowsDrivePrefixRegex.hasMatch(trimmed)) {
    throw ArgumentError.value(
      wasmModule,
      'wasmModule',
      'must be a relative path inside the cartridge directory',
    );
  }
  if (!trimmed.toLowerCase().endsWith('.wasm')) {
    throw ArgumentError.value(
      wasmModule,
      'wasmModule',
      'must have a .wasm extension',
    );
  }
  final normalizedSegments = p.split(p.normalize(trimmed));
  if (normalizedSegments.any((seg) => seg == '..' || seg.isEmpty)) {
    throw ArgumentError.value(
      wasmModule,
      'wasmModule',
      'must not contain parent directory traversal',
    );
  }

  final rootDir = Directory(cartridgeDir);
  if (!await rootDir.exists()) {
    throw ArgumentError.value(
      cartridgeDir,
      'cartridgeDir',
      'cartridge directory does not exist',
    );
  }
  final canonicalRoot = await rootDir.resolveSymbolicLinks();
  final candidate = File(p.join(canonicalRoot, trimmed));
  if (!await candidate.exists()) {
    throw FileSystemException(
      'WASM cipher module not found',
      candidate.path,
    );
  }
  final canonicalTarget = await candidate.resolveSymbolicLinks();
  final relative = p.relative(canonicalTarget, from: canonicalRoot);
  final escapesRoot = p.isAbsolute(relative) ||
      relative == '..' ||
      relative.startsWith('..${p.separator}') ||
      relative.startsWith('../') ||
      relative.startsWith(r'..\');
  if (escapesRoot) {
    throw ArgumentError.value(
      wasmModule,
      'wasmModule',
      'resolved path escapes the cartridge directory',
    );
  }
  return canonicalTarget;
}

class _PooledWasmCipherModule {
  _PooledWasmCipherModule({
    required this.instance,
    required this.memory,
    required this.allocFn,
    required this.deallocFn,
    required this.initFn,
    required this.decryptFn,
    required this.freeFn,
    this.lastErrorPtrFn,
    this.lastErrorLenFn,
  });

  final WasmInstance instance;
  final WasmMemory memory;
  final WasmFunction allocFn;
  final WasmFunction deallocFn;
  final WasmFunction initFn;
  final WasmFunction decryptFn;
  final WasmFunction freeFn;
  final WasmFunction? lastErrorPtrFn;
  final WasmFunction? lastErrorLenFn;

  int _scratchPtr = 0;
  int _scratchSize = 0;

  int ensureScratch(int requiredSize) {
    if (requiredSize <= _scratchSize && _scratchPtr != 0) {
      return _scratchPtr;
    }
    if (_scratchPtr != 0 && _scratchSize > 0) {
      deallocFn([_scratchPtr, _scratchSize]);
      _scratchPtr = 0;
      _scratchSize = 0;
    }
    final nextSize = requiredSize < 65536 ? 65536 : requiredSize;
    final ptr = _asInt(allocFn([nextSize]).first);
    if (ptr <= 0) {
      throw StateError('WASM cipher_alloc($nextSize) failed');
    }
    _scratchPtr = ptr;
    _scratchSize = nextSize;
    return ptr;
  }

  String readLastError(String fallback) {
    final ptrFn = lastErrorPtrFn;
    final lenFn = lastErrorLenFn;
    if (ptrFn == null || lenFn == null) return fallback;
    try {
      final len = _asInt(lenFn([]).first);
      if (len <= 0) return fallback;
      final ptr = _asInt(ptrFn([]).first);
      if (ptr <= 0) return fallback;
      final view = memory.view;
      if (ptr + len > view.length) return fallback;
      return utf8.decode(view.sublist(ptr, ptr + len), allowMalformed: true);
    } catch (_) {
      return fallback;
    }
  }

  void _freeScratch() {
    if (_scratchPtr != 0 && _scratchSize > 0) {
      try {
        deallocFn([_scratchPtr, _scratchSize]);
      } catch (_) {}
      _scratchPtr = 0;
      _scratchSize = 0;
    }
  }

  void dispose() {
    _freeScratch();
    instance.dispose();
    instance.module.dispose();
  }

  Future<void> disposeAsync() async {
    _freeScratch();
    await instance.disposeAsync();
    instance.module.dispose();
  }
}

int _asInt(Object? value) {
  if (value is int) return value;
  if (value is BigInt) return value.toInt();
  if (value is num) return value.toInt();
  throw StateError('Expected integer from WASM export, got ${value.runtimeType}');
}

/// Generic host runtime for cartridge-shipped WASM stream cipher modules.
///
/// Pools one long-lived [WasmInstance] per canonical `.wasm` path so heavy
/// initialization data (such as PlayPlay's ~13 MB compressed P-code tables) is
/// decompressed once and reused across tracks.
///
/// Expected C ABI exports:
/// - `cipher_alloc(size: i32) -> i32`
/// - `cipher_dealloc(ptr: i32, size: i32)`
/// - `cipher_init(config_ptr: i32, config_len: i32) -> i32`
/// - `cipher_decrypt(handle: i32, offset: i64, buf_ptr: i32, buf_len: i32) -> i32`
/// - `cipher_free(handle: i32)`
///
/// Optional exports:
/// - `cipher_last_error_ptr() -> i32`
/// - `cipher_last_error_len() -> i32`
class WasmCipherEngine {
  final Map<String, _PooledWasmCipherModule> _modules = {};
  final Map<String, Future<_PooledWasmCipherModule>> _loadingModules = {};
  final Map<int, _PooledWasmCipherModule> _streamOwners = {};
  final Map<int, int> _streamNativeHandles = {};
  int _nextStreamId = 1;
  bool _disposed = false;

  Future<void>? _initFuture;

  Future<void> _ensureInitialized() {
    return _initFuture ??= WasmRunLibrary.setUp();
  }

  Future<_PooledWasmCipherModule> _loadModule(String canonicalWasmPath) async {
    if (_disposed) {
      throw StateError('WasmCipherEngine disposed');
    }
    final existing = _modules[canonicalWasmPath];
    if (existing != null) return existing;

    final inFlight = _loadingModules[canonicalWasmPath];
    if (inFlight != null) return inFlight;

    final future = _loadModuleImpl(canonicalWasmPath);
    _loadingModules[canonicalWasmPath] = future;
    try {
      return await future;
    } finally {
      if (identical(_loadingModules[canonicalWasmPath], future)) {
        _loadingModules.remove(canonicalWasmPath);
      }
    }
  }

  Future<_PooledWasmCipherModule> _loadModuleImpl(
    String canonicalWasmPath,
  ) async {
    await _ensureInitialized();
    if (_disposed) {
      throw StateError('WasmCipherEngine disposed');
    }
    final bytes = await File(canonicalWasmPath).readAsBytes();
    final module = await compileWasmModule(
      bytes,
      config: const ModuleConfig(
        wasmtime: ModuleConfigWasmtime(
          debugInfo: false,
          wasmBacktrace: false,
          parallelCompilation: false,
          generateAddressMap: false,
        ),
      ),
    );
    final instance = await module.builder().build();

    if (_disposed) {
      instance.dispose();
      instance.module.dispose();
      throw StateError('WasmCipherEngine disposed');
    }

    final memory = instance.getMemory('memory');
    final allocFn = instance.getFunction('cipher_alloc');
    final deallocFn = instance.getFunction('cipher_dealloc');
    final initFn = instance.getFunction('cipher_init');
    final decryptFn = instance.getFunction('cipher_decrypt');
    final freeFn = instance.getFunction('cipher_free');

    if (memory == null ||
        allocFn == null ||
        deallocFn == null ||
        initFn == null ||
        decryptFn == null ||
        freeFn == null) {
      instance.dispose();
      instance.module.dispose();
      throw StateError(
        'WASM module $canonicalWasmPath is missing required cipher ABI exports',
      );
    }

    final pooled = _PooledWasmCipherModule(
      instance: instance,
      memory: memory,
      allocFn: allocFn,
      deallocFn: deallocFn,
      initFn: initFn,
      decryptFn: decryptFn,
      freeFn: freeFn,
      lastErrorPtrFn: instance.getFunction('cipher_last_error_ptr'),
      lastErrorLenFn: instance.getFunction('cipher_last_error_len'),
    );
    _modules[canonicalWasmPath] = pooled;
    return pooled;
  }

  /// Opens a stream handle on the pooled module at [canonicalWasmPath] using
  /// opaque [configBytes] (for PlayPlay, the 24-byte license response).
  Future<int> openStream({
    required String canonicalWasmPath,
    required Uint8List configBytes,
  }) async {
    final mod = await _loadModule(canonicalWasmPath);
    final configPtr = mod.ensureScratch(configBytes.length);
    if (configBytes.isNotEmpty) {
      mod.memory.view.setRange(configPtr, configPtr + configBytes.length, configBytes);
    }
    final nativeHandle = _asInt(mod.initFn([configPtr, configBytes.length]).first);
    if (nativeHandle <= 0) {
      throw StateError(
        mod.readLastError('WASM cipher_init failed with status $nativeHandle'),
      );
    }
    final streamId = _nextStreamId++;
    _streamOwners[streamId] = mod;
    _streamNativeHandles[streamId] = nativeHandle;
    return streamId;
  }

  (_PooledWasmCipherModule, int) _decryptInPlace(
    int streamId,
    int offset,
    Uint8List chunk,
  ) {
    final mod = _streamOwners[streamId];
    final nativeHandle = _streamNativeHandles[streamId];
    if (mod == null || nativeHandle == null) {
      throw StateError('Invalid WASM cipher stream id: $streamId');
    }
    final ptr = mod.ensureScratch(chunk.length);
    // Re-read view after ensureScratch in case linear memory grew.
    mod.memory.view.setRange(ptr, ptr + chunk.length, chunk);
    final status = _asInt(
      mod.decryptFn([nativeHandle, offset, ptr, chunk.length]).first,
    );
    if (status != 0) {
      throw StateError(
        mod.readLastError('WASM cipher_decrypt failed with status $status'),
      );
    }
    return (mod, ptr);
  }

  /// Decrypts [chunk] at byte [offset] using the stream [streamId].
  Uint8List decryptChunk(int streamId, int offset, Uint8List chunk) {
    if (chunk.isEmpty) return chunk;
    final (mod, ptr) = _decryptInPlace(streamId, offset, chunk);
    final out = Uint8List(chunk.length);
    out.setRange(0, chunk.length, mod.memory.view, ptr);
    return out;
  }

  /// Decrypts [chunk] and packs the decrypted slice directly from WASM linear
  /// memory into a [TransferableTypedData] without an intermediate copy.
  TransferableTypedData decryptChunkToTransferable(
    int streamId,
    int offset,
    Uint8List chunk,
  ) {
    if (chunk.isEmpty) {
      return TransferableTypedData.fromList([chunk]);
    }
    final (mod, ptr) = _decryptInPlace(streamId, offset, chunk);
    final view = Uint8List.sublistView(mod.memory.view, ptr, ptr + chunk.length);
    return TransferableTypedData.fromList([view]);
  }

  /// Closes a single stream handle without unloading the pooled WASM module.
  void closeStream(int streamId) {
    final mod = _streamOwners.remove(streamId);
    final nativeHandle = _streamNativeHandles.remove(streamId);
    if (mod != null && nativeHandle != null) {
      try {
        mod.freeFn([nativeHandle]);
      } catch (_) {}
    }
  }

  /// Disposes a single pooled module by canonical path.
  void disposeModule(String canonicalWasmPath) {
    final mod = _modules.remove(canonicalWasmPath);
    if (mod == null) return;
    final staleIds = _streamOwners.entries
        .where((e) => identical(e.value, mod))
        .map((e) => e.key)
        .toList();
    for (final id in staleIds) {
      closeStream(id);
    }
    mod.dispose();
  }

  /// Disposes all active streams and pooled WASM modules.
  void dispose() {
    unawaited(disposeAsync());
  }

  /// Disposes all active streams and awaits native WASM instance cleanup.
  Future<void> disposeAsync() async {
    _disposed = true;
    _loadingModules.clear();
    for (final id in _streamOwners.keys.toList()) {
      closeStream(id);
    }
    final mods = _modules.values.toList(growable: false);
    _modules.clear();
    for (final mod in mods) {
      await mod.disposeAsync();
    }
  }
}
