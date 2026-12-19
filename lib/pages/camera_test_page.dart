import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';

/// One colour per slot: 1 red, 2 blue, 3 orange, 4 purple.
const slotColors = [
  Color(0xFFE53935),
  Color(0xFF1E88E5),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
];
const fullPillColor = Color(0xFF00C853);
const emptyPillColor = Color(0xFFFFFFFF);

Color slotColor(int slotNumber) => slotColors[(slotNumber - 1) % slotColors.length];

/// "Camera test": the bottle's newest photo with a square around each slot and
/// each pill the camera found, and the result for each slot. It looks for a new
/// photo every few seconds. Nothing here changes a dose.
class CameraTestPage extends StatefulWidget {
  final Device device;
  const CameraTestPage({super.key, required this.device});

  @override
  State<CameraTestPage> createState() => _CameraTestPageState();
}

class _CameraTestPageState extends State<CameraTestPage> {
  CameraTest? result;
  Object? error;
  bool loading = true;
  bool asking = false;
  Timer? timer;

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(const Duration(seconds: 5), (_) => load());
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  /// [fresh] also replaces the link of a photo we already show (it expires).
  Future<void> load({bool fresh = false}) async {
    if (asking) return;
    asking = true;
    try {
      final next = await session.api.cameraTest(widget.device.id);
      if (!mounted) return;
      setState(() {
        final shown = result?.photo;
        // Same photo: keep its link, so the picture does not load again and flicker.
        result = !fresh && shown != null && shown.snapshotId == next.photo?.snapshotId
            ? CameraTest(problem: next.problem, photo: shown)
            : next;
        error = null;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        loading = false;
      });
    } finally {
      asking = false;
    }
  }

  void openFullScreen(CameraTestPhoto photo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: const Text('Camera test'),
          ),
          body: InteractiveViewer(
            maxScale: 6,
            child: Center(child: CameraTestPicture(photo: photo)),
          ),
        ),
      ),
    );
  }

  Widget buildMessage(IconData icon, String text, (Color, Color) colors) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: colors.$1, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: colors.$2),
            const SizedBox(width: 10),
            Expanded(child: Text(text, style: const TextStyle(color: AppColors.dark))),
          ],
        ),
      );

  Widget buildHelp() => const CardBox(
        padding: EdgeInsets.all(14),
        margin: EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.touch_app_outlined, color: AppColors.primary),
            SizedBox(width: 12),
            Expanded(
              child: Text(
                'Hold the BOOT button on the bottle for 3 seconds. The new photo appears here in a '
                'few seconds. Test photos never change your doses.',
                style: TextStyle(color: AppColors.dark),
              ),
            ),
          ],
        ),
      );

  Widget buildLegend() {
    Widget item(Color color, String text) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 16,
              height: 16,
              decoration: BoxDecoration(
                color: const Color(0xFF5B6B7A),
                border: Border.all(color: color, width: 3),
              ),
            ),
            const SizedBox(width: 6),
            Text(text, style: const TextStyle(fontSize: 12, color: AppColors.dark)),
          ],
        );
    return Wrap(
      spacing: 16,
      runSpacing: 6,
      children: [item(fullPillColor, 'Pill'), item(emptyPillColor, 'Empty pocket')],
    );
  }

  Widget buildSlot(CameraTestSlot slot) {
    final r = slot.reading;
    final color = slotColor(r.slotNumber);
    final nothingFound = r.isReadable && r.pillsLeft == 0 && r.pocketsUsed == 0;
    final String text;
    if (!r.isReadable) {
      text = 'Can\'t read this slot: too dark or too bright';
    } else if (nothingFound) {
      text = slot.sure ? 'Empty slot' : 'Something is here, but no pills were found';
    } else {
      final pills = r.pillsLeft == 1 ? '1 pill' : '${r.pillsLeft} pills';
      text = '$pills, ${r.pocketsUsed} empty';
    }
    final percent = (r.confidence * 100).round();
    return Container(
      key: Key('camera-test-slot-${r.slotNumber}'),
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color, width: 2),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(6)),
            child: Text(
              '${r.slotNumber}',
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  slot.medicineName == null
                      ? 'Slot ${r.slotNumber}'
                      : 'Slot ${r.slotNumber} • ${slot.medicineName}',
                  style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                ),
                Text(
                  text,
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
                if (r.stripSide != StripSide.none)
                  Text(
                    stripSideLabel(r.stripSide),
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          InfoChip(
            icon: slot.sure ? Icons.check_circle_outline : Icons.help_outline,
            label: slot.sure ? '$percent% sure' : 'Not sure ($percent%)',
            colors: slot.sure ? CameraColors.verified : CameraColors.confirm,
          ),
        ],
      ),
    );
  }

  List<Widget> buildPhoto(CameraTestPhoto photo) {
    if (photo.width == 0) {
      return [
        buildMessage(Icons.broken_image_outlined, 'The server could not open the newest photo.',
            CameraColors.warning),
      ];
    }
    return [
      if (!photo.aligned)
        buildMessage(
          Icons.crop_free,
          'The camera found ${photo.markersFound} of the ${photo.markersTotal} corner markers, so it '
          'doesn\'t know where the drawer is. The slot squares below are only a guess: 4 equal '
          'parts of the photo.',
          CameraColors.confirm,
        ),
      InkWell(
        onTap: () => openFullScreen(photo),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: CameraTestPicture(photo: photo, onRetry: () => load(fresh: true)),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'Taken ${formatDayTime(photo.capturedAt)} • tap to zoom',
        style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
      ),
      const SizedBox(height: 8),
      buildLegend(),
      const SizedBox(height: 16),
      const Text(
        'Result',
        style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
      ),
      const SizedBox(height: 8),
      ...photo.slots.map(buildSlot),
      Text(
        'Counter: ${photo.modelVersion}',
        style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final problem = result?.problem;
    final photo = result?.photo;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: const Text('Camera test')),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : result == null && error != null
              ? ErrorRetry(error: error!, onRetry: () => load(fresh: true))
              : RefreshIndicator(
                  onRefresh: () => load(fresh: true),
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (error != null)
                        buildMessage(Icons.wifi_off, 'Can\'t look for new photos: $error',
                            CameraColors.warning),
                      if (problem != null)
                        buildMessage(Icons.no_photography_outlined, problem, CameraColors.warning),
                      buildHelp(),
                      if (photo == null)
                        buildMessage(Icons.hourglass_empty, 'Waiting for the first photo…',
                            CameraColors.bottle)
                      else
                        ...buildPhoto(photo),
                    ],
                  ),
                ),
    );
  }
}

