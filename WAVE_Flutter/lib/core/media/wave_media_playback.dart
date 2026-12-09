import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';

/// Native Media3 playback persists across Flutter route/activity recreation.
/// OS force-stop / process death are NOT guaranteed to preserve playback.
class NativeMediaValue {
  final bool isInitialized, isPlaying;
  final Duration position, duration;
  final double aspectRatio;
  const NativeMediaValue({
    required this.isInitialized,
    required this.isPlaying,
    required this.position,
    required this.duration,
    required this.aspectRatio,
  });
}

class NativeMediaController {
  NativeMediaValue value;
  NativeMediaController(this.value);
}

class WaveMediaPlayback extends ChangeNotifier {
  WaveMediaPlayback._();

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _pollTimer ??= Timer.periodic(
      const Duration(milliseconds: 400),
      (_) => refresh(),
    );
  }
  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  static final WaveMediaPlayback instance = WaveMediaPlayback._();
  static const MethodChannel _native = MethodChannel('wave.native/commands');
  Timer? _pollTimer;
  NativeMediaController? player;
  String? fileName;
  String? artist;
  String? nativeFile;
  bool movie = true, loading = false, buffering = false, stopped = true;
  double speed = 1;
  double localVolume = 1.0;
  Timer? _volumeTimer;
  String? error;
  bool _changing = false, _polling = false;
  String? _failedOpenPath;
  bool musicAccessGranted = false, libraryLoading = false;
  final List<WaveDeviceTrack> musicLibrary = [];
  static const audioExt = {
    'mp3',
    'm4a',
    'aac',
    'wav',
    'flac',
    'ogg',
    'opus',
    'amr',
    'wma',
  };
  static const videoExt = {
    'mp4',
    'mkv',
    'webm',
    'mov',
    'm4v',
    '3gp',
    'avi',
    'ts',
  };

  Future<void> loadMusicLibrary({bool requestPermission = true}) async {
    if (libraryLoading) return;
    libraryLoading = true;
    error = null;
    notifyListeners();
    try {
      if (requestPermission) {
        musicAccessGranted =
            await _native.invokeMethod<bool>('musicPermission') ?? false;
      }
      if (!musicAccessGranted) {
        musicLibrary.clear();
        return;
      }
      final records =
          await _native.invokeListMethod<dynamic>('musicLibrary') ?? [];
      musicLibrary
        ..clear()
        ..addAll(
          records
              .whereType<Map>()
              .map(
                (m) => WaveDeviceTrack(
                  uri: (m['uri'] ?? '').toString(),
                  title: (m['title'] ?? 'Unknown track').toString(),
                  artist: (m['artist'] ?? '').toString(),
                  album: (m['album'] ?? '').toString(),
                  folder: (m['folder'] ?? '').toString(),
                  duration: Duration(
                    milliseconds: (m['durationMs'] as num?)?.toInt() ?? 0,
                  ),
                ),
              )
              .where((t) => t.uri.isNotEmpty),
        );
    } catch (e) {
      error = 'Music library unavailable: $e';
    } finally {
      libraryLoading = false;
      notifyListeners();
    }
  }

  Future<bool> openDeviceTrack(WaveDeviceTrack track) async => openPath(
    track.uri,
    name: track.title,
    asMovie: false,
    artist: track.artist,
    queue: musicLibrary,
  );

  Future<bool> openPath(
    String path, {
    required String name,
    required bool asMovie,
    String artist = '',
    List<WaveDeviceTrack>? queue,
  }) async {
    if (_changing) return false;
    _changing = true;
    _failedOpenPath = null;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final queueIndex = queue?.indexWhere((track) => track.uri == path) ?? -1;
      await _native.invokeMethod('mediaOpen', {
        'path': path,
        'title': name,
        'artist': artist,
        'kind': asMovie ? 'video' : 'audio',
        if (!asMovie && queue != null && queueIndex >= 0) ...{
          'queueUris': queue.map((track) => track.uri).toList(),
          'queueTitles': queue.map((track) => track.title).toList(),
          'queueArtists': queue.map((track) => track.artist).toList(),
          'queueAlbums': queue.map((track) => track.album).toList(),
          'queueIndex': queueIndex,
        },
      });
      fileName = name;
      this.artist = artist;
      stopped = false;
      movie = asMovie;
      // Do not accidentally keep showing the previous media as ready.
      player = null;
      notifyListeners();
      for (var i = 0; i < 80; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await refresh();
        if (player?.value.isInitialized == true && nativeFile == path) break;
      }
      if (player?.value.isInitialized != true || nativeFile != path)
        throw StateError('Android player could not load this media');
      return true;
    } catch (e) {
      error = 'Cannot open media: $e';
      _failedOpenPath = path;
      notifyListeners();
      return false;
    } finally {
      _changing = false;
      loading = false;
      notifyListeners();
    }
  }

  Future<void> refresh() async {
    if (_polling) return;
    _polling = true;
    try {
      final raw = await _native.invokeMapMethod<String, dynamic>('mediaState');
      if (raw == null) return;
      final priorMetadata =
          '$nativeFile|$movie|$fileName|$artist|$buffering|$error|$speed|$stopped|$localVolume';
      nativeFile = (raw['file'] ?? '').toString();
      movie = raw['kind'] == 'video';
      fileName = raw['title']?.toString();
      artist = raw['artist']?.toString();
      buffering = raw['buffering'] == true;
      stopped = raw['stopped'] == true;
      speed = (raw['speed'] as num?)?.toDouble() ?? 1;
      final initialized = raw['initialized'] == true;
      // Don't fight the user's current drag with the next state poll.
      if(_volumeTimer == null) localVolume=(raw['localVolume'] as num?)?.toDouble() ?? 1.0;
      final nativeError = (raw['error'] ?? '').toString();
      if (nativeError.isNotEmpty) error = nativeError;
      else if (initialized && _failedOpenPath != null && nativeFile == _failedOpenPath) {
        error = null;
        _failedOpenPath = null;
      }
      final metadataChanged =
          priorMetadata !=
          '$nativeFile|$movie|$fileName|$artist|$buffering|$error|$speed|$stopped|$localVolume';
      final state = NativeMediaValue(
        isInitialized: initialized,
        isPlaying: raw['isPlaying'] == true,
        position: Duration(
          milliseconds: (raw['positionMs'] as num?)?.toInt() ?? 0,
        ),
        duration: Duration(
          milliseconds: (raw['durationMs'] as num?)?.toInt() ?? 0,
        ),
        aspectRatio:
            ((raw['width'] as num?)?.toDouble() ?? 0) > 0 &&
                    ((raw['height'] as num?)?.toDouble() ?? 0) > 0
                ? (raw['width'] as num).toDouble() /
                    (raw['height'] as num).toDouble()
                : 16 / 9,
      );
      final old = player?.value;
      if (metadataChanged ||
          old == null ||
          old.isInitialized != state.isInitialized ||
          old.isPlaying != state.isPlaying ||
          (old.aspectRatio - state.aspectRatio).abs() > 0.01 ||
          (old.position - state.position).inMilliseconds.abs() > 350 ||
          old.duration != state.duration) {
        player = NativeMediaController(state);
        notifyListeners();
      }
    } catch (e) {
      if (kDebugMode) debugPrint('Native media state: $e');
    } finally {
      _polling = false;
    }
  }

  Future<bool> pick({required bool asMovie}) async {
    try {
      final files = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: (asMovie ? videoExt : audioExt).toList(),
      );
      if (files == null || files.files.isEmpty) return false;
      final picked = files.files.single;
      final ext = picked.extension?.toLowerCase() ?? '';
      if (!(asMovie ? videoExt : audioExt).contains(ext)) {
        error = 'Choose a supported ${asMovie ? 'video' : 'audio'} file';
        notifyListeners();
        return false;
      }
      if (picked.path == null || picked.path!.isEmpty)
        throw StateError('Media path unavailable');
      return await openPath(picked.path!, name: picked.name, asMovie: asMovie);
    } catch (e) {
      error = 'Unable to select media: $e';
      notifyListeners();
      return false;
    }
  }

  Future<void> play() async {
    try {
      await _native.invokeMethod<void>('mediaPlay');
      await refresh();
    } catch (e) {
      error = 'Unable to play. Reopen the file and try again.';
      notifyListeners();
    }
  }

  Future<void> pause() async {
    if (player?.value.isPlaying != true) return;
    try {
      await _native.invokeMethod<void>('mediaPause');
      await refresh();
    } catch (e) {
      error = 'Pause failed: $e';
      notifyListeners();
    }
  }

  Future<void> toggle() async {
    final current = player?.value;
    if (current?.isInitialized != true || _changing) return;
    try {
      await _native.invokeMethod(
        current!.isPlaying ? 'mediaPause' : 'mediaPlay',
      );
      await refresh();
    } catch (e) {
      error = 'Playback failed: $e';
      notifyListeners();
    }
  }

  void setLocalVolume(double volume) {
    localVolume = volume.clamp(0.0,1.0).toDouble();
    notifyListeners(); // slider responds immediately, without platform channel round-trips
    _volumeTimer?.cancel();
    _volumeTimer=Timer(const Duration(milliseconds: 65),() async {
      _volumeTimer=null;
      try {await _native.invokeMethod('mediaVolume', {'volume':localVolume});}
      catch(e) {error='Unable to change local playback volume';notifyListeners();}
    });
  }

  Future<void> skipLibraryTrack(int direction) async {
    if(movie || musicLibrary.isEmpty || _changing)return;
    final index=musicLibrary.indexWhere((track)=>track.uri==nativeFile);
    if(index<0)return; // A manually imported file is not in the phone library.
    final next=(index+direction+musicLibrary.length)%musicLibrary.length;
    if(await openDeviceTrack(musicLibrary[next]))await play();
  }

  Future<void> setSpeed(double speed) async {
    try {
      await _native.invokeMethod('mediaSpeed', {'speed': speed});
    } catch (e) {
      error = 'Speed control unavailable: $e';
      notifyListeners();
    }
  }

  Future<void> seek(Duration position) async {
    try {
      await _native.invokeMethod('mediaSeek', {
        'position': position.inMilliseconds,
      });
      await refresh();
    } catch (e) {
      error = 'Seek failed: $e';
      notifyListeners();
    }
  }

  Future<void> stop() async {
    try {
      await _native.invokeMethod('mediaStop');
      await refresh();
    } catch (e) {
      error = 'Stop failed: $e';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _volumeTimer?.cancel();
    super.dispose();
  }
}

class WaveDeviceTrack {
  final String uri, title, artist, album, folder;
  final Duration duration;
  const WaveDeviceTrack({
    required this.uri,
    required this.title,
    required this.artist,
    this.album = '',
    this.folder = '',
    required this.duration,
  });
}
