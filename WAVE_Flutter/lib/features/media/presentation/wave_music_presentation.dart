part of 'wave_media_screen.dart';

extension _WaveMusicPresentation on _WaveMediaScreenState {
  Widget _buildMusic() {
    final title = _nowPlaying ? 'Now Playing' : 'Music Player';
    return PopScope(
      canPop: !_nowPlaying,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _nowPlaying) _showNowPlaying(false);
      },
      child: Scaffold(
        body: WaveBackground(
          child: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: WaveTopBar(
                          title: title,
                          back: true,
                          centerTitle: _nowPlaying,
                          backIcon: _nowPlaying
                              ? Icons.keyboard_arrow_down_rounded
                              : Icons.arrow_back_ios_new_rounded,
                          onBack: _nowPlaying
                              ? () => _showNowPlaying(false)
                              : null,
                        ),
                      ),
                      if (!_nowPlaying)
                        IconButton(
                          tooltip: _showSearch ? 'Hide search' : 'Search music',
                          icon: Icon(
                            _showSearch
                                ? Icons.search_off_rounded
                                : Icons.search_rounded,
                          ),
                          onPressed: () => _updatePresentation(() {
                            _showSearch = !_showSearch;
                            if (!_showSearch) _search = '';
                          }),
                        ),
                    ],
                  ),
                ),
                Expanded(
                  child: _nowPlaying ? _nowPlayingBody() : _musicLibrary(),
                ),
                if (!_nowPlaying && _ready) _miniPlayer(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showNowPlaying(bool next) {
    _updatePresentation(() => _nowPlaying = next);
  }

  List<WaveDeviceTrack> _filteredTracks() {
    final query = _search.trim().toLowerCase();
    final tracks = media.musicLibrary.where((track) {
      if (query.isEmpty) return true;
      return '${track.title} ${track.artist} ${track.album} ${track.folder}'
          .toLowerCase().contains(query);
    }).toList();
    int compareTitle(WaveDeviceTrack a, WaveDeviceTrack b) =>
        a.title.toLowerCase().compareTo(b.title.toLowerCase());
    switch (_musicSort) {
      case _MusicSort.library:
        break;
      case _MusicSort.title:
        tracks.sort(compareTitle);
      case _MusicSort.artist:
        tracks.sort((a, b) {
          final artist = a.artist.toLowerCase().compareTo(
            b.artist.toLowerCase(),
          );
          return artist == 0 ? compareTitle(a, b) : artist;
        });
      case _MusicSort.duration:
        tracks.sort((a, b) => a.duration.compareTo(b.duration));
    }
    return tracks;
  }

  Widget _musicLibrary() {
    final tracks = _filteredTracks();
    final entries = <Object>[];
    if (_musicCategory == _MusicCategory.songs) {
      entries.addAll(tracks);
    } else {
      final groups = <String, List<WaveDeviceTrack>>{};
      for (final track in tracks) {
        final label = switch (_musicCategory) {
          _MusicCategory.albums => track.album.trim().isEmpty
              ? 'Unknown Album' : track.album.trim(),
          _MusicCategory.artists => _artistLabel(track.artist),
          _MusicCategory.folders => track.folder.trim().isEmpty
              ? 'Unknown Folder' : track.folder.trim(),
          _MusicCategory.songs => '',
        };
        groups.putIfAbsent(label, () => []).add(track);
      }
      final labels = groups.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final label in labels) {
        entries.add('$label · ${groups[label]!.length}');
        entries.addAll(groups[label]!);
      }
    }
    return CustomScrollView(
      key: const PageStorageKey('wave.music.library'),
      controller: _musicScroll,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
          sliver: SliverList.list(
            children: [
              const _LocalMusicBanner(),
              const SizedBox(height: 12),
              _categories(),
              if (_showSearch) ...[
                const SizedBox(height: 8),
                TextFormField(
                  initialValue: _search,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Search songs, artists, albums or folders',
                    prefixIcon: Icon(Icons.search_rounded),
                  ),
                  onChanged: (value) =>
                      _updatePresentation(() => _search = value),
                ),
              ],
              _libraryActions(tracks),
              if (media.libraryLoading || media.loading)
                const LinearProgressIndicator(),
              if (media.error case final error?) WaveNote(error),
              if (!media.musicAccessGranted && !media.libraryLoading)
                _musicAccessOptions()
              else if (media.musicAccessGranted &&
                  entries.isEmpty &&
                  !media.libraryLoading)
                WaveEmptyState(
                  icon: Icons.library_music_outlined,
                  title: _search.trim().isEmpty
                      ? 'No Music Found'
                      : 'No Matching Music',
                  subtitle: _search.trim().isEmpty
                      ? 'Choose an audio file to start listening.'
                      : 'Try a different song or artist.',
                ),
              if (media.musicAccessGranted)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: media.loading
                        ? null
                        : () => media.pick(asMovie: false),
                    icon: const Icon(Icons.folder_open_rounded),
                    label: const Text('Choose Audio File'),
                  ),
                ),
            ],
          ),
        ),
        if (media.musicAccessGranted)
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.builder(
              itemCount: entries.length,
              itemBuilder: (context, index) {
                final entry = entries[index];
                if (entry is String) return WaveLabel(entry);
                final track = entry as WaveDeviceTrack;
                return _MusicTrackRow(
                  track: track,
                  selected: _ready && media.nativeFile == track.uri,
                  playing: _playing && media.nativeFile == track.uri,
                  enabled: !media.loading,
                  onPlay: () => _playTrack(track),
                  onNowPlaying: () => _showNowPlaying(true),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _categories() => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      ChoiceChip(
        label: const Text('Songs'),
        selected: _musicCategory == _MusicCategory.songs,
        onSelected: (_) => _updatePresentation(
          () => _musicCategory = _MusicCategory.songs,
        ),
      ),
      ChoiceChip(
        label: const Text('Albums'),
        selected: _musicCategory == _MusicCategory.albums,
        onSelected: (_) => _updatePresentation(
          () => _musicCategory = _MusicCategory.albums,
        ),
      ),
      ChoiceChip(
        label: const Text('Artists'),
        selected: _musicCategory == _MusicCategory.artists,
        onSelected: (_) => _updatePresentation(
          () => _musicCategory = _MusicCategory.artists,
        ),
      ),
      ChoiceChip(
        label: const Text('Folders'),
        selected: _musicCategory == _MusicCategory.folders,
        onSelected: (_) => _updatePresentation(
          () => _musicCategory = _MusicCategory.folders,
        ),
      ),
    ],
  );

  Widget _libraryActions(List<WaveDeviceTrack> tracks) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 4,
    children: [
      TextButton.icon(
        onPressed: tracks.isEmpty || media.loading
            ? null
            : () => _shuffle(tracks),
        icon: const Icon(Icons.shuffle_rounded, size: 17),
        label: const Text('Shuffle'),
      ),
      Text(
        tracks.length == media.musicLibrary.length
            ? '${tracks.length} ${tracks.length == 1 ? 'track' : 'tracks'}'
            : '${tracks.length} of ${media.musicLibrary.length} tracks',
      ),
      PopupMenuButton<_MusicSort>(
        tooltip: 'Sort tracks',
        enabled: tracks.isNotEmpty,
        initialValue: _musicSort,
        onSelected: (value) => _updatePresentation(() => _musicSort = value),
        itemBuilder: (_) => const [
          PopupMenuItem(value: _MusicSort.library, child: Text('Device order')),
          PopupMenuItem(value: _MusicSort.title, child: Text('Title')),
          PopupMenuItem(value: _MusicSort.artist, child: Text('Artist')),
          PopupMenuItem(value: _MusicSort.duration, child: Text('Duration')),
        ],
        child: const Padding(
          padding: EdgeInsets.symmetric(horizontal: 8, vertical: 13),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.sort_rounded, size: 17),
              SizedBox(width: 4),
              Text('Sort'),
            ],
          ),
        ),
      ),
      IconButton(
        tooltip: 'Refresh music',
        onPressed: media.libraryLoading ? null : () => media.loadMusicLibrary(),
        icon: const Icon(Icons.refresh_rounded, size: 20),
      ),
    ],
  );

  Widget _musicAccessOptions() => WaveGlassCard(
    child: Column(
      children: [
        const Text('Allow WAVE to read your music library or choose a file.'),
        const SizedBox(height: 8),
        WavePrimaryButton(
          title: 'Allow Music Access',
          onPressed: media.loadMusicLibrary,
        ),
        TextButton(
          onPressed: media.loading ? null : () => media.pick(asMovie: false),
          child: const Text('Choose Audio File'),
        ),
        TextButton(
          onPressed: native.openAppSettings,
          child: const Text('Open App Permission Settings'),
        ),
      ],
    ),
  );

  String _clock(Duration value) =>
      '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';

  Widget _miniPlayer() {
    final current = media.player!.value;
    final progress = current.duration.inMilliseconds > 0
        ? (current.position.inMilliseconds / current.duration.inMilliseconds)
              .clamp(0.0, 1.0)
        : null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 3),
      child: WaveGlassCard(
        radius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => _showNowPlaying(true),
                    borderRadius: BorderRadius.circular(16),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 4,
                        horizontal: 3,
                      ),
                      child: Row(
                        children: [
                          const _MusicArtwork(size: 38),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  media.fileName ?? 'Now Playing',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  _artistLabel(_selectedTrack?.artist ?? ''),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Previous music track',
                  onPressed: _canSkip ? () => _skipTrack(-1) : null,
                  icon: const Icon(Icons.skip_previous_rounded),
                ),
                _PlayControl(playing: _playing, onTap: media.toggle, size: 48),
                IconButton(
                  tooltip: 'Next music track',
                  onPressed: _canSkip ? () => _skipTrack(1) : null,
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
            Row(children: [
              Text('${_clock(current.position)} / ${_clock(current.duration)}',
                  style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(width: 12),
              const Icon(Icons.volume_down_rounded, size: 18),
              Expanded(child: Slider(
                semanticFormatterCallback: (v) => '${(v * 100).round()}%',
                value: media.localVolume.clamp(0.0, 1.0),
                onChanged: media.setLocalVolume,
              )),
            ]),
            if (progress != null)
              LinearProgressIndicator(
                value: progress,
                minHeight: 2,
                borderRadius: BorderRadius.circular(2),
              ),
          ],
        ),
      ),
    );
  }

  Widget _nowPlayingBody() {
    final size = MediaQuery.sizeOf(context);
    final art = math.min(250.0, math.min(size.width * .61, size.height * .29));
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 9, 16, 16),
      children: [
        Center(child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onDoubleTapDown: (tap) => _artSeek = tap.localPosition.dx < art / 2 ? -10 : 10,
          onDoubleTap: () => _skipVideo(_artSeek),
          child: _MusicArtwork(size: art),
        )),
        const SizedBox(height: 18),
        Text(
          _ready ? media.fileName ?? 'Now Playing' : 'No song selected',
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleLarge,
        ),
        if (_ready)
          Text(
            _artistLabel(_selectedTrack?.artist ?? ''),
            textAlign: TextAlign.center,
          ),
        _MediaTimeline(media: media, ready: _ready),
        const SizedBox(height: 10),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 6,
          children: [
            IconButton.filledTonal(
              tooltip: 'Play a random track',
              icon: const Icon(Icons.shuffle_rounded),
              onPressed: media.musicLibrary.isEmpty || media.loading
                  ? null
                  : () => _shuffle(media.musicLibrary),
            ),
            IconButton.filledTonal(
              tooltip: 'Previous music track',
              icon: const Icon(Icons.skip_previous_rounded),
              onPressed: _canSkip ? () => _skipTrack(-1) : null,
            ),
            _PlayControl(
              playing: _playing,
              onTap: _ready ? media.toggle : null,
            ),
            IconButton.filledTonal(
              tooltip: 'Next music track',
              icon: const Icon(Icons.skip_next_rounded),
              onPressed: _canSkip ? () => _skipTrack(1) : null,
            ),
            const Tooltip(
              message: 'Repeat is unavailable',
              child: IconButton(
                onPressed: null,
                icon: Icon(Icons.repeat_rounded),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        WaveGlassCard(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Wrap(
            alignment: WrapAlignment.spaceEvenly,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              _MediaSpeed(media: media, ready: _ready),
              const Tooltip(
                message: 'Sleep timer is unavailable',
                child: ActionChip(
                  avatar: Icon(Icons.bedtime_outlined),
                  label: Text('Sleep'),
                ),
              ),
            ],
          ),
        ),
        Row(
          children: [
            const Icon(Icons.volume_down_rounded),
            Expanded(
              child: Slider(
                value: media.localVolume.clamp(0.0, 1.0),
                onChanged: _ready ? media.setLocalVolume : null,
              ),
            ),
            Text('${(media.localVolume * 100).round()}%'),
          ],
        ),
        if (media.buffering || media.loading) const LinearProgressIndicator(),
        if (media.error case final error?) WaveNote(error),
      ],
    );
  }
}

