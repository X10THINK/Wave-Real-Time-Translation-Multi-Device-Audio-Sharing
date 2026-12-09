import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/media/wave_media_playback.dart';
import '../../../core/native/wave_native.dart';
import '../../../core/theme/wave_appearance.dart';
import '../../../core/theme/wave_design.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_background.dart';
import '../../../core/ui/wave_widgets.dart';
import '../../../domain/models/wave_session.dart';
import '../../session_flow/flow_coordinator.dart';

part 'wave_music_presentation.dart';
part 'wave_video_presentation.dart';

class WaveMediaScreen extends StatefulWidget {
  const WaveMediaScreen({super.key, this.movie = true, this.startNowPlaying = false});

  final bool movie;
  final bool startNowPlaying;

  @override
  State<WaveMediaScreen> createState() => _WaveMediaScreenState();
}

enum _MusicSort { library, title, artist, duration }
enum _MusicCategory { songs, albums, artists, folders }

class _WaveMediaScreenState extends State<WaveMediaScreen>
    with WidgetsBindingObserver {
  final media = WaveMediaPlayback.instance;
  final native = WaveNative.instance;
  final _musicScroll = ScrollController();
  final _videoSurfaceKey = GlobalKey(debugLabel: 'WAVE video surface');

  String _search = '';
  String _videoFit = 'fit';
  _MusicSort _musicSort = _MusicSort.library;
  bool _showSearch = false;
  _MusicCategory _musicCategory = _MusicCategory.songs;
  bool _nowPlaying = false;
  int _artSeek = 10;
  bool _fullscreen = false;
  bool _videoControlsVisible = true;
  bool _changingFit = false;

  bool get _ready =>
      media.player?.value.isInitialized == true && media.movie == widget.movie;
  bool get _playing => _ready && media.player?.value.isPlaying == true;
  WaveDeviceTrack? get _selectedTrack => media.musicLibrary
      .where((track) => track.uri == media.nativeFile)
      .firstOrNull;
  bool get _canSkip =>
      _ready &&
      !media.loading &&
      media.musicLibrary.length > 1 &&
      _selectedTrack != null;

  @override
  void initState() {
    super.initState();
    _nowPlaying = widget.startNowPlaying && !widget.movie;
    WidgetsBinding.instance.addObserver(this);
    media.addListener(_refresh);
    native.addListener(_refresh);
    unawaited(media.refresh());
    if (!widget.movie) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(media.loadMusicLibrary());
      });
    }
  }

  void _updatePresentation(VoidCallback update) => setState(update);

  void _refresh() {
    if (mounted) setState(() {});
  }

  void _pauseOwnVideo() {
    if (widget.movie && media.movie) unawaited(media.pause());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pauseOwnVideo();
    }
    if (state == AppLifecycleState.resumed) unawaited(media.refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    media.removeListener(_refresh);
    native.removeListener(_refresh);
    _musicScroll.dispose();
    if (_fullscreen) {
      unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
    }
    _pauseOwnVideo();
    super.dispose();
  }

  void _startAudioShare() => WaveFlow.start(context, WaveFeature.audio);

  Future<void> _playTrack(WaveDeviceTrack track) async {
    if (_ready && media.nativeFile == track.uri) {
      await media.play();
    } else if (await media.openDeviceTrack(track)) {
      await media.play();
    }
  }

  void _shuffle(List<WaveDeviceTrack> tracks) {
    final alternatives = tracks
        .where((track) => track.uri != media.nativeFile)
        .toList();
    final choices = alternatives.isEmpty ? tracks : alternatives;
    if (choices.isNotEmpty) {
      unawaited(_playTrack(choices[math.Random().nextInt(choices.length)]));
    }
  }

  void _skipTrack(int direction) =>
      unawaited(media.skipLibraryTrack(direction));

  void _skipVideo(int seconds) {
    if (!_ready) return;
    final value = media.player!.value;
    final target = (value.position + Duration(seconds: seconds)).inMilliseconds
        .clamp(0, value.duration.inMilliseconds);
    unawaited(media.seek(Duration(milliseconds: target)));
  }

  Future<void> _setVideoFit(String mode) async {
    if (_changingFit || mode == _videoFit) return;
    setState(() => _changingFit = true);
    try {
      await const MethodChannel(
        'wave.native/commands',
      ).invokeMethod<void>('mediaFit', {'mode': mode});
      if (mounted) setState(() => _videoFit = mode);
    } on Exception {
      if (mounted) waveToast(context, 'Unable to change video scaling.');
    } finally {
      if (mounted) setState(() => _changingFit = false);
    }
  }

  void _setFullscreen(bool fullscreen) {
    if (_fullscreen == fullscreen) return;
    setState(() {
      _fullscreen = fullscreen;
      _videoControlsVisible = true;
    });
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        fullscreen ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge,
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      widget.movie ? _buildVideo() : _buildMusic();
}

String _mediaTime(Duration duration) {
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  if (duration.inHours == 0) return '${duration.inMinutes}:$seconds';
  final minutes = (duration.inMinutes % 60).toString().padLeft(2, '0');
  return '${duration.inHours}:$minutes:$seconds';
}

