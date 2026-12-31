import 'dart:async';

import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/app_prefs.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import 'slot_positions_page.dart';

export '../widgets/camera_widgets.dart' show slotColor, slotColors;

const fullPillColor = Color(0xFF00C853);
const emptyPillColor = Color(0xFFFFFFFF);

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

  /// [load] with fresh was called while a request was already running.
  bool askAgain = false;
  Timer? timer;

  /// The server allows 10 camera tests a minute; this leaves some for "Try again".
  static const refreshEvery = Duration(seconds: 8);

  @override
  void initState() {
    super.initState();
    load();
    timer = Timer.periodic(refreshEvery, (_) {
      // Not while another page, such as "Set slot positions", is on top.
      if (ModalRoute.of(context)?.isCurrent ?? true) load();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  /// [fresh] also replaces the link of a photo we already show (it expires).
  Future<void> load({bool fresh = false}) async {
    if (asking) {
      askAgain = askAgain || fresh;
      return;
    }
    asking = true;
    try {
      final next = await session.api.cameraTest(widget.device.id);
      if (!mounted) return;
      setState(() {
        final shown = result?.photo;
        // Same photo: keep its link, so the picture does not load again and flicker.
        result = !fresh && shown != null && shown.snapshotId == next.photo?.snapshotId
            ? CameraTest(problem: next.problem, photo: next.photo!.withUrl(shown.url))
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
      if (askAgain && mounted) {
        askAgain = false;
        unawaited(load(fresh: true));
      }
    }
  }

  Future<void> setSlotPositions(CameraTestPhoto photo) async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SlotPositionsPage(device: widget.device, photo: photo)),
    );
    if (!mounted || saved != true) return;
    showInfo(context, tr('Slot positions saved.'));
    await load(fresh: true);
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
            title: Text(tr('Camera test')),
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

  /// The printed drawer has no corner markers, so its owner shows where the slots are.
  Widget buildSetPositions(CameraTestPhoto photo) {
    final (title, text) = photo.cameraMoved
        ? (
            tr('The camera moved'),
            tr('The drawer is not where it was when you set the slot positions. Set them again, '
                'so the camera counts the right slot.'),
          )
        : photo.slotEdges != null
            ? (
                tr('The slot positions don\'t fit any more'),
                tr('Set them again, so the camera counts the right slot.'),
              )
            : (
                tr('Show the camera where the slots are'),
                tr('Do this once: mark the walls between the slots on the photo. Until then the '
                    'camera can\'t count your pills, and the squares below are only a guess.'),
              );
    return Container(
      key: const Key('set-slot-positions-card'),
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: CameraColors.confirm.$1,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: CameraColors.confirm.$2.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(photo.cameraMoved ? Icons.warning_amber_rounded : Icons.grid_on_rounded,
                  color: CameraColors.confirm.$2),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(text, style: const TextStyle(color: AppColors.dark, height: 1.4)),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => setSlotPositions(photo),
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
            icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
            label: Text(tr('Set slot positions')),
          ),
        ],
      ),
    );
  }

  Widget buildHelp() => CardBox(
        padding: const EdgeInsets.all(14),
        margin: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.touch_app_outlined, color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                tr('Hold the BOOT button on the bottle for 3 seconds. The new photo appears here in a '
                    'few seconds. Test photos never change your doses.'),
                style: const TextStyle(color: AppColors.dark),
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
      children: [item(fullPillColor, tr('Pill')), item(emptyPillColor, tr('Empty pocket'))],
    );
  }

  Widget buildSlot(CameraTestSlot slot) {
    final r = slot.reading;
    final color = slotColor(r.slotNumber);
    final nothingFound = r.isReadable && r.pillsLeft == 0 && r.pocketsUsed == 0;
    final String text;
    if (!r.isReadable) {
      text = tr('Can\'t read this slot: too dark or too bright');
    } else if (nothingFound) {
      text = slot.sure ? tr('Empty slot') : tr('Something is here, but no pills were found');
    } else {
      text = tr('{pills}, {n} empty', {
        'pills': trCount(r.pillsLeft ?? 0, '{n} pill', '{n} pills'),
        'n': r.pocketsUsed,
      });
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
                  [
                    tr('Slot {slot}', {'slot': r.slotNumber}),
                    if (slot.medicineName != null) slot.medicineName,
                  ].join(' • '),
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
            label: slot.sure
                ? tr('{percent}% sure', {'percent': percent})
                : tr('Not sure ({percent}%)', {'percent': percent}),
            colors: slot.sure ? CameraColors.verified : CameraColors.confirm,
          ),
        ],
      ),
    );
  }

  List<Widget> buildPhoto(CameraTestPhoto photo) {
    final ownerSetsSlots = photo.markersTotal == 0 || photo.cameraMoved;
    if (photo.width == 0) {
      return [
        buildMessage(Icons.broken_image_outlined, tr('The server could not open the newest photo.'),
            CameraColors.warning),
      ];
    }
    return [
      if (!photo.aligned && ownerSetsSlots)
        buildSetPositions(photo)
      else if (!photo.aligned)
        buildMessage(
          Icons.crop_free,
          tr(
            'The camera found {found} of the {total} corner markers, so it doesn\'t know where the '
            'drawer is. The slot squares below are only a guess: 4 equal parts of the photo.',
            {'found': photo.markersFound, 'total': photo.markersTotal},
          ),
          CameraColors.confirm,
        ),
      Semantics(
        button: true,
        label: tr('Photo of the drawer. Tap to zoom.'),
        child: InkWell(
          onTap: () => openFullScreen(photo),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: CameraTestPicture(photo: photo, onRetry: () => load(fresh: true)),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        tr('Taken {time} • tap to zoom', {'time': formatDayTime(photo.capturedAt)}),
        style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
      ),
      const SizedBox(height: 8),
      buildLegend(),
      if (photo.aligned && ownerSetsSlots) ...[
        const SizedBox(height: 14),
        OutlinedButton.icon(
          onPressed: () => setSlotPositions(photo),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: const Icon(Icons.edit_location_alt_outlined, size: 20),
          label: Text(tr('Change slot positions')),
        ),
      ],
      const SizedBox(height: 16),
      Text(
        tr('Result'),
        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
      ),
      const SizedBox(height: 8),
      ...photo.slots.map(buildSlot),
      Text(
        tr('Counter: {version}', {'version': photo.modelVersion}),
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
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(tr('Camera test'))),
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
                        buildMessage(
                            Icons.wifi_off,
                            tr('Can\'t look for new photos: {reason}', {'reason': errorText(error!)}),
                            CameraColors.warning),
                      if (problem != null)
                        buildMessage(
                            Icons.no_photography_outlined, tr(problem), CameraColors.warning),
                      buildHelp(),
                      if (photo == null)
                        buildMessage(Icons.hourglass_empty, tr('Waiting for the first photo…'),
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
                  child: Text(tr('Couldn\'t load the photo. Try again'),
                      style: const TextStyle(color: Colors.white)),
                ),
              ),
            ),
          ),
          IgnorePointer(child: CustomPaint(
              painter: CameraTestPainter(photo.slots, DefaultTextStyle.of(context).style))),
        ],
      ),
    );
  }
}

class CameraTestPainter extends CustomPainter {
  final List<CameraTestSlot> slots;
  final TextStyle textStyle;
  const CameraTestPainter(this.slots, this.textStyle);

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
          text: ' ${tr('Slot {slot}', {'slot': slot.reading.slotNumber})} ',
          style: textStyle.copyWith(
            color: Colors.white,
            backgroundColor: color,
            fontWeight: FontWeight.bold,
            fontSize: (size.width / 30).clamp(10.0, 22.0),
          ),
        ),
        textDirection: appPrefs.isArabic ? TextDirection.rtl : TextDirection.ltr,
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
