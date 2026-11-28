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

  @override
  Stream<List<AudioOutputDevice>> get outputDevices async* {
    try {
      // Probe the method channel first because EventChannel.receiveBroadcastStream
      // reports MissingPluginException to FlutterError instead of the stream.
      await methodChannel.invokeMethod<List<Object?>>('getOutputDevices');
      await for (final event in _outputDevicesChannel.receiveBroadcastStream()) {
        final list = event as List<Object?>;

        yield list
            .whereType<Map>()
            .map(
              (device) => AudioOutputDevice.fromMap(
                Map<Object?, Object?>.from(device),
              ),
            )
            .toList(growable: false);
      }
    } on MissingPluginException {
      yield const <AudioOutputDevice>[];
    }
  }

  @override
  Stream<AudioOutputDevice?> get activeOutputDevice async* {
    try {
      await methodChannel.invokeMethod<Map<Object?, Object?>>(
        'getCurrentOutput',
      );
      await for (final event in _activeOutputDeviceChannel.receiveBroadcastStream()) {
        if (event == null) {
          yield null;
        } else {
          yield AudioOutputDevice.fromMap(
            Map<Object?, Object?>.from(event as Map),
          );
        }
      }
    } on MissingPluginException {
      yield null;
    }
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