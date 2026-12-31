import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// A drawn photo of the white printed drawer with 4 slots, for tests. It is a
/// drawing, not a real photo.
ui.Image drawDrawer({int width = 1024, int height = 768}) {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(width / 1024, height / 768);
  canvas.drawRect(const Rect.fromLTWH(0, 0, 1024, 768), Paint()..color = const Color(0xFF55606A));
  canvas.save();
  canvas.translate(512, 384);
  canvas.rotate(0.03); // nobody mounts a camera perfectly straight
  canvas.translate(-512, -384);
  final drawer = RRect.fromLTRBR(120, 130, 904, 640, const Radius.circular(14));
  canvas.drawRRect(drawer.shift(const Offset(8, 10)), Paint()..color = Colors.black38);
  canvas.drawRRect(drawer, Paint()..color = const Color(0xFFF4F4F1));
  for (var n = 0; n < 4; n++) {
    final slot = Rect.fromLTWH(140 + n * 189.0, 152, 173, 466);
    canvas.drawRect(slot, Paint()..color = const Color(0xFF2B2B2E));
    if (n == 3) continue; // one empty slot
    final strip = slot.deflate(12);
    canvas.drawRRect(RRect.fromRectAndRadius(strip, const Radius.circular(8)),
        Paint()..color = const Color(0xFFB9BEC4));
    for (var pocket = 0; pocket < 10; pocket++) {
      final at = Offset(strip.left + (pocket.isEven ? 0.28 : 0.72) * strip.width,
          strip.top + 46 + (pocket ~/ 2) * 88);
      final taken = pocket < n + 1;
      canvas.drawCircle(at, 27, Paint()..color = taken ? const Color(0xFF7E858C) : Colors.white);
    }
  }
  canvas.restore();
  return recorder.endRecording().toImageSync(width, height);
}

/// Shows a picture that is ready at once.
class ReadyPicture extends ImageProvider<ReadyPicture> {
  final ui.Image image;
  const ReadyPicture(this.image);

  @override
  Future<ReadyPicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(ReadyPicture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(SynchronousFuture(ImageInfo(image: image.clone())));
}

/// A picture whose link does not work.
class BrokenPicture extends ImageProvider<BrokenPicture> {
  const BrokenPicture();

  @override
  Future<BrokenPicture> obtainKey(ImageConfiguration configuration) => SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(BrokenPicture key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(Future.error(StateError('the link expired')));
}
