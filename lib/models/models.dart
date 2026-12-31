/// Plain Dart mirrors of the backend's response schemas (see docs/openapi.json
/// in the backend repo). Times arrive in UTC; call `.toLocal()` to display.
library;

import 'dart:ui' show Offset;

DateTime? _date(Object? v) => v == null ? null : DateTime.parse(v as String);
double? _double(Object? v) => (v as num?)?.toDouble();

/// A calendar day ("YYYY-MM-DD") as a local midnight, not UTC.
DateTime? _localDay(Object? v) {
  if (v == null) return null;
  final d = DateTime.parse(v as String);
  return DateTime(d.year, d.month, d.day);
}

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

  /// When the medicine was stopped; null while it is active.
  final DateTime? archivedAt;

  const Medicine({
    required this.id,
    required this.catalogId,
    required this.name,
    required this.pillsPerDose,
    required this.notes,
    required this.isActive,
    this.archivedAt,
  });

  factory Medicine.fromJson(Map<String, dynamic> j) => Medicine(
        id: j['id'] as String,
        catalogId: j['catalog_id'] as int?,
        name: j['name'] as String,
        pillsPerDose: j['pills_amount_taken'] as int,
        notes: j['notes'] as String?,
        isActive: j['is_active'] as bool,
        archivedAt: _date(j['archived_at']),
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

  /// The MediCue bottle only holds pills (tablets and capsules on blister
  /// strips). Items with no form are kept, since most catalog rows are pills.
  bool get isPill {
    final f = form?.toLowerCase();
    return f == null || f.contains('tablet') || f.contains('capsule');
  }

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

  /// First and last local day of the range (the patient's timezone).
  final DateTime? startDay;
  final DateTime? endDay;

  /// The same counts per medicine (empty from older servers).
  final List<MedicineAdherence> byMedicine;

  const Adherence({
    required this.taken,
    required this.late,
    required this.missed,
    required this.skipped,
    required this.pending,
    required this.total,
    required this.adherencePercent,
    required this.onTimePercent,
    this.startDay,
    this.endDay,
    this.byMedicine = const [],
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
        startDay: _localDay(j['start_day']),
        endDay: _localDay(j['end_day']),
        byMedicine: ((j['by_medicine'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(MedicineAdherence.fromJson)
            .toList(),
      );
}

/// Adherence for one medicine (AdherenceOut.by_medicine).
class MedicineAdherence {
  final String medicineId;
  final String medicineName;
  final int taken;
  final int late;
  final int missed;
  final int skipped;
  final int pending;
  final int total;
  final double? adherencePercent;
  final double? onTimePercent;

  const MedicineAdherence({
    required this.medicineId,
    required this.medicineName,
    required this.taken,
    required this.late,
    required this.missed,
    required this.skipped,
    required this.pending,
    required this.total,
    required this.adherencePercent,
    required this.onTimePercent,
  });

  factory MedicineAdherence.fromJson(Map<String, dynamic> j) => MedicineAdherence(
        medicineId: j['medicine_id'] as String,
        medicineName: j['medicine_name'] as String,
        taken: j['taken'] as int? ?? 0,
        late: j['late'] as int? ?? 0,
        missed: j['missed'] as int? ?? 0,
        skipped: j['skipped'] as int? ?? 0,
        pending: j['pending'] as int? ?? 0,
        total: j['total'] as int? ?? 0,
        adherencePercent: _double(j['adherence_percent']),
        onTimePercent: _double(j['on_time_percent']),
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

  /// First local day of the course.
  final DateTime? startDate;

  /// Last local day of the course, inclusive; null = ongoing.
  final DateTime? endDate;

  /// 1 = every day, 2 = every other day, ... (counted from [startDate]).
  final int everyNDays;

  const Schedule({
    required this.id,
    required this.medicineId,
    required this.slotId,
    required this.times,
    required this.daysOfWeek,
    required this.isActive,
    this.startDate,
    this.endDate,
    this.everyNDays = 1,
  });

  /// The course ended (its last day is before today).
  bool get hasEnded {
    final end = endDate;
    if (end == null) return false;
    final now = DateTime.now();
    return end.isBefore(DateTime(now.year, now.month, now.day));
  }

  factory Schedule.fromJson(Map<String, dynamic> j) => Schedule(
        id: j['id'] as String,
        medicineId: j['medicine_id'] as String,
        slotId: j['slot_id'] as String,
        times: (j['times'] as List).cast<String>(),
        daysOfWeek: (j['days_of_week'] as List).cast<int>(),
        isActive: j['is_active'] as bool,
        startDate: _localDay(j['start_date']),
        endDate: _localDay(j['end_date']),
        everyNDays: j['every_n_days'] as int? ?? 1,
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

  /// 'pending' until the caregiver accepts the invite, then 'accepted'.
  /// Servers from before invites send no status: their links are accepted.
  final String status;

  const CareLink({
    required this.id,
    required this.notifyOnMissed,
    required this.person,
    this.status = 'accepted',
  });

  bool get isPending => status == 'pending';

  factory CareLink.fromJson(Map<String, dynamic> j, String personKey) => CareLink(
        id: j['id'] as String,
        notifyOnMissed: j['notify_on_missed'] as bool,
        person: Person.fromJson(j[personKey] as Map<String, dynamic>),
        status: j['status'] as String? ?? 'accepted',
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
  static const caregiverInvite = 'caregiver_invite';
  static const caregiverAccepted = 'caregiver_accepted';
}

/// Why a low_supply alert was sent, when the camera saw it (AppNotification.supplyReason).
class SupplyReason {
  static const stripEmpty = 'strip_empty';
  static const stripLastPill = 'strip_last_pill';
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

  /// Extra facts by type. wrong_slot: due_medicine_name, due_slot_number.
  /// low_supply from a photo: reason, pills_seen.
  final Map<String, dynamic> details;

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
    this.details = const {},
  });

  bool get isRead => readAt != null;

  /// caregiver_invite: the patient who sent it. caregiver_accepted: the
  /// caregiver who accepted.
  String? get personName =>
      details['patient_name'] as String? ?? details['caregiver_name'] as String?;

  /// caregiver_invite / caregiver_accepted: the link id (`<type>:<link_id>`).
  String? get linkId {
    if (type != NotificationType.caregiverInvite && type != NotificationType.caregiverAccepted) {
      return null;
    }
    final parts = id.split(':');
    return parts.length >= 2 && parts[1].isNotEmpty ? parts[1] : null;
  }

  /// wrong_slot: the medicine that was due instead, if any.
  String? get dueMedicineName => details['due_medicine_name'] as String?;

  /// wrong_slot: the slot that was due instead, if any.
  int? get dueSlotNumber => (details['due_slot_number'] as num?)?.toInt();

  /// low_supply: a [SupplyReason] when a photo showed the strip is (almost)
  /// empty. Null for the plain alert, which goes by the pill count.
  String? get supplyReason {
    final reason = details['reason'];
    return type == NotificationType.lowSupply && reason is String ? reason : null;
  }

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
        details: (j['details'] as Map?)?.cast<String, dynamic>() ?? const {},
      );
}

/// Bottle and reminder settings (GET/PUT /users/me/settings).
class UserSettings {
  /// Minutes between snoozed reminders (1-60).
  final int snoozeMin;

  /// Minutes after the dose time before it counts as missed (30-240).
  final int missedAfterMin;

  /// Warn when a slot has this many pills or fewer (0-100).
  final int lowSupplyPills;
  final bool buzzer;

  /// Lower-case colour name for the bottle's LED, e.g. "blue".
  final String ledColor;

  /// "HH:MM[:SS]" in the patient's timezone, or null when off.
  final String? quietHoursStart;
  final String? quietHoursEnd;

  const UserSettings({
    required this.snoozeMin,
    required this.missedAfterMin,
    required this.lowSupplyPills,
    required this.buzzer,
    required this.ledColor,
    this.quietHoursStart,
    this.quietHoursEnd,
  });

  bool get hasQuietHours => quietHoursStart != null && quietHoursEnd != null;

  factory UserSettings.fromJson(Map<String, dynamic> j) => UserSettings(
        snoozeMin: j['snooze_min'] as int,
        missedAfterMin: j['missed_after_min'] as int,
        lowSupplyPills: j['low_supply_pills'] as int,
        buzzer: j['buzzer'] as bool,
        ledColor: j['led_color'] as String,
        quietHoursStart: j['quiet_hours_start'] as String?,
        quietHoursEnd: j['quiet_hours_end'] as String?,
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

/// 4 corners as fractions (0..1) of the photo's width and height.
List<Offset> _outline(Object? v) => [
      for (final p in (v as List).cast<List>())
        Offset((p[0] as num).toDouble(), (p[1] as num).toDouble()),
    ];

/// A pocket of the strip that the camera found: with a pill ([full]) or empty.
class CameraTestPill {
  final bool full;
  final List<Offset> outline;

  const CameraTestPill({required this.full, required this.outline});

  factory CameraTestPill.fromJson(Map<String, dynamic> j) =>
      CameraTestPill(full: j['full'] as bool, outline: _outline(j['outline']));
}

/// One slot in the camera test: what was counted and where it is in the photo.
class CameraTestSlot {
  final PhotoReading reading;
  final String? medicineName;

  /// The confidence is high enough for the camera to decide a dose.
  final bool sure;
  final List<Offset> outline;
  final List<CameraTestPill> pills;

  const CameraTestSlot({
    required this.reading,
    required this.medicineName,
    required this.sure,
    required this.outline,
    required this.pills,
  });

  factory CameraTestSlot.fromJson(Map<String, dynamic> j) => CameraTestSlot(
        reading: PhotoReading.fromJson(j),
        medicineName: j['medicine_name'] as String?,
        sure: j['sure'] as bool,
        outline: _outline(j['outline']),
        pills: (j['pills'] as List)
            .cast<Map<String, dynamic>>()
            .map(CameraTestPill.fromJson)
            .toList(),
      );
}

/// The upper edge of one wall of the drawer in a photo: its top and bottom end,
/// as fractions (0..1) of the photo's width and height.
class SlotLine {
  final Offset top;
  final Offset bottom;

  const SlotLine(this.top, this.bottom);

  factory SlotLine.fromJson(Object? j) {
    final ends = _outline(j);
    return SlotLine(ends[0], ends[1]);
  }

  List<List<double>> toJson() => [
        for (final p in [top, bottom]) [_fraction(p.dx), _fraction(p.dy)],
      ];

  static double _fraction(double v) => double.parse(v.clamp(0.0, 1.0).toStringAsFixed(5));
}

class CameraTestPhoto {
  final String snapshotId;
  final DateTime capturedAt;
  final String url;
  final int width;
  final int height;

  /// False when the server doesn't know where the slots are: they are only a guess.
  final bool aligned;
  final int markersFound;

  /// 0 for the printed drawer: it has no corner markers, the owner sets the slot positions.
  final int markersTotal;

  /// The slot positions the owner set: the 5 walls, slot 1 first. Null: not set yet.
  final List<SlotLine>? slotEdges;

  /// Why the slots were not found, in the server's words; null when they were.
  final String? error;
  final String modelVersion;
  final List<CameraTestSlot> slots;

  const CameraTestPhoto({
    required this.snapshotId,
    required this.capturedAt,
    required this.url,
    required this.width,
    required this.height,
    required this.aligned,
    required this.markersFound,
    required this.markersTotal,
    this.slotEdges,
    this.error,
    required this.modelVersion,
    required this.slots,
  });

  /// The camera moved since the owner set the slot positions.
  bool get cameraMoved => !aligned && (error?.contains('camera moved') ?? false);

  /// The same photo and results, with the link of a picture that is already loaded.
  CameraTestPhoto withUrl(String url) => CameraTestPhoto(
        snapshotId: snapshotId,
        capturedAt: capturedAt,
        url: url,
        width: width,
        height: height,
        aligned: aligned,
        markersFound: markersFound,
        markersTotal: markersTotal,
        slotEdges: slotEdges,
        error: error,
        modelVersion: modelVersion,
        slots: slots,
      );

  factory CameraTestPhoto.fromJson(Map<String, dynamic> j) => CameraTestPhoto(
        snapshotId: j['snapshot_id'] as String,
        capturedAt: _date(j['captured_at'])!,
        url: j['url'] as String,
        width: j['width'] as int,
        height: j['height'] as int,
        aligned: j['aligned'] as bool,
        markersFound: j['markers_found'] as int,
        markersTotal: j['markers_total'] as int,
        slotEdges: (j['slot_edges'] as List?)?.map(SlotLine.fromJson).toList(),
        error: j['error'] as String?,
        modelVersion: j['model_version'] as String,
        slots: (j['slots'] as List)
            .cast<Map<String, dynamic>>()
            .map(CameraTestSlot.fromJson)
            .toList(),
      );
}

/// GET /devices/{id}/camera-test: the bottle's newest photo, for trying out the camera.
class CameraTest {
  /// Why the bottle can't send photos now; null when it can.
  final String? problem;
  final CameraTestPhoto? photo;

  const CameraTest({required this.problem, required this.photo});

  factory CameraTest.fromJson(Map<String, dynamic> j) => CameraTest(
        problem: j['problem'] as String?,
        photo: j['photo'] == null
            ? null
            : CameraTestPhoto.fromJson(j['photo'] as Map<String, dynamic>),
      );
}

/// What kind of answer the assistant gave.
class ChatKind {
  static const emergency = 'emergency';
  static const refusal = 'refusal';
  static const ownData = 'own_data';
  static const medicineInfo = 'medicine_info';
  static const help = 'help';
  static const unknown = 'unknown';
}

/// Where an answer comes from.
class ChatSource {
  final String title;
  final String? url;

  const ChatSource({required this.title, required this.url});

  /// The page to open, or null. Web pages only: nothing else from the server is opened.
  Uri? get link {
    final uri = Uri.tryParse(url ?? '');
    return uri != null && uri.host.isNotEmpty && (uri.isScheme('https') || uri.isScheme('http'))
        ? uri
        : null;
  }

  factory ChatSource.fromJson(Map<String, dynamic> j) =>
      ChatSource(title: j['title'] as String, url: j['url'] as String?);
}

/// POST /chat: the assistant's answer to one question.
class ChatAnswer {
  final String kind;
  final String text;
  final List<ChatSource> sources;
  final String? emergencyNumber;

  /// The language of [text], 'ar' or 'en'.
  final String? language;

  const ChatAnswer({
    required this.kind,
    required this.text,
    this.sources = const [],
    this.emergencyNumber,
    this.language,
  });

  factory ChatAnswer.fromJson(Map<String, dynamic> j) => ChatAnswer(
        kind: j['kind'] as String,
        text: j['answer'] as String,
        sources: ((j['sources'] as List?) ?? const [])
            .cast<Map<String, dynamic>>()
            .map(ChatSource.fromJson)
            .toList(),
        emergencyNumber: j['emergency_number'] as String?,
        language: j['language'] as String?,
      );
}