String _artistLabel(String artist) =>
    artist.isEmpty ? 'Unknown artist' : artist;

class _LocalMusicBanner extends StatelessWidget {
  const _LocalMusicBanner();

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: appearance.gradient(
          const LinearGradient(
            colors: [Color(0xFF005B62), WaveColors.deepTeal, Color(0xFF56DDDA)],
            stops: [0, .54, 1],
          ),
        ),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white),
        boxShadow: WaveDesign.haloShadows,
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Local Music',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 3),
                  Text(
                    'Play tracks from your device.',
                    style: TextStyle(color: Colors.white),
                  ),
                ],
              ),
            ),
            Image.asset(
              'assets/images/headphones.png',
              width: 80 * appearance.componentScale,
              height: 75,
              fit: BoxFit.contain,
            ),
          ],
        ),
      ),
    );
  }
}

class _MusicTrackRow extends StatelessWidget {
  const _MusicTrackRow({
    required this.track,
    required this.selected,
    required this.playing,
    required this.enabled,
    required this.onPlay,
    required this.onNowPlaying,
  });

  final WaveDeviceTrack track;
  final bool selected;
  final bool playing;
  final bool enabled;
  final VoidCallback onPlay;
  final VoidCallback onNowPlaying;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 7),
    child: WaveGlassCard(
      radius: 18,
      colors: selected ? const [WaveColors.lightAqua] : null,
      padding: EdgeInsets.zero,
      child: ListTile(
        contentPadding: const EdgeInsets.only(left: 10, right: 2),
        leading: const _MusicArtwork(size: 42),
        title: Text(track.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${_artistLabel(track.artist)}  •  ${_mediaTime(track.duration)}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        onTap: enabled ? onPlay : null,
        trailing: PopupMenuButton<bool>(
          tooltip: playing ? 'Playing. Track actions' : 'Track actions',
          enabled: enabled,
          icon: Icon(
            playing ? Icons.graphic_eq_rounded : Icons.more_vert_rounded,
          ),
          onSelected: (openPlayer) => openPlayer ? onNowPlaying() : onPlay(),
          itemBuilder: (_) => [
            const PopupMenuItem(value: false, child: Text('Play track')),
            if (selected)
              const PopupMenuItem(value: true, child: Text('Now Playing')),
          ],
        ),
      ),
    ),
  );
}

class _MusicArtwork extends StatelessWidget {
  const _MusicArtwork({required this.size});

  final double size;

  @override
  Widget build(BuildContext context) {
    final appearance = WaveAppearance.of(context);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: appearance.gradient(
            const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0xFFF0FFFD), Color(0xFF80E8E3), Color(0xFF149E9F)],
            ),
          ),
          borderRadius: BorderRadius.circular(size > 60 ? 30 : 10),
          boxShadow: size > 60 ? WaveDesign.haloShadows : null,
        ),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              Icons.graphic_eq_rounded,
              size: size * .75,
              color: Colors.white70,
            ),
            Icon(
              Icons.music_note_rounded,
              size: size * .43,
              color: appearance.color(WaveColors.deepTeal),
            ),
          ],
        ),
      ),
    );
  }
}
