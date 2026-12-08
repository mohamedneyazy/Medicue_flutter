/// Plain Dart mirrors of the backend's response schemas (see docs/openapi.json
/// in the backend repo). Times arrive in UTC; call `.toLocal()` to display.
library;

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);
double? _double(Object? v) => (v as num?)?.toDouble();

class UserRole {
  static const admin = 0;
  static const patient = 1;
  static const caregiver = 2;
}

class AppUser {
  final String id;
  final String email;
  final String fullName;
  final String timezone;
  final int role;
  final String? phoneNumber;

  /// When the patient allowed the bottle's camera; null = no photos are taken.
  final DateTime? photoConsentAt;

  const AppUser({
    required this.id,
    required this.email,
    required this.fullName,
    required this.timezone,
    required this.role,
    this.phoneNumber,
    this.photoConsentAt,
  });

  bool get isCaregiver => role == UserRole.caregiver;
  bool get hasPhotoConsent => photoConsentAt != null;
  String get firstName => fullName.trim().split(RegExp(r'\s+')).first;

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
        id: j['id'] as String,
        email: j['email'] as String,
        fullName: j['full_name'] as String,
        timezone: j['timezone'] as String,
        role: j['role'] as int,
        phoneNumber: j['phone_number'] as String?,
        photoConsentAt: _date(j['photo_consent_at']),
      );
}

class Medicine {
  final String id;
  final int? catalogId;
  final String name;
  final int pillsPerDose;
  final String? notes;
  final bool isActive;

  const Medicine({
    required this.id,
    required this.catalogId,
    required this.name,
    required this.pillsPerDose,
    required this.notes,
    required this.isActive,
  });

  factory Medicine.fromJson(Map<String, dynamic> j) => Medicine(
        id: j['id'] as String,
        catalogId: j['catalog_id'] as int?,
        name: j['name'] as String,
        pillsPerDose: j['pills_amount_taken'] as int,
        notes: j['notes'] as String?,
        isActive: j['is_active'] as bool,
      );
}

class CatalogItem {
  final int id;
  final String name;
  final String? genericName;
  final String? strength;
  final String? form;
  final String? uses;
  final String? warnings;

  const CatalogItem({
    required this.id,
    required this.name,
    this.genericName,
    this.strength,
    this.form,
    this.uses,
    this.warnings,
  });

  String get label => [name, if (strength != null) strength].join(' ');

  factory CatalogItem.fromJson(Map<String, dynamic> j) => CatalogItem(
        id: j['id'] as int,
        name: j['name'] as String,
        genericName: j['generic_name'] as String?,
        strength: j['strength'] as String?,
        form: j['form'] as String?,
        uses: j['uses'] as String?,
        warnings: j['warnings'] as String?,
      );
}

/// What confirmed a take (Dose.verifiedBy).
class VerifiedBy {
  /// The bottle's camera saw the pills leave the strip.
  static const camera = 'camera';

  /// The drawer or lid opened in the dose window (no camera count).
  static const device = 'device';

  /// The patient, in the app.
  static const app = 'app';
  static const auto = 'auto';
}

/// pending, taken, late, missed, skipped
class DoseStatus {
  static const pending = 'pending';
  static const taken = 'taken';
  static const late = 'late';
  static const missed = 'missed';
  static const skipped = 'skipped';
}

class Dose {
  final String id;
  final String scheduleId;
  final String medicineId;
  final String medicineName;
  final int slotNumber;
  final DateTime scheduledAt;
  final DateTime windowEnd;
  final DateTime? takenAt;
  final String status;
  final String? source;

  /// camera, device, app, auto (see [VerifiedBy]) or null.
  final String? verifiedBy;

  /// 0..1, how sure the camera was. Null unless [verifiedBy] is camera.
  final double? confidence;

  /// The bottle isn't sure this dose was taken: ask the patient.
  final bool needsConfirmation;

  const Dose({
    required this.id,
    required this.scheduleId,
    required this.medicineId,
    required this.medicineName,
    required this.slotNumber,
    required this.scheduledAt,
    required this.windowEnd,
    required this.takenAt,
    required this.status,
    required this.source,
    this.verifiedBy,
    this.confidence,
    this.needsConfirmation = false,
  });

  bool get isPending => status == DoseStatus.pending;
  bool get isDone => status == DoseStatus.taken || status == DoseStatus.late;
  bool get isCameraVerified => verifiedBy == VerifiedBy.camera;

  /// The bottle recorded this take (camera or drawer), so a photo may exist.
  bool get takenByBottle => verifiedBy == VerifiedBy.camera || verifiedBy == VerifiedBy.device;

