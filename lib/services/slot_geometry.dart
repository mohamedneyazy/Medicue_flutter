import 'dart:math' as math;
import 'dart:ui';

import '../models/models.dart';

// The lines a user puts on the walls of the drawer in a photo ("Set slot
// positions"). All points are fractions (0..1) of the photo's width and height.

/// 5 walls for 4 slots.
const slotCount = 4;

/// The server refuses a slot smaller than this share of the photo.
const _minSlotArea = 0.002;

/// 5 upright lines with the same distance between them, slot 1 on the left.
List<SlotLine> evenSlotLines() => [
      for (var i = 0; i <= slotCount; i++)
        SlotLine(Offset(0.1 + 0.8 * i / slotCount, 0.15), Offset(0.1 + 0.8 * i / slotCount, 0.85)),
    ];

/// The lines for a camera that sees the drawer the other way round. The order is
/// turned round and so are the two ends of each line, which is half a turn: with
/// only one of them the drawer would be mirrored, and no camera sees that.
List<SlotLine> swapSides(List<SlotLine> lines) =>
    [for (final line in lines.reversed) SlotLine(line.bottom, line.top)];

/// The 4 corners of a slot: clockwise in the photo when the lines are right.
List<Offset> slotOutline(List<SlotLine> lines, int slotNumber) {
  final left = lines[slotNumber - 1], right = lines[slotNumber];
  return [left.top, right.top, right.bottom, left.bottom];
}

/// Clockwise and without a dent, as the server wants every slot.
bool _isClockwise(List<Offset> outline) {
  for (var i = 0; i < 4; i++) {
    final a = outline[i], b = outline[(i + 1) % 4], c = outline[(i + 2) % 4];
    if ((b.dx - a.dx) * (c.dy - b.dy) - (b.dy - a.dy) * (c.dx - b.dx) <= 0) return false;
  }
  return true;
}

double _area(List<Offset> outline) {
  var twice = 0.0;
  for (var i = 0; i < 4; i++) {
    final a = outline[i], b = outline[(i + 1) % 4];
    twice += a.dx * b.dy - b.dx * a.dy;
  }
  return twice / 2;
}

/// The lines don't cross, are not mirrored and leave room for every slot.
bool slotLinesFit(List<SlotLine> lines) {
  for (var n = 1; n < lines.length; n++) {
    final outline = slotOutline(lines, n);
    if (!_isClockwise(outline) || _area(outline) <= _minSlotArea) return false;
  }
  return true;
}

/// Where the inner lines are inside the drawer, seen straight from above (0..1
/// across, 0..1 down). It stays the same while the corners move, so the inner
/// lines follow them the way the real walls would in the photo.
class InnerLines {
  final List<SlotLine> _places;
  const InnerLines._(this._places);

  /// Walls with the same distance between them.
  factory InnerLines.even() => InnerLines._([
        for (var i = 1; i < slotCount; i++)
          SlotLine(Offset(i / slotCount, 0), Offset(i / slotCount, 1)),
      ]);

  /// The places the inner lines have now, or [InnerLines.even] when the corners are crossed.
  factory InnerLines.of(List<SlotLine> lines) {
    final view = _View.of(lines);
    if (view == null) return InnerLines.even();
    return InnerLines._([
      for (final line in lines.sublist(1, lines.length - 1))
        SlotLine(view.flat(line.top), view.flat(line.bottom)),
    ]);
  }

  /// All 5 lines for the outer walls [first] and [last].
  List<SlotLine> between(SlotLine first, SlotLine last) {
    final view = _View.of([first, last]);
    Offset place(Offset p) {
      if (view != null) return _inPhoto(view.photo(p));
      // Crossed corners, on the way to somewhere else: simply share the distance.
      return _inPhoto(Offset.lerp(
        Offset.lerp(first.top, last.top, p.dx),
        Offset.lerp(first.bottom, last.bottom, p.dx),
        p.dy,
      )!);
    }

    return [
      first,
      for (final line in _places) SlotLine(place(line.top), place(line.bottom)),
      last,
    ];
  }
}

Offset _inPhoto(Offset p) => Offset(p.dx.clamp(0.0, 1.0), p.dy.clamp(0.0, 1.0));

/// How the camera sees the flat drawer: maps the unit square to the 4 corners
/// and back (a perspective transform).
class _View {
  final double a, b, c, d, e, f, g, h;
  const _View(this.a, this.b, this.c, this.d, this.e, this.f, this.g, this.h);

  /// Null when the corners are crossed, mirrored or on one line.
  static _View? of(List<SlotLine> lines) {
    final outline = [lines.first.top, lines.last.top, lines.last.bottom, lines.first.bottom];
    if (!_isClockwise(outline) || _area(outline) < 1e-4) return null;
    final [p0, p1, p2, p3] = outline;
    final d1 = p1 - p2, d2 = p3 - p2, s = p0 - p1 + p2 - p3;
    final den = d1.dx * d2.dy - d2.dx * d1.dy;
    final g = (s.dx * d2.dy - d2.dx * s.dy) / den;
    final h = (d1.dx * s.dy - s.dx * d1.dy) / den;
    return _View(
      p1.dx - p0.dx + g * p1.dx,
      p3.dx - p0.dx + h * p3.dx,
      p0.dx,
      p1.dy - p0.dy + g * p1.dy,
      p3.dy - p0.dy + h * p3.dy,
      p0.dy,
      g,
      h,
    );
  }

  Offset photo(Offset flat) {
    final w = g * flat.dx + h * flat.dy + 1;
    return Offset(
      (a * flat.dx + b * flat.dy + c) / w,
      (d * flat.dx + e * flat.dy + f) / w,
    );
  }

  Offset flat(Offset photo) {
    // Solve the two equations of [photo] for the flat point.
    final m00 = a - g * photo.dx, m01 = b - h * photo.dx, r0 = photo.dx - c;
    final m10 = d - g * photo.dy, m11 = e - h * photo.dy, r1 = photo.dy - f;
    final det = m00 * m11 - m01 * m10;
    if (det.abs() < 1e-12) return const Offset(0.5, 0.5);
    return Offset((r0 * m11 - m01 * r1) / det, (m00 * r1 - r0 * m10) / det);
  }
}

/// The rectangle of a photo of [photo] size, as large as fits in [box] with a
/// free edge of [margin], so the handles at its border can still be grabbed.
Rect fitPhoto(Size photo, Size box, double margin) {
  final room = Size(math.max(box.width - 2 * margin, 1), math.max(box.height - 2 * margin, 1));
  final scale = math.min(room.width / photo.width, room.height / photo.height);
  return Rect.fromCenter(
    center: box.center(Offset.zero),
    width: photo.width * scale,
    height: photo.height * scale,
  );
}
