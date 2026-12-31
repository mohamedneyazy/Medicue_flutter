import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/app_prefs.dart';
import 'common_widgets.dart';
import '../l10n/tr.dart';

/// What to tell the user about [error]: the backend's own message (it is written
/// for users), or the app's for errors whose message has no fixed text.
String errorText(Object error) {
  if (error is! ApiException) return tr('Something went wrong. Try again.');
  return switch (error.code) {
    'RATE_LIMITED' => tr('Too many attempts. Wait a minute and try again.'),
    // the client replaces the text of every 5xx answer with a general one
    'VISION_NOT_READY' => tr('The camera test isn\'t available right now. Try again later.'),
    'STORAGE_UNAVAILABLE' => tr('Photo storage is unavailable. Try again later.'),
    _ => tr(error.message),
  };
}

void showError(BuildContext context, Object error) {
  if (!context.mounted) return;
  _snack(context, errorText(error), Icons.error_outline_rounded, Colors.red.shade700);
}

void showInfo(BuildContext context, String message) {
  if (!context.mounted) return;
  _snack(context, message, Icons.check_circle_outline_rounded, AppColors.dark);
}

void _snack(BuildContext context, String message, IconData icon, Color color) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        backgroundColor: color,
        content: Row(
          children: [
            Icon(icon, color: Colors.white, size: 20),
            const SizedBox(width: 10),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
}

/// "Today", "Yesterday", or e.g. "Mon 8 Dec" for a local day.
String dayLabel(DateTime day) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final d = DateTime(day.year, day.month, day.day);
  final diff = today.difference(d).inDays;
  if (diff == 0) return tr('Today');
  if (diff == 1) return tr('Yesterday');
  if (diff == -1) return tr('Tomorrow');
  return dateFormat(d.year == today.year ? 'EEE d MMM' : 'd MMM yyyy').format(d);
}

/// A date format in the app's language, always with Western digits (as in
/// "500 mg" and the times the user typed).
DateFormat dateFormat(String pattern) => DateFormat(pattern)..useNativeDigits = false;

String formatDate(DateTime day) => dateFormat('d MMM yyyy').format(day);

/// Local midnight of [d].
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// [n] calendar days before [d], at local midnight.
///
/// Not `subtract(Duration(days: n))`: a Duration is an exact number of hours, so
/// across a daylight-saving change it lands at 23:00 or 01:00 instead of
/// midnight. Day totals are keyed by midnight, so such a day is never found —
/// which is how a streak used to stop and a day of the week strip go blank for
/// a few days after each clock change.
DateTime daysBack(DateTime d, int n) => DateTime(d.year, d.month, d.day - n);

/// Whole days from [start] to [end], both counted, safe across a clock change.
int calendarDays(DateTime start, DateTime end) =>
    (dateOnly(end).difference(dateOnly(start)).inHours / 24).round() + 1;

/// Shown wherever the app shows information about a medicine.
const medicalDisclaimer =
    'General information only, not medical advice. Always follow your doctor\'s or '
    'pharmacist\'s instructions and the leaflet in the pack.';

