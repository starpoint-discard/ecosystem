// Builds the splash and adaptive icon source images from the Figma logo.
//
// The logo ships as 2100x1500 with its artwork running edge to edge. Both
// flutter_native_splash and Android 12's splash API place a source image on a
// fixed canvas and clip whatever does not fit, so an edge to edge wide image
// gets its left and right cut off. That is exactly what happened: the wordmark
// read "R POINT DISCAR" on device.
//
// The fix is not a different splash config, it is a correctly shaped source:
// a square canvas with the logo contained inside a safe area, so there is
// nothing near the edges for the platform to clip.
//
// Run from the repo root:
//   dart run tools/make_splash_asset.dart
import 'dart:io';

import 'package:image/image.dart' as img;

/// Canvas size. Android 12 expects a 1152px source whose artwork sits inside
/// the middle third, since the system masks it to a circle.
const _canvas = 1152;

/// How much of the canvas width the artwork may occupy.
///
/// Android 12 masks the splash to a circle covering roughly two thirds of the
/// canvas, so anything wider than this is cropped by the platform rather than
/// scaled down. 0.60 keeps the wordmark whole with room to spare.
const _contentRatio = 0.60;

void main() {
  const apps = ['starpoint_discard_userapp', 'starpoint_discard_riderapp'];

  for (final app in apps) {
    final sourcePath = '$app/assets/images/logo_wordmark.png';
    final source = img.decodePng(File(sourcePath).readAsBytesSync());
    if (source == null) {
      stderr.writeln('Could not read $sourcePath');
      exitCode = 1;
      return;
    }

    // Scale to fit the safe area on whichever axis binds first, so a wide
    // wordmark is limited by width and a tall mark by height.
    final maxWidth = (_canvas * _contentRatio).round();
    final maxHeight = (_canvas * _contentRatio).round();
    final scale = [
      maxWidth / source.width,
      maxHeight / source.height,
    ].reduce((a, b) => a < b ? a : b);

    final scaled = img.copyResize(
      source,
      width: (source.width * scale).round(),
      height: (source.height * scale).round(),
      interpolation: img.Interpolation.cubic,
    );

    // The background is painted rather than left transparent, so the splash
    // matches the dark design instead of flashing white on some launchers.
    final canvas = img.Image(width: _canvas, height: _canvas)
      ..clear(img.ColorRgb8(0x11, 0x11, 0x11));

    img.compositeImage(
      canvas,
      scaled,
      dstX: ((_canvas - scaled.width) / 2).round(),
      dstY: ((_canvas - scaled.height) / 2).round(),
    );

    final outPath = '$app/assets/images/splash_logo.png';
    File(outPath).writeAsBytesSync(img.encodePng(canvas));
    stdout.writeln(
      'wrote $outPath  ${_canvas}x$_canvas  '
      'artwork ${scaled.width}x${scaled.height}',
    );
  }
}
