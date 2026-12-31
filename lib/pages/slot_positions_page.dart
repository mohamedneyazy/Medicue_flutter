import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../api/api_client.dart';
import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import '../services/slot_geometry.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';

/// One end of one line.
typedef _Handle = ({int line, bool top});

/// "Set slot positions": the owner puts 5 lines on the walls of the printed
/// drawer in a test photo, because that drawer has no corner markers. First the
/// 4 corners, then each end. The lines belong on the upper edge of the walls:
/// only there do they separate the slots at every depth.
///
/// Closes with true when the positions were saved.
class SlotPositionsPage extends StatefulWidget {
  final Device device;
  final CameraTestPhoto photo;

  /// How to load a photo; tests give a picture of their own.
  final ImageProvider Function(CameraTestPhoto photo)? picture;

  const SlotPositionsPage({super.key, required this.device, required this.photo, this.picture});

  @override
  State<SlotPositionsPage> createState() => _SlotPositionsPageState();
}

class _SlotPositionsPageState extends State<SlotPositionsPage> {
  /// Free edge around the photo, so a handle at its border can be grabbed.
  static const _margin = 26.0;
  static const _touchSize = 56.0;
  static const _maxZoom = 8.0;

  late CameraTestPhoto photo = widget.photo;

  /// The decoded picture. The page keeps its own copy: the test page goes on to
  /// newer photos, and the link of this one works for a few minutes only.
  ui.Image? picture;
  bool pictureFailed = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  late List<SlotLine> lines = _startLines();
  late InnerLines inner = InnerLines.of(lines);

  /// Step 1 moves the 4 corners, step 2 each end of each line.
  int step = 1;
  bool changed = false;
  bool saving = false;
  String? error;

  /// The marked photo was deleted on the server: offer the newest one.
  bool photoGone = false;

  final TransformationController view = TransformationController();
  Size _box = Size.zero;

  /// The spot of the photo to put back in the middle after the box changed its size.
  Offset? _keepInMiddle;

  _Handle? dragging;
  Offset _dragPoint = Offset.zero;

  @override
  void initState() {
    super.initState();
    _loadPicture();
  }

  @override
  void dispose() {
    _stopLoading();
    picture?.dispose();
    view.dispose();
    super.dispose();
  }

  List<SlotLine> _startLines() {
    final saved = widget.photo.slotEdges;
    return saved != null && saved.length == slotCount + 1 ? List.of(saved) : evenSlotLines();
  }

  // ------------------------------------------------------------- the photo

  void _loadPicture() {
    _stopLoading();
    final provider = widget.picture?.call(photo) ?? NetworkImage(photo.url);
    final stream = provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener(
      (info, _) {
        final copy = info.image.clone();
        info.dispose();
        if (!mounted) return copy.dispose();
        setState(() {
          picture?.dispose();
          picture = copy;
          pictureFailed = false;
        });
      },
      onError: (_, _) {
        if (mounted) setState(() => pictureFailed = true);
      },
    );
    _stream = stream;
    _listener = listener;
    stream.addListener(listener);
  }