  factory Dose.fromJson(Map<String, dynamic> j) => Dose(
        id: j['id'] as String,
        scheduleId: j['schedule_id'] as String,
        medicineId: j['medicine_id'] as String,
        medicineName: j['medicine_name'] as String,
        slotNumber: j['slot_number'] as int,
        scheduledAt: _date(j['scheduled_at'])!,
        windowEnd: _date(j['window_end'])!,
        takenAt: _date(j['taken_at']),
        status: j['status'] as String,
        source: j['source'] as String?,
        verifiedBy: j['verified_by'] as String?,
        confidence: _double(j['confidence']),
        needsConfirmation: j['needs_confirmation'] as bool? ?? false,
      );
}

class Adherence {
  final int taken;
  final int late;
  final int missed;
  final int skipped;
  final int pending;
  final int total;
  final double? adherencePercent;
  final double? onTimePercent;

  const Adherence({
    required this.taken,
    required this.late,
    required this.missed,
    required this.skipped,
    required this.pending,
    required this.total,
    required this.adherencePercent,
    required this.onTimePercent,
  });

  factory Adherence.fromJson(Map<String, dynamic> j) => Adherence(
        taken: j['taken'] as int,
        late: j['late'] as int,
        missed: j['missed'] as int,
        skipped: j['skipped'] as int,
        pending: j['pending'] as int,
        total: j['total'] as int,
        adherencePercent: (j['adherence_percent'] as num?)?.toDouble(),
        onTimePercent: (j['on_time_percent'] as num?)?.toDouble(),
      );
}

class Device {
  final String id;
  final String serialNumber;
  final String name;
  final String firmwareVersion;
  final DateTime? lastSeenAt;
  final bool isOnline;

  /// Bottle model, e.g. drawer-v1 (one drawer with 4 slots and a camera).
  final String? hardwareVersion;

  /// The camera may take photos (it also needs the patient's photo consent).
  final bool cameraEnabled;

  const Device({
    required this.id,
    required this.serialNumber,
    required this.name,
    required this.firmwareVersion,
    required this.lastSeenAt,
    required this.isOnline,
    this.hardwareVersion,
    this.cameraEnabled = false,
  });

  factory Device.fromJson(Map<String, dynamic> j) => Device(
        id: j['id'] as String,
        serialNumber: j['serial_number'] as String,
        name: j['name'] as String,
        firmwareVersion: j['firmware_version'] as String,
        lastSeenAt: _date(j['last_seen_at']),
        isOnline: j['is_online'] as bool,
        hardwareVersion: j['hardware_version'] as String?,
        cameraEnabled: j['camera_enabled'] as bool? ?? false,
      );
}

class Slot {
  final String id;
  final int slotNumber;
  final String? medicineId;
  final String? medicineName;
  final int pillsRemaining;

  const Slot({
    required this.id,
    required this.slotNumber,
    required this.medicineId,
    required this.medicineName,
    required this.pillsRemaining,
  });

  bool get isEmpty => medicineId == null;

  factory Slot.fromJson(Map<String, dynamic> j) => Slot(
        id: j['id'] as String,
        slotNumber: j['slot_number'] as int,
        medicineId: j['medicine_id'] as String?,
        medicineName: j['medicine_name'] as String?,
        pillsRemaining: j['pills_remaining'] as int,
      );
}

class Schedule {
  final String id;
  final String medicineId;
  final String slotId;
  final List<String> times;
  final List<int> daysOfWeek;
  final bool isActive;

  const Schedule({
    required this.id,
    required this.medicineId,
    required this.slotId,
    required this.times,
    required this.daysOfWeek,
    required this.isActive,
  });

  factory Schedule.fromJson(Map<String, dynamic> j) => Schedule(
        id: j['id'] as String,
        medicineId: j['medicine_id'] as String,
        slotId: j['slot_id'] as String,
        times: (j['times'] as List).cast<String>(),
        daysOfWeek: (j['days_of_week'] as List).cast<int>(),
        isActive: j['is_active'] as bool,
      );
}

class Person {
  final String id;
  final String fullName;
  final String email;
  final String? phoneNumber;
  final String? timezone;

  const Person({
    required this.id,
    required this.fullName,
    required this.email,
    this.phoneNumber,
    this.timezone,
  });

  factory Person.fromJson(Map<String, dynamic> j) => Person(
        id: j['id'] as String,
        fullName: j['full_name'] as String,
        email: j['email'] as String,
        phoneNumber: j['phone_number'] as String?,
        timezone: j['timezone'] as String?,
      );
}

/// A caregiver link. As the patient sees it, [person] is the caregiver;
/// as the caregiver sees it, [person] is the patient.
class CareLink {
  final String id;
  final bool notifyOnMissed;
  final Person person;

  const CareLink({required this.id, required this.notifyOnMissed, required this.person});

  factory CareLink.fromJson(Map<String, dynamic> j, String personKey) => CareLink(
        id: j['id'] as String,
        notifyOnMissed: j['notify_on_missed'] as bool,
        person: Person.fromJson(j[personKey] as Map<String, dynamic>),
      );
}

