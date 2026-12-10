part of 'wave_media_screen.dart';

extension _WaveVideoPresentation on _WaveMediaScreenState {
  Widget _buildVideo() => PopScope(
    canPop: !_fullscreen,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && _fullscreen) _setFullscreen(false);
    },
    child: _fullscreen ? _immersiveVideo() : _inlineVideo(),
  );

  Widget _inlineVideo() {
    final theme = Theme.of(context);
    return Scaffold(
      body: WaveBackground(
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 10, 16, 4),
                child: WaveTopBar(title: 'Video Player', back: true),
              ),
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 5, 20, 8),
                child: Text(
                  'Watch a video and share its audio with nearby devices.',
                ),
              ),
              Expanded(
                child: ListView(
                  key: const PageStorageKey('wave.video.player'),
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 20),
                  children: [
                    _videoViewport(),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 7,
                      runSpacing: 4,
                      children: [
                        for (final mode in ['fit', 'fill', 'zoom'])
                          ChoiceChip(
                            label: Text(_fitLabel(mode)),
                            avatar: Icon(_fitIcon(mode), size: 17),
                            selected: _videoFit == mode,
                            onSelected: _ready && !_changingFit
                                ? (_) => _setVideoFit(mode)
                                : null,
                          ),
                      ],
                    ),
                    const SizedBox(height: 7),
                    WaveGlassCard(
                      radius: 20,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          const WavePearlIcon(
                            icon: Icons.movie_outlined,
                            size: 39,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _ready
                                      ? media.fileName ?? 'Selected video'
                                      : 'No video selected',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium,
                                ),
                                const Text('Local video playback'),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    _MediaTimeline(media: media, ready: _ready, compact: true),
                    const SizedBox(height: 8),
                    _videoTransport(),
                    const SizedBox(height: 12),
                    WavePrimaryButton(
                      title: 'Open Video',
                      outlined: true,
                      icon: Icons.folder_open_rounded,
                      onPressed: media.loading
                          ? null
                          : () => media.pick(asMovie: true),
                    ),
                    if (media.loading || media.buffering) ...[
                      const SizedBox(height: 10),
                      const LinearProgressIndicator(),
                    ],
                    if (media.error case final error?) WaveNote(error),
                    const SizedBox(height: 12),
                    _AudioSharePanel(
                      native: native,
                      movie: true,
                      onStart: _startAudioShare,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _videoViewport() => LayoutBuilder(
    builder: (context, constraints) {
      final current = media.player?.value;
      final ratio = _ready ? current!.aspectRatio : 16 / 9;
      final heightCap = MediaQuery.sizeOf(context).height * .62;
      final height = math.min(constraints.maxWidth / ratio, heightCap);
      final position = _ready ? current!.position : Duration.zero;
      final duration = _ready ? current!.duration : Duration.zero;
      return SizedBox(
        height: height,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: ColoredBox(
            color: const Color(0xFF102933),
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_ready) ...[
                  _videoSurface(),
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: _toggleVideoControls,
                  ),
                  IgnorePointer(
                    ignoring: !_videoControlsVisible,
                    child: ExcludeSemantics(
                      excluding: !_videoControlsVisible,
                      child: AnimatedOpacity(
                        opacity: _videoControlsVisible ? 1 : 0,
                        duration: _controlFade,
                        child: Stack(
                          children: [
                            Center(
                              child: _PlayControl(
                                playing: _playing,
                                onTap: media.toggle,
                                size: 52,
                                onVideo: true,
                              ),
                            ),
                            Positioned(
                              bottom: 0,
                              left: 0,
                              right: 0,
                              child: DecoratedBox(
                                decoration: const BoxDecoration(
                                  gradient: _bottomVideoScrim,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.only(
                                    left: 12,
                                    right: 4,
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          '${_mediaTime(position)} / ${_mediaTime(duration)}',
                                          style: const TextStyle(
                                            color: Colors.white,
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        tooltip: 'Fullscreen',
                                        color: Colors.white,
                                        icon: const Icon(
                                          Icons.fullscreen_rounded,
                                        ),
                                        onPressed: () => _setFullscreen(true),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ] else
                  const Center(
                    child: Icon(
                      Icons.movie_outlined,
                      color: Colors.white54,
                      size: 58,
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );

  Widget _videoSurface() {
    final view = AndroidView(
      key: _videoSurfaceKey,
      viewType: 'wave/native_video',
    );
    if (_videoFit != 'fill') return view;
    return LayoutBuilder(
      builder: (context, bounds) {
        // Media3 Fill assumes that the surface ratio has already been chosen.
        // Use a cover-sized surface so Fill fills without stretching the frame.
        final ratio = media.player!.value.aspectRatio;
        final width = math.max(bounds.maxWidth, bounds.maxHeight * ratio);
        final height = width / ratio;
        return ClipRect(
          child: OverflowBox(
            minWidth: width,
            maxWidth: width,
            minHeight: height,
            maxHeight: height,
            child: view,
          ),
        );
      },
    );
  }

  Widget _immersiveVideo() => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      fit: StackFit.expand,
      children: [
        if (_ready) _videoSurface(),
        GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _toggleVideoControls,
        ),
        IgnorePointer(
          ignoring: !_videoControlsVisible,
          child: ExcludeSemantics(
            excluding: !_videoControlsVisible,
            child: AnimatedOpacity(
              opacity: _videoControlsVisible ? 1 : 0,
              duration: _controlFade,
              child: SafeArea(
                child: Column(
                  children: [
                    DecoratedBox(
                      decoration: const BoxDecoration(gradient: _topVideoScrim),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          children: [
                            IconButton(
                              tooltip: 'Exit fullscreen',
                              icon: const Icon(
                                Icons.arrow_back_rounded,
                                color: Colors.white,
                              ),
                              onPressed: () => _setFullscreen(false),
                            ),
                            Expanded(
                              child: Text(
                                media.fileName ?? 'Video Player',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            PopupMenuButton<String>(
                              tooltip: 'Video scaling',
                              icon: const Icon(
                                Icons.aspect_ratio_rounded,
                                color: Colors.white,
                              ),
                              initialValue: _videoFit,
                              enabled: _ready && !_changingFit,
                              onSelected: _setVideoFit,
                              itemBuilder: (_) => [
                                for (final mode in ['fit', 'fill', 'zoom'])
                                  PopupMenuItem(
                                    value: mode,
                                    child: Text(_fitLabel(mode)),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: SingleChildScrollView(
                          reverse: true,
                          padding: const EdgeInsets.all(12),
                          child: Container(
                            decoration: BoxDecoration(
                              color: const Color(0xCF10262E),
                              border: Border.all(color: Colors.white30),
                              borderRadius: BorderRadius.circular(22),
                            ),
                            padding: const EdgeInsets.fromLTRB(9, 0, 9, 6),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _MediaTimeline(
                                  media: media,
                                  ready: _ready,
                                  dark: true,
                                  compact: true,
                                ),
                                _videoTransport(dark: true),
                                if (media.buffering)
                                  const LinearProgressIndicator(minHeight: 2),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );

  Widget _videoTransport({bool dark = false}) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 9,
    runSpacing: 6,
    children: [
      IconButton.filledTonal(
        tooltip: 'Rewind 10 seconds',
        icon: const Icon(Icons.replay_10_rounded),
        style: dark ? _videoOverlayButton : null,
        onPressed: _ready ? () => _skipVideo(-10) : null,
      ),
      _PlayControl(
        playing: _playing,
        onTap: _ready ? media.toggle : null,
        size: dark ? 56 : 62,
      ),
      IconButton.filledTonal(
        tooltip: 'Forward 10 seconds',
        icon: const Icon(Icons.forward_10_rounded),
        style: dark ? _videoOverlayButton : null,
        onPressed: _ready ? () => _skipVideo(10) : null,
      ),
    ],
  );

  void _toggleVideoControls() =>
      _updatePresentation(() => _videoControlsVisible = !_videoControlsVisible);

  Duration get _controlFade => MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : const Duration(milliseconds: 180);
}

final _videoOverlayButton = IconButton.styleFrom(
  foregroundColor: Colors.white,
  backgroundColor: Colors.white24,
);
const _topVideoScrim = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Colors.black87, Colors.black26],
);
const _bottomVideoScrim = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Colors.transparent, Colors.black87],
);

String _fitLabel(String mode) => switch (mode) {
  'fill' => 'Fill',
  'zoom' => 'Zoom',
  _ => 'Fit',
};

IconData _fitIcon(String mode) => switch (mode) {
  'fill' => Icons.crop_free_rounded,
  'zoom' => Icons.zoom_in_rounded,
  _ => Icons.aspect_ratio_rounded,
};