  void _stopLoading() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  /// Asks for the bottle's newest photo, with a link that works again. The lines stay.
  Future<void> loadNewestPhoto() async {
    setState(() {
      error = null;
      photoGone = false;
      pictureFailed = false;
      picture?.dispose();
      picture = null;
    });
    try {
      final next = (await session.api.cameraTest(widget.device.id)).photo;
      if (!mounted) return;
      if (next == null || next.width == 0) {
        setState(() {
          pictureFailed = true;
          error = tr('There is no photo to mark. Take a new one with the BOOT button.');
        });
        return;
      }
      photo = next;
      _loadPicture();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        pictureFailed = true;
        error = errorText(e);
      });
    }
  }

  // ------------------------------------------------------------- the lines

  List<_Handle> get handles => [
        for (var i = 0; i < lines.length; i++)
          if (step == 2 || i == 0 || i == lines.length - 1) ...[
            (line: i, top: true),
            (line: i, top: false),
          ],
      ];

  Offset pointOf(_Handle handle) =>
      handle.top ? lines[handle.line].top : lines[handle.line].bottom;

  void _moveTo(_Handle handle, Offset point) {
    if (saving) return;
    final p = Offset(point.dx.clamp(0.0, 1.0), point.dy.clamp(0.0, 1.0));
    final old = lines[handle.line];
    final next = List.of(lines);
    next[handle.line] = handle.top ? SlotLine(p, old.bottom) : SlotLine(old.top, p);
    setState(() {
      lines = step == 1 ? inner.between(next.first, next.last) : next;
      changed = true;
      error = null;
    });
  }

  void swap() => setState(() {
        lines = swapSides(lines);
        inner = InnerLines.of(lines);
        changed = true;
        error = null;
      });

  void startAgain() => setState(() {
        lines = evenSlotLines();
        inner = InnerLines.even();
        step = 1;
        changed = true;
        error = null;
        view.value = Matrix4.identity();
      });

  void goToStep(int next) => setState(() {
        step = next;
        // Keep what step 2 changed when the corners move again.
        inner = InnerLines.of(lines);
        error = null;
      });

  Future<void> save() async {
    if (!slotLinesFit(lines)) {
      setState(() => error = tr('The lines cross or are too close together. Every line must be on '
          'its own wall, in the order 1, 2, 3, 4.'));
      return;
    }
    setState(() {
      saving = true;
      error = null;
      photoGone = false;
    });
    try {
      await session.api.setSlotPositions(widget.device.id, photo.snapshotId, lines);
      if (!mounted) return;
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        saving = false;
        photoGone = e is ApiException && e.code == 'PHOTO_NOT_FOUND';
        error = photoGone
            ? tr('This photo was deleted. Your lines are kept: check them on the newest photo.')
            : errorText(e);
      });
    }
  }

  Future<void> cancel() async {
    if (saving) return;
    if (changed) {
      final leave = await confirmAction(
        context,
        title: tr('Leave without saving?'),
        message: tr('The lines you moved are not saved yet.'),
        action: tr('Leave'),
      );
      if (!leave || !mounted) return;
    }
    Navigator.pop(context, false);
  }

  // -------------------------------------------------------- zoom and touch

  Rect get _photoBox =>
      fitPhoto(Size(photo.width.toDouble(), photo.height.toDouble()), _box, _margin);

  double get zoom => view.value.getMaxScaleOnAxis();

  /// From a point of the photo (0..1) to the screen, and back.
  Offset _toScreen(Offset p) {
    final r = _photoBox;
    return MatrixUtils.transformPoint(
        view.value, Offset(r.left + p.dx * r.width, r.top + p.dy * r.height));
  }

  Offset _toPhoto(Offset screen) {
    final r = _photoBox;
    final p = view.toScene(screen);
    return Offset((p.dx - r.left) / r.width, (p.dy - r.top) / r.height);
  }

  void zoomBy(double factor) => _show(
      view.toScene(_box.center(Offset.zero)), (zoom * factor).clamp(1.0, _maxZoom));

  /// Puts a point of the unzoomed box in the middle, but never shows anything outside the picture.
  void _show(Offset point, double zoom) {
    double shift(double point, double side) =>
        (side / 2 - point * zoom).clamp(side - side * zoom, 0.0);
    view.value = Matrix4.diagonal3Values(zoom, zoom, 1)
      ..setTranslationRaw(shift(point.dx, _box.width), shift(point.dy, _box.height), 0);
  }

  /// Takes the new size of the box, after turning the phone for example. The zoom and shift belong to
  /// the old size: without this the photo could end up out of sight.
  void _resize(Size size) {
    if (size == _box) return;
    if (!_box.isEmpty && zoom > 1 && _keepInMiddle == null) {
      _keepInMiddle = _toPhoto(_box.center(Offset.zero));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final spot = _keepInMiddle!;
        _keepInMiddle = null;
        if (!mounted) return;
        final r = _photoBox;
        _show(Offset(r.left + spot.dx * r.width, r.top + spot.dy * r.height), zoom);
        final handle = dragging;
        if (handle != null) _dragPoint = _toScreen(pointOf(handle));
      });
    }
    _box = size;
  }

  void _startDrag(Offset finger) {
    // The touch areas of two close handles overlap: take the nearest one.
    final nearest = handles.reduce((a, b) =>
        (_toScreen(pointOf(a)) - finger).distance <= (_toScreen(pointOf(b)) - finger).distance
            ? a
            : b);
    _dragPoint = _toScreen(pointOf(nearest));
    setState(() => dragging = nearest);
  }

  void _drag(Offset delta) {
    final handle = dragging;
    if (handle == null) return;
    // The handle moves as far as the finger does, so it needs no exact touch.
    _dragPoint += delta;
    _moveTo(handle, _toPhoto(_dragPoint));
  }

  void _endDrag() => setState(() => dragging = null);

  // -------------------------------------------------------------- building

  String _handleLabel(_Handle handle) => tr(
        handle.top ? 'Line {n} of {total}, top end' : 'Line {n} of {total}, bottom end',
        {'n': handle.line + 1, 'total': lines.length},
      );

  Widget _buildHandle(_Handle handle) {
    final at = _toScreen(pointOf(handle));
    final corner = at - const Offset(_touchSize / 2, _touchSize / 2);
    // For screen readers: small steps without dragging.
    void nudge(double x, double y) => _moveTo(handle, pointOf(handle) + Offset(x, y) / zoom);
    return Positioned(
      key: ValueKey('slot-handle-${handle.line}-${handle.top ? 'top' : 'bottom'}'),
      left: corner.dx,
      top: corner.dy,
      width: _touchSize,
      height: _touchSize,
      child: Semantics(
        container: true,
        label: _handleLabel(handle),
        customSemanticsActions: {
          CustomSemanticsAction(label: tr('Move left')): () => nudge(-0.01, 0),
          CustomSemanticsAction(label: tr('Move right')): () => nudge(0.01, 0),
          CustomSemanticsAction(label: tr('Move up')): () => nudge(0, -0.01),
          CustomSemanticsAction(label: tr('Move down')): () => nudge(0, 0.01),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          // Otherwise a screen reader's scroll drags the line a long way. It has the steps above.
          excludeFromSemantics: true,
          onPanStart: (d) => _startDrag(corner + d.localPosition),
          onPanUpdate: (d) => _drag(d.delta),
          onPanEnd: (_) => _endDrag(),
          onPanCancel: _endDrag,
          child: CustomPaint(painter: _HandlePainter(active: dragging == handle)),
        ),
      ),
    );
  }

  Widget _buildPhoto() {
    final image = picture;
    if (image == null) {
      return Center(
        child: pictureFailed
            ? Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tr('Couldn\'t load the photo.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white),
                    ),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      onPressed: loadNewestPhoto,
                      icon: const Icon(Icons.refresh_rounded, size: 18),
                      label: Text(tr('Try again')),
                    ),
                  ],
                ),
              )
            : const CircularProgressIndicator(color: Colors.white),
      );
    }
    // Left and right of the photo never change with the language.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _resize(constraints.biggest);
          final box = _photoBox;
          return AnimatedBuilder(
            animation: view,
            builder: (context, _) {
              final active = dragging;
              return Stack(
                fit: StackFit.expand,
                children: [
                  InteractiveViewer(
                    transformationController: view,
                    maxScale: _maxZoom,
                    child: Stack(
                      children: [
                        Positioned.fromRect(
                          rect: box,
                          child: Semantics(
                            image: true,
                            label: tr('Photo of the drawer'),
                            child: RawImage(
                                image: image, fit: BoxFit.fill, filterQuality: FilterQuality.medium),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _LinesPainter([
                        for (final line in lines)
                          SlotLine(_toScreen(line.top), _toScreen(line.bottom)),
                      ], DefaultTextStyle.of(context).style),
                    ),
                  ),
                  for (final handle in handles) _buildHandle(handle),
                  if (active != null) _buildMagnifier(image, active, box),
                ],
              );
            },
          );
        },
      ),
    );
  }

  /// The spot under the finger, large, in the corner away from it.
  Widget _buildMagnifier(ui.Image image, _Handle handle, Rect box) {
    final side = math.min(132.0, math.min(_box.width, _box.height) * 0.5);
    final finger = _toScreen(pointOf(handle));
    return Positioned(
      key: const Key('magnifier'),
      top: 8,
      left: finger.dx > _box.width / 2 ? 8 : null,
      right: finger.dx > _box.width / 2 ? null : 8,
      width: side,
      height: side,
      child: IgnorePointer(
        child: ExcludeSemantics(
          child: CustomPaint(
            painter: _MagnifierPainter(
              image: image,
              point: pointOf(handle),
              lines: lines,
              photoOnScreen: box.size * zoom,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildInstructions() {
    final (title, text) = step == 1
        ? (
            tr('Step 1 of 2: the corners'),
            tr('Drag the 4 circles to the corners of the drawer, on the upper edge of its walls. '
                'Number 1 must be on slot 1 of your bottle. If not, tap "Swap sides".'),
          )
        : (
            tr('Step 2 of 2: the walls'),
            tr('Zoom in. Drag each circle until every line is on the upper edge of a wall between '
                'two slots.'),
          );
    final problem = error;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (problem != null)
          Semantics(
            liveRegion: true,
            child: Container(
              key: const Key('slot-positions-error'),
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: CameraColors.danger.$1,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline_rounded, size: 20, color: CameraColors.danger.$2),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(problem, style: const TextStyle(color: AppColors.dark)),
                      ),
                    ],
                  ),
                  if (photoGone)
                    TextButton.icon(
                      onPressed: loadNewestPhoto,
                      style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                      icon: const Icon(Icons.photo_camera_outlined, size: 18),
                      label: Text(tr('Show the newest photo')),
                    ),
                ],
              ),
            ),
          ),
        Text(
          title,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
        ),
        const SizedBox(height: 4),
        Text(text, style: const TextStyle(color: AppColors.dark, height: 1.35)),
      ],
    );
  }

  Widget _buildZoomBar() {
    Widget button(IconData icon, String label, VoidCallback? onPressed) => IconButton(
          tooltip: label,
          onPressed: onPressed,
          color: Colors.white,
          disabledColor: Colors.white38,
          constraints: const BoxConstraints(minWidth: 56, minHeight: 48),
          icon: Icon(icon, size: 28),
        );
    return AnimatedBuilder(
      animation: view,
      builder: (context, _) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          button(Icons.zoom_out_rounded, tr('Zoom out'), zoom > 1.01 ? () => zoomBy(1 / 1.6) : null),
          const SizedBox(width: 24),
          button(Icons.zoom_in_rounded, tr('Zoom in'),
              zoom < _maxZoom - 0.01 ? () => zoomBy(1.6) : null),
        ],
      ),
    );
  }

  Widget _buildButtons() {
    const size = Size(48, 50);
    const padding = EdgeInsets.symmetric(horizontal: 10, vertical: 8);
    Widget row(Widget first, Widget second) => IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: first),
              const SizedBox(width: 10),
              Expanded(child: second),
            ],
          ),
        );
    Widget label(String text) => Text(tr(text), textAlign: TextAlign.center);
    final outlined = OutlinedButton.styleFrom(
      minimumSize: size,
      padding: padding,
      backgroundColor: Colors.white,
    );
    final filled = FilledButton.styleFrom(minimumSize: size, padding: padding);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        row(
          OutlinedButton(
            onPressed: saving ? null : swap,
            style: outlined,
            child: label('Swap sides'),
          ),
          OutlinedButton(
            onPressed: saving ? null : startAgain,
            style: outlined,
            child: label('Start again'),
          ),
        ),
        const SizedBox(height: 8),
        if (step == 1)
          row(
            OutlinedButton(onPressed: cancel, style: outlined, child: label('Cancel')),
            FilledButton(
              onPressed: picture == null ? null : () => goToStep(2),
              style: filled,
              child: label('Next'),
            ),
          )
        else
          row(
            OutlinedButton(
              onPressed: saving ? null : () => goToStep(1),
              style: outlined,
              child: label('Back'),
            ),
            FilledButton(
              onPressed: picture == null || saving ? null : save,
              style: filled,
              child: saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : label('Save'),
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) cancel();
      },
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          leading: IconButton(
            tooltip: tr('Cancel'),
            onPressed: saving ? null : cancel,
            icon: const Icon(Icons.close_rounded),
          ),
          title: Text(tr('Set slot positions')),
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final wide = constraints.maxWidth > constraints.maxHeight;
              final photoArea = ColoredBox(
                color: const Color(0xFF26323D),
                child: Column(
                  children: [
                    Expanded(child: ClipRect(child: _buildPhoto())),
                    _buildZoomBar(),
                  ],
                ),
              );
              const around = EdgeInsets.fromLTRB(16, 8, 16, 12);
              if (wide) {
                return Row(
                  children: [
                    Expanded(flex: 3, child: photoArea),
                    Expanded(
                      flex: 2,
                      child: Column(
                        children: [
                          Expanded(
                            child: SingleChildScrollView(
                                padding: around, child: _buildInstructions()),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                            child: _buildButtons(),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              }
              return Column(
                children: [
                  // Large text scrolls here, so the photo always keeps its room.
                  ConstrainedBox(
                    constraints: BoxConstraints(maxHeight: constraints.maxHeight * 0.3),
                    child: SingleChildScrollView(padding: around, child: _buildInstructions()),
                  ),
                  Expanded(child: photoArea),
                  Padding(padding: const EdgeInsets.fromLTRB(16, 10, 16, 12), child: _buildButtons()),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// A line that can be seen on white plastic and on dark liners.
void _strokeBoth(Canvas canvas, Offset a, Offset b, double width) {
  canvas.drawLine(
      a,
      b,
      Paint()
        ..color = Colors.black87
        ..strokeWidth = width + 2
        ..strokeCap = StrokeCap.round);
  canvas.drawLine(
      a,
      b,
      Paint()
        ..color = Colors.white
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round);
}

/// The 5 lines, a light colour on each slot and its number. Points are on the screen.
class _LinesPainter extends CustomPainter {
  final List<SlotLine> lines;
  final TextStyle textStyle;
  const _LinesPainter(this.lines, this.textStyle);

  @override
  void paint(Canvas canvas, Size size) {
    for (var n = 1; n < lines.length; n++) {
      final outline = slotOutline(lines, n);
      canvas.drawPath(
          Path()..addPolygon(outline, true), Paint()..color = slotColor(n).withValues(alpha: 0.22));
    }
    for (final line in lines) {
      _strokeBoth(canvas, line.top, line.bottom, 2);
    }
    for (var n = 1; n < lines.length; n++) {
      final outline = slotOutline(lines, n);
      final middle = outline.reduce((a, b) => a + b) / 4;
      canvas.drawCircle(middle, 17, Paint()..color = Colors.white);
      canvas.drawCircle(middle, 15, Paint()..color = slotColor(n));
      final text = TextPainter(
        text: TextSpan(
          text: '$n',
          style: textStyle.copyWith(
              color: Colors.white, fontSize: 18, height: 1.2, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, middle - text.size.center(Offset.zero));
    }
  }

  @override
  bool shouldRepaint(_LinesPainter old) => true;
}

/// A ring: its open middle shows the spot it marks.
class _HandlePainter extends CustomPainter {
  final bool active;
  const _HandlePainter({required this.active});

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final radius = active ? 17.0 : 14.0;
    Paint ring(Color color, double width) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = color;
    canvas.drawCircle(middle, radius, ring(Colors.black87, 7));
    canvas.drawCircle(middle, radius, ring(active ? AppColors.primary : Colors.white, 4));
  }

  @override
  bool shouldRepaint(_HandlePainter old) => old.active != active;
}

class _MagnifierPainter extends CustomPainter {
  final ui.Image image;
  final Offset point;
  final List<SlotLine> lines;

  /// How large the whole photo is on the screen now.
  final Size photoOnScreen;

  const _MagnifierPainter({
    required this.image,
    required this.point,
    required this.lines,
    required this.photoOnScreen,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final middle = size.center(Offset.zero);
    final circle = Rect.fromCircle(center: middle, radius: size.width / 2);
    final large = photoOnScreen * 2.5;
    Offset place(Offset p) =>
        middle + Offset((p.dx - point.dx) * large.width, (p.dy - point.dy) * large.height);

    canvas.save();
    canvas.clipPath(Path()..addOval(circle));
    canvas.drawRect(circle, Paint()..color = const Color(0xFF26323D));
    canvas.drawImageRect(
      image,
      Offset.zero & Size(image.width.toDouble(), image.height.toDouble()),
      Rect.fromPoints(place(Offset.zero), place(const Offset(1, 1))),
      Paint()..filterQuality = FilterQuality.medium,
    );
    for (final line in lines) {
      _strokeBoth(canvas, place(line.top), place(line.bottom), 1.5);
    }
    canvas.restore();

    final cross = Paint()
      ..color = AppColors.primary
      ..strokeWidth = 2;
    canvas.drawLine(middle - const Offset(12, 0), middle + const Offset(12, 0), cross);
    canvas.drawLine(middle - const Offset(0, 12), middle + const Offset(0, 12), cross);
    canvas.drawCircle(
        middle,
        size.width / 2 - 2,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4
          ..color = Colors.white);
  }

  @override
  bool shouldRepaint(_MagnifierPainter old) => true;
}