/// The photo with the slot and pill squares drawn on top.
class CameraTestPicture extends StatelessWidget {
  final CameraTestPhoto photo;
  final VoidCallback? onRetry;
  const CameraTestPicture({super.key, required this.photo, this.onRetry});

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: photo.width / photo.height,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(
            color: const Color(0xFF26323D),
            child: Image.network(
              photo.url,
              fit: BoxFit.fill, // the box has the photo's own shape, so the squares fit exactly
              errorBuilder: (_, _, _) => Center(
                child: TextButton(
                  onPressed: onRetry,
                  child: const Text('Couldn\'t load the photo. Try again',
                      style: TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
          IgnorePointer(child: CustomPaint(painter: CameraTestPainter(photo.slots))),
        ],
      ),
    );
  }
}

class CameraTestPainter extends CustomPainter {
  final List<CameraTestSlot> slots;
  const CameraTestPainter(this.slots);

  @override
  void paint(Canvas canvas, Size size) {
    Path shape(List<Offset> outline) => Path()
      ..addPolygon([for (final p in outline) Offset(p.dx * size.width, p.dy * size.height)], true);
    final line = (size.width / 220).clamp(1.5, 4.0);

    void draw(List<Offset> outline, Color color, double width) {
      final path = shape(outline);
      // a dark edge below, so the square is visible on light pills and strips too
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width + 1.5
            ..color = Colors.black54);
      canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = width
            ..color = color);
    }

    for (final slot in slots) {
      for (final pill in slot.pills) {
        draw(pill.outline, pill.full ? fullPillColor : emptyPillColor, line);
      }
    }
    for (final slot in slots) {
      final color = slotColor(slot.reading.slotNumber);
      draw(slot.outline, color, line * 1.6);

      final label = TextPainter(
        text: TextSpan(
          text: ' Slot ${slot.reading.slotNumber} ',
          style: TextStyle(
            color: Colors.white,
            backgroundColor: color,
            fontWeight: FontWeight.bold,
            fontSize: (size.width / 30).clamp(10.0, 22.0),
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final corner = slot.outline.first;
      // keep the label inside the photo even when the slot starts at its edge
      final x = (corner.dx * size.width).clamp(0.0, size.width - label.width);
      final y = (corner.dy * size.height).clamp(0.0, size.height - label.height);
      label.paint(canvas, Offset(x, y));
    }
  }

  @override
  bool shouldRepaint(CameraTestPainter old) => old.slots != slots;
}