class _MediaTimeline extends StatefulWidget {
  const _MediaTimeline({
    required this.media,
    required this.ready,
    this.dark = false,
    this.compact = false,
  });

  final WaveMediaPlayback media;
  final bool ready;
  final bool dark;
  final bool compact;

  @override
  State<_MediaTimeline> createState() => _MediaTimelineState();
}

class _MediaTimelineState extends State<_MediaTimeline> {
  double? _seeking;

  @override
  Widget build(BuildContext context) {
    final current = widget.ready ? widget.media.player?.value : null;
    final duration = current?.duration ?? Duration.zero;
    final position = current?.position ?? Duration.zero;
    final max = math.max(1, duration.inMilliseconds).toDouble();
    final canSeek = duration.inMilliseconds > 0;
    final value = (_seeking ?? position.inMilliseconds.toDouble()).clamp(
      0.0,
      max,
    );
    final textColor = widget.dark
        ? Colors.white
        : WaveAppearance.of(context).color(WaveColors.muted);
    final data = SliderTheme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: data.copyWith(
            trackHeight: widget.compact ? 4 : data.trackHeight,
            activeTrackColor: widget.dark
                ? const Color(0xFF51DFD1)
                : data.activeTrackColor,
            inactiveTrackColor: widget.dark
                ? Colors.white30
                : data.inactiveTrackColor,
            thumbColor: Colors.white,
          ),
          child: Semantics(
            label: 'Playback position',
            child: Slider(
              max: max,
              value: value,
              semanticFormatterCallback: (ms) =>
                  _mediaTime(Duration(milliseconds: ms.round())),
              onChanged: canSeek
                  ? (next) => setState(() => _seeking = next)
                  : null,
              onChangeEnd: canSeek
                  ? (next) {
                      setState(() => _seeking = null);
                      unawaited(
                        widget.media.seek(Duration(milliseconds: next.round())),
                      );
                    }
                  : null,
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _mediaTime(Duration(milliseconds: value.round())),
                style: TextStyle(color: textColor, fontSize: 12),
              ),
              Text(
                _mediaTime(duration),
                style: TextStyle(color: textColor, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _MediaSpeed extends StatelessWidget {
  const _MediaSpeed({
    required this.media,
    required this.ready,
  });

  final WaveMediaPlayback media;
  final bool ready;

  @override
  Widget build(BuildContext context) => PopupMenuButton<double>(
    tooltip: 'Playback speed',
    enabled: ready,
    initialValue: media.speed,
    onSelected: media.setSpeed,
    itemBuilder: (_) => [
      for (final speed in [.5, .75, 1.0, 1.25, 1.5, 2.0])
        PopupMenuItem(value: speed, child: Text('$speed×')),
    ],
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48, minWidth: 52),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        child: Center(
          child: Text(
            '${media.speed}×',
            style: TextStyle(
              color: Theme.of(context).colorScheme.primary,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ),
    ),
  );
}

class _PlayControl extends StatelessWidget {
  const _PlayControl({
    required this.playing,
    required this.onTap,
    this.size = 64,
    this.onVideo = false,
  });

  final bool playing;
  final VoidCallback? onTap;
  final double size;
  final bool onVideo;

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    final diameter = math.max(48.0, size * appearance.componentScale);
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: onTap != null && !onVideo
            ? appearance.gradient(WaveDesign.actionSurface)
            : null,
        color: onVideo
            ? Colors.black54
            : onTap == null
            ? const Color(0xFFC5DEDF)
            : null,
        border: Border.all(color: Colors.white70, width: 1.6),
        boxShadow: onTap != null && !onVideo ? WaveDesign.pearlShadows : null,
      ),
      child: IconButton(
        tooltip: playing ? 'Pause' : 'Play',
        constraints: BoxConstraints.tightFor(width: diameter, height: diameter),
        padding: EdgeInsets.zero,
        color: Colors.white,
        disabledColor: const Color(0xFF527278),
        icon: Icon(
          playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
          size: diameter * .52,
        ),
        onPressed: onTap,
      ),
    );
  }
}

class _AudioSharePanel extends StatelessWidget {
  const _AudioSharePanel({
    required this.native,
    required this.movie,
    required this.onStart,
  });

  final WaveNative native;
  final bool movie;
  final VoidCallback onStart;

  @override
  Widget build(BuildContext context) {
    final detail = !native.running
        ? (movie
              ? 'Video stays on this device. Start a room to share its audio.'
              : 'Start a room to share audio with nearby listeners.')
        : native.hosting && native.currentFeature == 'audio'
        ? (movie
              ? 'Audio Share room is active. Video stays on this device.'
              : 'An Audio Share host room is active.')
        : 'Playback is local while this room is active.';
    return WaveGlassCard(
      colors: const [WaveColors.lightAqua],
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const WavePearlIcon(icon: Icons.sensors_rounded),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Audio Share',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(detail),
                  ],
                ),
              ),
            ],
          ),
          if (!native.running) ...[
            const SizedBox(height: 10),
            WavePrimaryButton(title: 'Start Audio Sharing', onPressed: onStart),
          ],
        ],
      ),
    );
  }
}
