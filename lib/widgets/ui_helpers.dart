import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import 'common_widgets.dart';

/// Shows the backend's own message for an API error (it is written for users).
void showError(BuildContext context, Object error) {
  if (!context.mounted) return;
  final message = error is ApiException ? error.message : 'Something went wrong. Try again.';
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: Colors.red.shade700),
  );
}

void showInfo(BuildContext context, String message) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(content: Text(message), backgroundColor: AppColors.primary),
  );
}

String formatTime(DateTime utc) => DateFormat('h:mm a').format(utc.toLocal());

String formatDayTime(DateTime utc) => DateFormat('EEE d MMM • h:mm a').format(utc.toLocal());

String statusLabel(String status) => switch (status) {
      DoseStatus.taken => 'Taken',
      DoseStatus.late => 'Taken late',
      DoseStatus.missed => 'Missed',
      DoseStatus.skipped => 'Skipped',
      _ => 'Pending',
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
    final message = error is ApiException ? (error as ApiException).message : 'Something went wrong.';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_off_outlined, size: 48, color: AppColors.textGrey),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center, style: const TextStyle(color: AppColors.dark)),
            const SizedBox(height: 16),
            OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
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
        child: child,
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
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(14),
        ),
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
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Form(
        key: formKey,
        child: intro == null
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
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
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
