import 'dart:math' as math;
import 'dart:typed_data';

import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

abstract class MicrophoneInput {
  Future<bool> requestPermission();
  Future<Stream<Uint8List>> startPcm16();
  Future<void> stop();
  Future<void> dispose();
}

/// Captures ONLY live microphone PCM; no media/audio-playback capture APIs.
class RecordMicrophoneInput implements MicrophoneInput {
  final AudioRecorder _recorder = AudioRecorder();
  PcmSpeechEnhancer _enhancer = PcmSpeechEnhancer();

  @override
  Future<bool> requestPermission() async {
    final status = await Permission.microphone.request();
    return status.isGranted;
  }

  @override
  Future<Stream<Uint8List>> startPcm16() async {
    _enhancer = PcmSpeechEnhancer();
    final input = await _recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
        autoGain: true,
        echoCancel: true,
        noiseSuppress: true,
        androidConfig: AndroidRecordConfig(
          // Optimises the hardware input path for close-range speech instead
          // of capturing the full room like the default microphone source.
          audioSource: AndroidAudioSource.voiceRecognition,
        ),
      ),
    );
    return input.map(_enhancer.process);
  }

  @override
  Future<void> stop() async {
    await _recorder.stop();
  }

  @override
  Future<void> dispose() async {
    await _recorder.dispose();
  }
}

/// Lightweight real-time cleanup after the phone's hardware voice processor.
///
/// It removes low-frequency room/handling rumble, learns the stationary noise
/// floor while nobody is speaking, attenuates non-speech frames, and gently
/// normalises speech. It preserves the PCM16/16 kHz wire contract expected by
/// the live translation gateway.
class PcmSpeechEnhancer {
  double _previousInput = 0;
  double _previousOutput = 0;
  double _noiseRms = 260;
  double _gate = 0.08;
  double _gain = 1;

  Uint8List process(Uint8List input) {
    if (input.length < 2) return input;
    final usableLength = input.length - input.length.remainder(2);
    final source = ByteData.sublistView(input, 0, usableLength);
    final filtered = Float64List(usableLength ~/ 2);
    var energy = 0.0;

    for (var i = 0; i < filtered.length; i++) {
      final sample = source.getInt16(i * 2, Endian.little).toDouble();
      // One-pole high-pass filter: suppresses rumble without damaging speech.
      final highPassed = sample - _previousInput + (0.965 * _previousOutput);
      _previousInput = sample;
      _previousOutput = highPassed;
      filtered[i] = highPassed;
      energy += highPassed * highPassed;
    }

    final rms = math.sqrt(energy / filtered.length);
    final speechThreshold = math.max(520.0, _noiseRms * 2.15);
    final speech = rms >= speechThreshold;
    if (!speech) {
      // Learn slowly so a sustained word is never mistaken for room noise.
      _noiseRms = (_noiseRms * 0.96 + rms * 0.04).clamp(80.0, 1800.0);
    }

    final wantedGate = speech ? 1.0 : 0.06;
    final wantedGain = speech
        ? (4800.0 / math.max(rms, 1.0)).clamp(0.85, 2.2)
        : 1.0;
    final output = Uint8List(usableLength);
    final target = ByteData.sublistView(output);
    for (var i = 0; i < filtered.length; i++) {
      // Fast speech attack and slower release avoid chopped word endings.
      final gateRate = wantedGate > _gate ? 0.025 : 0.0007;
      _gate += (wantedGate - _gate) * gateRate;
      _gain += (wantedGain - _gain) * 0.0015;
      final value = (filtered[i] * _gate * _gain).round().clamp(-32768, 32767);
      target.setInt16(i * 2, value, Endian.little);
    }
    return output;
  }
}

Future<bool> openMicrophoneSettings() => openAppSettings();
