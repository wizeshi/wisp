import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';

final class _JobObjectBasicLimitInformation extends Struct {
  @Int64()
  external int perProcessUserTimeLimit;

  @Int64()
  external int perJobUserTimeLimit;

  @Uint32()
  external int limitFlags;

  @Size()
  external int minimumWorkingSetSize;

  @Size()
  external int maximumWorkingSetSize;

  @Uint32()
  external int activeProcessLimit;

  @UintPtr()
  external int affinity;

  @Uint32()
  external int priorityClass;

  @Uint32()
  external int schedulingClass;
}

final class _IoCounters extends Struct {
  @Uint64()
  external int readOperationCount;

  @Uint64()
  external int writeOperationCount;

  @Uint64()
  external int otherOperationCount;

  @Uint64()
  external int readTransferCount;

  @Uint64()
  external int writeTransferCount;

  @Uint64()
  external int otherTransferCount;
}

final class _JobObjectExtendedLimitInformation extends Struct {
  external _JobObjectBasicLimitInformation basicLimitInformation;
  external _IoCounters ioInfo;

  @Size()
  external int processMemoryLimit;

  @Size()
  external int jobMemoryLimit;

  @Size()
  external int peakProcessMemoryUsed;

  @Size()
  external int peakJobMemoryUsed;
}

typedef _CreateJobObjectWNative =
    IntPtr Function(Pointer<Void> lpJobAttributes, Pointer<Void> lpName);
typedef _CreateJobObjectWDart =
    int Function(Pointer<Void> lpJobAttributes, Pointer<Void> lpName);

typedef _SetInformationJobObjectNative =
    Int32 Function(
      IntPtr hJob,
      Int32 jobObjectInformationClass,
      Pointer<Void> lpJobObjectInformation,
      Uint32 cbJobObjectInformationLength,
    );
typedef _SetInformationJobObjectDart =
    int Function(
      int hJob,
      int jobObjectInformationClass,
      Pointer<Void> lpJobObjectInformation,
      int cbJobObjectInformationLength,
    );

typedef _OpenProcessNative =
    IntPtr Function(
      Uint32 dwDesiredAccess,
      Int32 bInheritHandle,
      Uint32 dwProcessId,
    );
typedef _OpenProcessDart =
    int Function(int dwDesiredAccess, int bInheritHandle, int dwProcessId);

typedef _AssignProcessToJobObjectNative =
    Int32 Function(IntPtr hJob, IntPtr hProcess);
typedef _AssignProcessToJobObjectDart = int Function(int hJob, int hProcess);

typedef _CloseHandleNative = Int32 Function(IntPtr hObject);
typedef _CloseHandleDart = int Function(int hObject);

typedef _GetProcessHeapNative = IntPtr Function();
typedef _GetProcessHeapDart = int Function();

typedef _HeapAllocNative =
    Pointer<Void> Function(IntPtr hHeap, Uint32 dwFlags, Size dwBytes);
typedef _HeapAllocDart =
    Pointer<Void> Function(int hHeap, int dwFlags, int dwBytes);

typedef _HeapFreeNative =
    Int32 Function(IntPtr hHeap, Uint32 dwFlags, Pointer<Void> lpMem);
typedef _HeapFreeDart =
    int Function(int hHeap, int dwFlags, Pointer<Void> lpMem);

/// Attaches child processes to a Windows Job Object configured with
/// `JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE` so the kernel terminates them
/// automatically if the parent process exits or crashes.
class WindowsProcessJobObject {
  WindowsProcessJobObject._();

  static final WindowsProcessJobObject instance = WindowsProcessJobObject._();

  static const int _jobObjectExtendedLimitInformationClass = 9;
  static const int _jobObjectLimitKillOnJobClose = 0x00002000;
  static const int _processSetQuota = 0x0100;
  static const int _processTerminate = 0x0001;
  static const int _heapZeroMemory = 0x00000008;