/// Short weekday names, Monday first.
List<String> get weekdayNames => [
  for (final d in ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun']) tr(d),
];

/// One-letter weekday marks, Monday first (Arabic uses its usual letters).
List<String> get weekdayInitials => appPrefs.isArabic
    ? const ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح']
    : const ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

/// "HH:MM" (24 h) as the phone shows times, e.g. "8:00 AM".
String formatHhMm(String hhmm) {
  final parts = hhmm.split(':');
  if (parts.length < 2) return hhmm;
  final t = DateTime(2000, 1, 1, int.tryParse(parts[0]) ?? 0, int.tryParse(parts[1]) ?? 0);
  return dateFormat('h:mm a').format(t);
}

/// How often a schedule repeats, e.g. "Every day", "Every 3 days",
/// "Mon, Wed, Fri".
String repeatLabel(Schedule s) {
  final allDays = s.daysOfWeek.length == 7;
  final days =
      allDays ? null : (s.daysOfWeek.toList()..sort()).map((d) => weekdayNames[d - 1]).join(', ');
  final every = switch (s.everyNDays) {
    1 => null,
    2 => tr('Every other day'),
    final n => tr('Every {n} days', {'n': n}),
  };
  final separator = appPrefs.isArabic ? '، ' : ', ';
  final dayList = days?.replaceAll(', ', separator);
  if (dayList == null) return every ?? tr('Every day');
  return every == null ? dayList : '$every • $dayList';
}

/// "Ongoing since 1 Dec 2026" or "1 Dec 2026 → 14 Dec 2026".
String courseLabel(Schedule s) {
  final start = s.startDate;
  final end = s.endDate;
  if (start == null) {
    return end == null ? tr('Ongoing') : tr('Until {date}', {'date': formatDate(end)});
  }
  if (end == null) return tr('Ongoing since {date}', {'date': formatDate(start)});
  return '${formatDate(start)} ${appPrefs.isArabic ? '←' : '→'} ${formatDate(end)}';
}

String formatTime(DateTime utc) => dateFormat('h:mm a').format(utc.toLocal());

String formatDayTime(DateTime utc) => dateFormat('EEE d MMM • h:mm a').format(utc.toLocal());

String statusLabel(String status) => switch (status) {
  DoseStatus.taken => tr('Taken'),
  DoseStatus.late => tr('Taken late'),
  DoseStatus.missed => tr('Missed'),
  DoseStatus.skipped => tr('Skipped'),
  _ => tr('Pending'),
};

/// Badge colors for a dose status: (background, text).
(Color, Color) statusColors(String status) => switch (status) {
  DoseStatus.taken => (const Color(0xFFE5F7EF), const Color(0xFF239B68)),
  DoseStatus.late => (const Color(0xFFEAF3FF), const Color(0xFF2F6FD0)),
  DoseStatus.missed => (const Color(0xFFFDECEC), const Color(0xFFC63B3B)),
  DoseStatus.skipped => (const Color(0xFFF0F2F5), const Color(0xFF71869A)),
  _ => (const Color(0xFFFFF4E5), const Color(0xFFD58B25)),
};

class StatusBadge extends StatelessWidget {
  final String status;
  const StatusBadge(this.status, {super.key});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = statusColors(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Text(
        statusLabel(status),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }
}

/// A full-page message with a retry button, for load errors.
class ErrorRetry extends StatelessWidget {
  final Object error;
  final VoidCallback onRetry;
  const ErrorRetry({super.key, required this.error, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    final message = errorText(error);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 84,
              height: 84,
              decoration: const BoxDecoration(color: AppColors.lightBlue, shape: BoxShape.circle),
              child: const Icon(Icons.cloud_off_outlined, size: 40, color: AppColors.primary),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Something got in the way'),
              style: TextStyle(color: AppColors.dark, fontWeight: FontWeight.bold, fontSize: 17),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.textGrey, height: 1.35),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(tr('Try again')),
            ),
          ],
        ),
      ),
    );
  }
}

/// White rounded card used across the dashboard.
class CardBox extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  const CardBox({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.margin = const EdgeInsets.only(bottom: 10),
  });

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: AppColors.border),
    ),
    // list rows and switches paint their tap effect on the nearest Material
    child: Material(type: MaterialType.transparency, child: child),
  );
}

class IconTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final Color background;
  const IconTile(
    this.icon, {
    super.key,
    this.color = AppColors.primary,
    this.background = AppColors.lightBlue,
  });

  @override
  Widget build(BuildContext context) => Container(
    width: 48,
    height: 48,
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
    child: Icon(icon, color: color, size: 25),
  );
}

/// A small form dialog with one text field. Returns the text, or null.
Future<String?> promptText(
  BuildContext context, {
  required String title,
  required String label,
  String? initial,
  TextInputType keyboardType = TextInputType.text,
  String? Function(String?)? validator,
  String action = 'Save',
  Widget? intro,
}) {
  final controller = TextEditingController(text: initial);
  final formKey = GlobalKey<FormState>();
  final field = TextFormField(
    controller: controller,
    autofocus: true,
    keyboardType: keyboardType,
    decoration: InputDecoration(labelText: label),
    validator: validator,
  );
  return showDialog<String>(
    context: context,
    builder:
        (ctx) => AlertDialog(
          title: Text(title),
          content: Form(
            key: formKey,
            child:
                intro == null
                    ? field
                    : SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [intro, const SizedBox(height: 8), field],
                      ),
                    ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Cancel'))),
            FilledButton(
              onPressed: () {
                if (formKey.currentState!.validate()) Navigator.pop(ctx, controller.text.trim());
              },
              child: Text(action),
            ),
          ],
        ),
  );
}
