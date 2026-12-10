import 'package:flutter/material.dart';
import '../../../core/media/wave_media_playback.dart';
import '../../../core/theme/wave_theme.dart';
import '../../../core/ui/wave_widgets.dart';
import '../../../state/wave_scope.dart';

class WaveHomeScreen extends StatelessWidget {
  final VoidCallback onAudio;
  final VoidCallback onTranslate;
  final VoidCallback onMusic;
  final VoidCallback onProfile;
  final bool splashArrival;
  const WaveHomeScreen({
    super.key,
    required this.onAudio,
    required this.onTranslate,
    required this.onMusic,
    required this.onProfile,
    this.splashArrival = false,
  });

  @override
  Widget build(BuildContext context) {
    final state = WaveScope.of(context);
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 26),
      children: [
        WaveTopBar(
          showProfile: true,
          onProfile: onProfile,
          splashArrival: splashArrival,
        ),
        const SizedBox(height: 26),
        _HomeGreeting(displayName: state.displayName),
        const SizedBox(height: 23),
        _FeatureCard(
          title: 'Audio Share',
          caption: 'Broadcast your voice or\nmusic to multiple devices.',
          art: 'assets/images/headphones.png',
          colors: const [Color(0xFFB0ECFF), Color(0xFF02D2CA)],
          onTap: onAudio,
        ),
        const SizedBox(height: 14),
        _FeatureCard(
          title: 'Live Translate',
          caption: 'Speak naturally. Understand one another.',
          art: 'assets/images/translate.png',
          colors: const [Color(0xFFEBFFFF), Color(0xFF90F8F1)],
          onTap: onTranslate,
        ),
        const SizedBox(height: 14),
        _HomeMusicPlayerCard(onOpen: onMusic),
      ],
    );
  }
}

class _HomeGreeting extends StatelessWidget {
  const _HomeGreeting({required this.displayName});
  final String displayName;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning,'
        : hour < 18
            ? 'Good afternoon,'
            : 'Good evening,';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          greeting,
          style: const TextStyle(color: WaveColors.muted, fontSize: 19),
        ),
        Text(
          '$displayName 👋',
          style: const TextStyle(
            color: WaveColors.ink,
            fontWeight: FontWeight.w900,
            fontSize: 30,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Share audio and original speech\nwith nearby listeners.',
          style: TextStyle(color: WaveColors.muted, fontSize: 14, height: 1.35),
        ),
      ],
    );
  }
}

class _HomeMusicPlayerCard extends StatefulWidget {
  const _HomeMusicPlayerCard({required this.onOpen});
  final VoidCallback onOpen;

  @override
  State<_HomeMusicPlayerCard> createState() => _HomeMusicPlayerCardState();
}

class _HomeMusicPlayerCardState extends State<_HomeMusicPlayerCard> {
  final WaveMediaPlayback _media = WaveMediaPlayback.instance;

  @override
  void initState() {
    super.initState();
    _media.addListener(_refresh);
    _media.refresh();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _media.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final value = _media.player?.value;
    final active = !_media.movie &&
        !_media.stopped &&
        value?.isInitialized == true &&
        (_media.fileName?.isNotEmpty ?? false);
    final playing = active && value?.isPlaying == true;
    final matchingTracks = _media.musicLibrary
        .where((track) => track.uri == _media.nativeFile)
        .toList(growable: false);
    final currentTrack = matchingTracks.isEmpty ? null : matchingTracks.first;
    final canSkip = active && currentTrack != null && _media.musicLibrary.length > 1;
    return WaveGlassCard(
      colors: const [Color(0xFFF4FFFF), Color(0xFFDDF7F5)],
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      onTap: widget.onOpen,
      child: Column(
        children: [
          Row(
            children: [
              Image.asset('assets/images/music.png', width: 72, height: 72,
                  fit: BoxFit.contain),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      active ? (_media.fileName ?? 'Music Player') : 'Music Player',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: WaveColors.ink,
                        fontSize: 20,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      active
                          ? '${playing ? 'Now playing' : 'Paused'}${currentTrack?.artist.isNotEmpty == true ? ' · ${currentTrack!.artist}' : ''}'
                          : 'Play music and videos on this device.',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: WaveColors.muted,
                        fontSize: 13,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: WaveColors.deepTeal),
            ],
          ),
          if (active) ...[
            const SizedBox(height: 7),
            Row(
              children: [
                Expanded(
                  child: Text(
                    playing ? 'Playing' : 'Playback paused',
                    style: const TextStyle(
                      color: WaveColors.deepTeal,
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Previous track',
                  visualDensity: VisualDensity.compact,
                  onPressed: canSkip ? () => _media.skipLibraryTrack(-1) : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                IconButton.filledTonal(
                  tooltip: playing ? 'Pause' : 'Play',
                  visualDensity: VisualDensity.compact,
                  onPressed: _media.loading ? null : _media.toggle,
                  icon: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                      key: ValueKey<bool>(playing),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next track',
                  visualDensity: VisualDensity.compact,
                  onPressed: canSkip ? () => _media.skipLibraryTrack(1) : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
                IconButton(
                  tooltip: 'Stop',
                  visualDensity: VisualDensity.compact,
                  onPressed: _media.stop,
                  icon: const Icon(Icons.stop_rounded),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  final String title, caption, art;
  final List<Color> colors;
  final VoidCallback onTap;
  const _FeatureCard({
    required this.title,
    required this.caption,
    required this.art,
    required this.colors,
    required this.onTap,
  });
  @override
  Widget build(BuildContext context) => WaveGlassCard(
    onTap: onTap,
    colors: colors,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 16),
    child: Row(
      children: [
        Image.asset(art, width: 128, height: 116, fit: BoxFit.contain),
        const SizedBox(width: 5),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: WaveColors.ink,
                  fontSize: 21,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                caption,
                style: const TextStyle(
                  color: WaveColors.muted,
                  fontSize: 13,
                  height: 1.38,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 2),
      ],
    ),
  );
}

