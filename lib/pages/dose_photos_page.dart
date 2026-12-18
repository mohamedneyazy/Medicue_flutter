import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

/// The drawer photos behind one dose (GET /doses/{id}/photos), with what the
/// camera counted in each slot. Patient only.
///
/// Photo links expire after a few minutes, so the list is fetched each time
/// the page opens, and once more if an image fails to load (expired link).
class DosePhotosPage extends StatefulWidget {
  final Dose dose;
  const DosePhotosPage({super.key, required this.dose});

  @override
  State<DosePhotosPage> createState() => _DosePhotosPageState();
}

class _DosePhotosPageState extends State<DosePhotosPage> {
  List<DosePhoto> photos = [];
  bool loading = true;
  Object? error;

  /// One automatic refetch per page visit when an image fails (expired link).
  bool refetched = false;

  /// Bumped on every reload so failed images are retried with the new links.
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = photos.isEmpty;
      error = null;
    });
    try {
      final list = await session.api.getDosePhotos(widget.dose.id);
      if (!mounted) return;
      setState(() {
        photos = list;
        generation++;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        loading = false;
      });
    }
  }

  /// An image failed: its link has probably expired. Fetch fresh links once.
  void imageFailed() {
    if (refetched) return;
    refetched = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  Future<void> retry() async {
    refetched = false;
    await load();
  }

  void openFullScreen(DosePhoto photo) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(
            backgroundColor: Colors.black,
            foregroundColor: Colors.white,
            title: Text(formatDayTime(photo.capturedAt)),
          ),
          body: Center(
            child: InteractiveViewer(
              maxScale: 5,
              child: Image.network(
                photo.url,
                errorBuilder: (_, _, _) => Text(
                  tr('This photo link has expired. Go back and open it again.'),
                  style: TextStyle(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildImage(DosePhoto photo) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Container(
          color: AppColors.lightBlue,
          child: Image.network(
            photo.url,
            key: ValueKey('${photo.snapshotId}-$generation'),
            fit: BoxFit.cover,
            loadingBuilder: (context, child, progress) => progress == null
                ? child
                : const Center(child: CircularProgressIndicator(color: AppColors.primary)),
            errorBuilder: (context, _, _) {
              imageFailed();
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.broken_image_outlined, color: AppColors.textGrey, size: 36),
                    const SizedBox(height: 6),
                    Text(tr("Couldn't load this photo."),
                        style: TextStyle(color: AppColors.dark)),
                    TextButton(onPressed: retry, child: Text(tr('Try again'))),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget buildReading(PhotoReading r) {
    final isDoseSlot = r.slotNumber == widget.dose.slotNumber;
    final (icon, color) = !r.isReadable
        ? (Icons.visibility_off_outlined, CameraColors.warning.$2)
        : (r.stripSide == StripSide.back || r.stripSide == StripSide.mixed)
            ? (Icons.flip_outlined, CameraColors.bottle.$2)
            : (Icons.check_circle_outline, CameraColors.verified.$2);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              readingLabel(r),
              style: TextStyle(
                color: AppColors.dark,
                fontWeight: isDoseSlot ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildPhoto(DosePhoto photo) {
    final unreadable = photo.readings.any((r) => !r.isReadable || r.stripSide == StripSide.back);
    return CardBox(
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(onTap: () => openFullScreen(photo), child: buildImage(photo)),
          const SizedBox(height: 10),
          Text(
            tr('Taken {time}', {'time': formatDayTime(photo.capturedAt)}),
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
          ),
          const SizedBox(height: 6),
          if (photo.readings.isEmpty)
            Text(tr('No count for this photo yet.'), style: TextStyle(color: AppColors.textGrey))
          else
            ...photo.readings.map(buildReading),
          if (unreadable) ...[
            const SizedBox(height: 8),
            Text(
              tr('Tip: turn the strip bubbles up, then close the drawer.'),
              style: TextStyle(fontSize: 12, color: AppColors.textGrey),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final dose = widget.dose;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(tr('Dose photo'))),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : error != null && photos.isEmpty
              ? ErrorRetry(error: error!, onRetry: retry)
              : RefreshIndicator(
                  onRefresh: retry,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        dose.medicineName,
                        style: const TextStyle(
                            fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        tr('Slot {slot} • {time}', {'slot': dose.slotNumber, 'time': formatDayTime(dose.scheduledAt)}),
                        style: const TextStyle(color: AppColors.textGrey),
                      ),
                      const SizedBox(height: 8),
                      if (DoseVerificationBadge.showsFor(dose))
                        Align(alignment: Alignment.centerLeft, child: DoseVerificationBadge(dose)),
                      const SizedBox(height: 16),
                      if (photos.isEmpty)
                        CardBox(
                          padding: EdgeInsets.all(18),
                          child: Row(
                            children: [
                              Icon(Icons.no_photography_outlined, color: AppColors.textGrey),
                              SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  tr('No photo for this dose. Photos are kept for 7 days, and only '
                                  'when the camera is on.'),
                                  style: TextStyle(color: AppColors.dark),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ...photos.map(buildPhoto),
                      if (photos.isNotEmpty)
                        Text(
                          tr('Only you can see these photos. They are deleted after 7 days.'),
                          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                    ],
                  ),
                ),
    );
  }
}