  @visibleForTesting
  static int get structSize => sizeOf<_JobObjectExtendedLimitInformation>();

  bool _initialized = false;
  int _jobHandle = 0;

  late final _CreateJobObjectWDart _createJobObjectW;
  late final _SetInformationJobObjectDart _setInformationJobObject;
  late final _OpenProcessDart _openProcess;
  late final _AssignProcessToJobObjectDart _assignProcessToJobObject;
  late final _CloseHandleDart _closeHandle;
  late final _GetProcessHeapDart _getProcessHeap;
  late final _HeapAllocDart _heapAlloc;
  late final _HeapFreeDart _heapFree;

  int _ensureJobHandle() {
    if (_initialized) return _jobHandle;
    _initialized = true;

    if (!Platform.isWindows) return 0;

    try {
      final kernel32 = DynamicLibrary.open('kernel32.dll');
      _createJobObjectW = kernel32
          .lookupFunction<_CreateJobObjectWNative, _CreateJobObjectWDart>(
            'CreateJobObjectW',
          );
      _setInformationJobObject = kernel32
          .lookupFunction<
            _SetInformationJobObjectNative,
            _SetInformationJobObjectDart
          >('SetInformationJobObject');
      _openProcess = kernel32
          .lookupFunction<_OpenProcessNative, _OpenProcessDart>('OpenProcess');
      _assignProcessToJobObject = kernel32
          .lookupFunction<
            _AssignProcessToJobObjectNative,
            _AssignProcessToJobObjectDart
          >('AssignProcessToJobObject');
      _closeHandle = kernel32
          .lookupFunction<_CloseHandleNative, _CloseHandleDart>('CloseHandle');
      _getProcessHeap = kernel32
          .lookupFunction<_GetProcessHeapNative, _GetProcessHeapDart>(
            'GetProcessHeap',
          );
      _heapAlloc = kernel32.lookupFunction<_HeapAllocNative, _HeapAllocDart>(
        'HeapAlloc',
      );
      _heapFree = kernel32.lookupFunction<_HeapFreeNative, _HeapFreeDart>(
        'HeapFree',
      );

      final jobHandle = _createJobObjectW(nullptr, nullptr);
      if (jobHandle == 0) {
        return 0;
      }

      final heap = _getProcessHeap();
      if (heap == 0) {
        _closeHandle(jobHandle);
        return 0;
      }

      final size = sizeOf<_JobObjectExtendedLimitInformation>();
      final ptr = _heapAlloc(heap, _heapZeroMemory, size);
      if (ptr == nullptr) {
        _closeHandle(jobHandle);
        return 0;
      }

      try {
        final info = ptr.cast<_JobObjectExtendedLimitInformation>();
        info.ref.basicLimitInformation.limitFlags =
            _jobObjectLimitKillOnJobClose;

        final ok = _setInformationJobObject(
          jobHandle,
          _jobObjectExtendedLimitInformationClass,
          ptr,
          size,
        );
        if (ok == 0) {
          _closeHandle(jobHandle);
          return 0;
        }
      } finally {
        _heapFree(heap, 0, ptr);
      }

      // Intentionally kept open for the lifetime of the parent process.
      _jobHandle = jobHandle;
      return _jobHandle;
    } catch (_) {
      _jobHandle = 0;
      return 0;
    }
  }

  /// Attaches [pid] to the kill-on-close Windows Job Object.
  ///
  /// Returns `false` on non-Windows platforms or if attachment fails.
  bool attachPid(int pid) {
    if (!Platform.isWindows || pid <= 0) return false;
    try {
      final jobHandle = _ensureJobHandle();
      if (jobHandle == 0) return false;

      final hProcess = _openProcess(
        _processSetQuota | _processTerminate,
        0,
        pid,
      );
      if (hProcess == 0) return false;

      try {
        return _assignProcessToJobObject(jobHandle, hProcess) != 0;
      } finally {
        _closeHandle(hProcess);
      }
    } catch (_) {
      return false;
    }
  }
}
