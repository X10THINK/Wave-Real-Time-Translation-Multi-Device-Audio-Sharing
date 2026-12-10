import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wave_flutter/core/media/wave_media_playback.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('wave.native/commands');

  test('paused media publishes late dimensions and reports a failed stop', () async {
    final snapshot = <String, dynamic>{
      'file': 'movie.mp4', 'kind': 'video', 'initialized': true,
      'isPlaying': false, 'durationMs': 10000, 'positionMs': 0,
      'width': 0, 'height': 0,
    };
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'mediaStop') {
        throw PlatformException(code: 'STOP_FAILED');
      }
      return snapshot;
    });
    final media = WaveMediaPlayback.instance;
    await media.refresh();
    expect(media.player!.value.aspectRatio, 16 / 9);
    snapshot['width'] = 1080;
    snapshot['height'] = 1920;
    await media.refresh();
    expect(media.player!.value.aspectRatio, 1080 / 1920);
    await media.stop();
    expect(media.error, startsWith('Stop failed:'));
    await media.refresh();
    expect(media.error, startsWith('Stop failed:'));
    media.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });
}
