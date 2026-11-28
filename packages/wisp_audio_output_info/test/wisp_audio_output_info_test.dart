import 'package:flutter_test/flutter_test.dart';
import 'package:wisp_audio_output_info/wisp_audio_output_info_method_channel.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('MethodChannelWispAudioOutputInfo returns safe defaults on MissingPluginException', () async {
    final plugin = MethodChannelWispAudioOutputInfo();

    expect(await plugin.getCurrentOutput(), isNull);
    expect(await plugin.getOutputDevices(), isEmpty);
    expect(await plugin.outputDevices.first, isEmpty);
    expect(await plugin.activeOutputDevice.first, isNull);
  });
}
