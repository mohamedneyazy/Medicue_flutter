import 'package:flutter/material.dart';

import '../models/models.dart';
import 'caregiver_dashboard.dart';
import 'patient_dashboard.dart';

/// The first screen after login, by role.
Widget homeFor(AppUser user) =>
    user.isCaregiver ? const CaregiverDashboard() : const PatientDashboard();

/// Replaces the whole navigation stack with the user's home screen.
void goHome(BuildContext context, AppUser user) {
  Navigator.of(context).pushAndRemoveUntil(
    MaterialPageRoute(builder: (_) => homeFor(user)),
    (_) => false,
  );
}
