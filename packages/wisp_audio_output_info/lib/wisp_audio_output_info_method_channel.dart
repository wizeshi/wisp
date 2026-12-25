import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:wisp_audio_output_info/models/types.dart';
import 'wisp_audio_output_info_platform_interface.dart';

class MethodChannelWispAudioOutputInfo
    extends WispAudioOutputInfoPlatform {
  @visibleForTesting
  final methodChannel = const MethodChannel(
    'dev.wizeshi.wisp_audio_output_info',
  );

  static const EventChannel _outputDevicesChannel = EventChannel(
    'dev.wizeshi.wisp_audio_output_info/outputDevices',
  );

  static const EventChannel _activeOutputDeviceChannel = EventChannel(
    'dev.wizeshi.wisp_audio_output_info/activeOutputDevice',
  );

  StreamController<List<AudioOutputDevice>>? _outputDevicesController;
  StreamSubscription<dynamic>? _outputDevicesSub;
  StreamController<AudioOutputDevice?>? _activeOutputController;
  StreamSubscription<dynamic>? _activeOutputSub;

  @override
  Stream<List<AudioOutputDevice>> get outputDevices {
    _outputDevicesController ??= StreamController<List<AudioOutputDevice>>.broadcast(
      onListen: () {
        unawaited(() async {
          try {
            final initial = await methodChannel.invokeMethod<List<Object?>>(
              'getOutputDevices',
            );
            final controller = _outputDevicesController;
            if (controller != null &&
                !controller.isClosed &&
                controller.hasListener &&
                initial != null) {
              controller.add(
                initial
                    .whereType<Map>()
                    .map(
                      (device) => AudioOutputDevice.fromMap(
                        Map<Object?, Object?>.from(device),
                      ),
                    )
                    .toList(growable: false),
              );
            }
            if (_outputDevicesController?.hasListener != true) return;
            _outputDevicesSub ??= _outputDevicesChannel
                .receiveBroadcastStream()
                .listen(
                  (event) {
                    final list = event as List<Object?>;
                    final parsed = list
                        .whereType<Map>()
                        .map(
                          (device) => AudioOutputDevice.fromMap(
                            Map<Object?, Object?>.from(device),
                          ),
                        )
                        .toList(growable: false);
                    final c = _outputDevicesController;
                    if (c != null && !c.isClosed) {
                      c.add(parsed);
                    }
                  },
                  onError: (Object e, StackTrace st) {
                    final c = _outputDevicesController;
                    if (c != null && !c.isClosed) {
                      c.addError(e, st);
                    }
                  },
                );
          } on MissingPluginException {
            final c = _outputDevicesController;
            if (c != null && !c.isClosed) {
              c.add(const <AudioOutputDevice>[]);
            }
          }
        }());
      },
      onCancel: () {
        final sub = _outputDevicesSub;
        _outputDevicesSub = null;
        if (sub != null) unawaited(sub.cancel());
      },
    );
    return _outputDevicesController!.stream;
  }

  @override
  Stream<AudioOutputDevice?> get activeOutputDevice {
    _activeOutputController ??= StreamController<AudioOutputDevice?>.broadcast(
      onListen: () {
        unawaited(() async {
          try {
            final initial = await methodChannel
                .invokeMethod<Map<Object?, Object?>>('getCurrentOutput');
            final controller = _activeOutputController;
            if (controller != null &&
                !controller.isClosed &&
                controller.hasListener) {
              controller.add(
                initial == null ? null : AudioOutputDevice.fromMap(initial),
              );
            }
            if (_activeOutputController?.hasListener != true) return;
            _activeOutputSub ??= _activeOutputDeviceChannel
                .receiveBroadcastStream()
                .listen(
                  (event) {
                    final c = _activeOutputController;
                    if (c == null || c.isClosed) return;
                    if (event == null) {
                      c.add(null);
                    } else {
                      c.add(
                        AudioOutputDevice.fromMap(
                          Map<Object?, Object?>.from(event as Map),
                        ),
                      );
                    }
                  },
                  onError: (Object e, StackTrace st) {
                    final c = _activeOutputController;
                    if (c != null && !c.isClosed) {
                      c.addError(e, st);
                    }
                  },
                );
          } on MissingPluginException {
            final c = _activeOutputController;
            if (c != null && !c.isClosed) {
              c.add(null);
            }
          }
        }());
      },
      onCancel: () {
        final sub = _activeOutputSub;
        _activeOutputSub = null;
        if (sub != null) unawaited(sub.cancel());
      },
    );
    return _activeOutputController!.stream;
  }

  @override
  Future<AudioOutputDevice?> getCurrentOutput() async {
    try {
      final result = await methodChannel.invokeMethod<Map<Object?, Object?>>(
        'getCurrentOutput',
      );

      if (result == null) {
        return null;
      }

      return AudioOutputDevice.fromMap(result);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<List<AudioOutputDevice>> getOutputDevices() async {
    try {
      final result = await methodChannel.invokeMethod<List<Object?>>(
        'getOutputDevices',
      );

      if (result == null) {
        return const [];
      }

      return result
          .whereType<Map<Object?, Object?>>()
          .map(AudioOutputDevice.fromMap)
          .toList(growable: false);
    } on MissingPluginException {
      return const [];
    }
  }
}