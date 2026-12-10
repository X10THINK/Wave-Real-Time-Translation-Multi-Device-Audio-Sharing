import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

/// The startup lockup and the real Home header share the official artwork.
class WaveStartupBrand extends StatelessWidget {
  const WaveStartupBrand({
    super.key,
    required this.inHeader,
    required this.animateArrival,
    this.splashWidth = 182,
    this.splashHeight = 142,
  });

  static const _tag = 'wave.startup.brand';

  final bool inHeader;
  final bool animateArrival;
  final double splashWidth;
  final double splashHeight;

  @override
  Widget build(BuildContext context) {
    final brand = SizedBox(
      width: inHeader ? 165 : splashWidth,
      height: inHeader ? 39 : splashHeight,
      child: _BrandArtwork(progress: inHeader ? 1 : 0),
    );
    if (!animateArrival || MediaQuery.disableAnimationsOf(context))
      return brand;
    return Hero(
      tag: _tag,
      flightShuttleBuilder: (context, animation, direction, from, to) {
        return AnimatedBuilder(
          animation: animation,
          builder: (context, _) => _BrandArtwork(
            progress: Curves.easeInOutCubic.transform(animation.value),
          ),
        );
      },
      child: brand,
    );
  }
}

class _BrandArtwork extends StatelessWidget {
  const _BrandArtwork({required this.progress});

  final double progress;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, bounds) {
      final width = bounds.maxWidth;
      final height = bounds.maxHeight;
      double scale(double from, double to, double length) =>
          lerpDouble(from, to, progress)! * length;
      return Stack(
        children: [
          Positioned(
            left: scale(.21, 0, width),
            top: 0,
            width: scale(.58, 38 / 165, width),
            height: scale(.72, 1, height),
            child: Image.asset(
              'assets/images/wave_icon.png',
              fit: BoxFit.contain,
            ),
          ),
          Positioned(
            left: scale(0, 44 / 165, width),
            top: scale(.73, 0, height),
            width: scale(1, 121 / 165, width),
            height: scale(.27, 1, height),
            child: Image.asset(
              'assets/images/wave_wordmark.png',
              fit: BoxFit.contain,
              semanticLabel: 'WAVE',
            ),
          ),
        ],
      );
    },
  );
}