/// Notification types (AppNotification.type).
class NotificationType {
  static const doseDue = 'dose_due';
  static const doseMissed = 'dose_missed';
  static const caregiverMissed = 'caregiver_missed';
  static const lowSupply = 'low_supply';
  static const deviceOffline = 'device_offline';
  static const doseUnconfirmed = 'dose_unconfirmed';
  static const wrongSlot = 'wrong_slot';
  static const stripUnreadable = 'strip_unreadable';
  static const possibleDoubleDose = 'possible_double_dose';
}

class AppNotification {
  final String id;
  final String type;
  final DateTime createdAt;
  final DateTime? readAt;
  final String? medicineName;
  final int? slotNumber;
  final DateTime? scheduledAt;
  final String? patientId;

  /// The sentence to show, written by the server. Null from an older server.
  final String? message;

  const AppNotification({
    required this.id,
    required this.type,
    required this.createdAt,
    required this.readAt,
    required this.medicineName,
    required this.slotNumber,
    required this.scheduledAt,
    required this.patientId,
    this.message,
  });

  bool get isRead => readAt != null;

  /// The dose this notification is about. The id is `<type>:<dose_id>[:...]` for
  /// dose_missed, caregiver_missed, dose_unconfirmed and possible_double_dose.
  String? get doseId {
    const doseTypes = {
      NotificationType.doseMissed,
      NotificationType.caregiverMissed,
      NotificationType.doseUnconfirmed,
      NotificationType.possibleDoubleDose,
    };
    if (!doseTypes.contains(type)) return null;
    final parts = id.split(':');
    return parts.length >= 2 && parts[1].isNotEmpty ? parts[1] : null;
  }

  factory AppNotification.fromJson(Map<String, dynamic> j) => AppNotification(
        id: j['id'] as String,
        type: j['type'] as String,
        createdAt: _date(j['created_at'])!,
        readAt: _date(j['read_at']),
        medicineName: j['medicine_name'] as String?,
        slotNumber: j['slot_number'] as int?,
        scheduledAt: _date(j['scheduled_at']),
        patientId: j['patient_id'] as String?,
        message: j['message'] as String?,
      );
}

/// Which side of a blister strip faced the camera.
class StripSide {
  /// Bubbles up (the normal way).
  static const front = 'front';

  /// Foil up (upside down).
  static const back = 'back';
  static const mixed = 'mixed';
  static const none = 'none';
}

/// What the camera saw in one slot of a photo.
class PhotoReading {
  final int slotNumber;

  /// Null when the slot could not be read.
  final int? pillsLeft;
  final int? pocketsUsed;
  final String stripSide;
  final double confidence;

  const PhotoReading({
    required this.slotNumber,
    required this.pillsLeft,
    required this.pocketsUsed,
    required this.stripSide,
    required this.confidence,
  });

  bool get isReadable => pillsLeft != null;

  factory PhotoReading.fromJson(Map<String, dynamic> j) => PhotoReading(
        slotNumber: j['slot_number'] as int,
        pillsLeft: j['pills_left'] as int?,
        pocketsUsed: j['pockets_used'] as int?,
        stripSide: j['strip_side'] as String? ?? StripSide.none,
        confidence: _double(j['confidence']) ?? 0,
      );
}

/// A drawer photo behind a dose (GET /doses/{id}/photos). [url] works until
/// [expiresAt] (a few minutes): ask for the list again for fresh links.
class DosePhoto {
  final String snapshotId;
  final DateTime capturedAt;
  final String url;
  final DateTime? expiresAt;
  final List<PhotoReading> readings;

  const DosePhoto({
    required this.snapshotId,
    required this.capturedAt,
    required this.url,
    required this.expiresAt,
    required this.readings,
  });

  factory DosePhoto.fromJson(Map<String, dynamic> j) => DosePhoto(
        snapshotId: j['snapshot_id'] as String,
        capturedAt: _date(j['captured_at'])!,
        url: j['url'] as String,
        expiresAt: _date(j['expires_at']),
        readings: ((j['readings'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(PhotoReading.fromJson)
            .toList()
          ..sort((a, b) => a.slotNumber.compareTo(b.slotNumber)),
      );
}

/// POST /users/me/push-test: how the test push went for this account's phones.
class PushTestResult {
  final int phones;
  final int sent;
  final int removed;
  final int failed;

  const PushTestResult({
    required this.phones,
    required this.sent,
    required this.removed,
    required this.failed,
  });

  factory PushTestResult.fromJson(Map<String, dynamic> j) => PushTestResult(
        phones: j['phones'] as int,
        sent: j['sent'] as int,
        removed: j['removed'] as int,
        failed: j['failed'] as int,
      );
}
