// Builds the logo used in email mastheads.
//
// Email needs its own asset rather than reusing the app artwork:
//
//   - It must be small. Every recipient downloads it, often on mobile data.
//   - It must be exactly twice its display size, because email has no
//     srcset and retina sharpness comes only from over-sizing and scaling
//     down with explicit width and height attributes.
//   - It keeps its transparency, so it sits on the masthead's animated
//     gradient without a visible box behind it. The masthead is always dark
//     regardless of the recipient's colour scheme, so light artwork on
//     transparency is safe here.
//
// Run from an app directory:
//   dart run ../tools/make_email_logo.dart
import 'dart:io';

import 'package:image/image.dart' as img;

/// Displayed at 180 CSS pixels wide, so the file is 360 for retina.
const _displayWidth = 180;
const _scale = 2;

void main() {
  final source = img.decodePng(
    File('assets/images/logo_wordmark.png').readAsBytesSync(),
  );
  if (source == null) {
    stderr.writeln('Could not read assets/images/logo_wordmark.png');
    exitCode = 1;
    return;
  }

  final width = _displayWidth * _scale;
  final height = (source.height * (width / source.width)).round();

  final resized = img.copyResize(
    source,
    width: width,
    height: height,
    interpolation: img.Interpolation.cubic,
  );

  final out = File('assets/images/email_logo.png')
    ..writeAsBytesSync(img.encodePng(resized, level: 9));

  stdout.writeln(
    'wrote ${out.path}  ${width}x$height  '
    '${(out.lengthSync() / 1024).toStringAsFixed(1)}KB  '
    '(displays at ${_displayWidth}px)',
  );
}
