import 'package:intl/intl.dart';

import '../models/models.dart';
import 'api_client.dart';

typedef Json = Map<String, dynamic>;

/// Typed calls to every backend endpoint the app uses.
class MediCueApi {
  final ApiClient client;

  MediCueApi(this.client);

  static String _day(DateTime d) => DateFormat('yyyy-MM-dd').format(d);

  List<T> _list<T>(dynamic data, T Function(Json) parse) =>
      (data as List).cast<Json>().map(parse).toList();

  // ---------------------------------------------------------------- auth

  Future<void> login(String email, String password, {bool remember = true}) async {
    final data = await client.post(
      '/auth/login',
      body: {'email': email, 'password': password},
      auth: false,
    );
    await client.setTokens(
      data['access_token'] as String,
      data['refresh_token'] as String,
      persist: remember,
    );
  }

  /// Signs in with a Google ID token. For someone new the server answers
  /// 400 GOOGLE_SIGNUP_REQUIRED; send the same token again with [role] and
  /// [consent] to create the account. If a password account already uses the
  /// email, the server answers 409 GOOGLE_LINK_NEEDS_PASSWORD; send the same
  /// token again with that account's [password] to link the two.
  Future<void> googleSignIn(
    String idToken, {
    int? role,
    bool consent = false,
    String? password,
    required String timezone,
    bool remember = true,
  }) async {
    final data = await client.post(
      '/auth/google',
      auth: false,
      body: {
        'id_token': idToken,
        if (role != null) 'role': role,
        'consent': consent,
        'timezone': timezone,
        if (password != null) 'password': password,
      },
    );
    await client.setTokens(
      data['access_token'] as String,
      data['refresh_token'] as String,
      persist: remember,
    );
  }

  /// Creates the account and logs straight in.
  Future<void> register({
    required String email,
    required String password,
    required String fullName,
    required int role,
    required String timezone,
    String? phoneNumber,
  }) async {
    await client.post(
      '/auth/register',
      auth: false,
      body: {
        'email': email,
        'password': password,
        'full_name': fullName,
        'role': role,
        'timezone': timezone,
        if (phoneNumber != null && phoneNumber.isNotEmpty) 'phone_number': phoneNumber,
        'consent': true,
      },
    );
    await login(email, password);
  }

  /// Revokes the refresh token on the server and forgets it locally.
  Future<void> logout() async {
    final refresh = await client.currentRefreshToken();
    try {
      if (refresh != null) {
        await client.post('/auth/logout', body: {'refresh_token': refresh}, auth: false);
      }
    } on ApiException {
      // Logging out must always work locally, even offline.
    } finally {
      await client.clearTokens();
    }
  }

  /// Asks the backend to email a 6-digit reset code. The answer is the same
  /// whether or not the email has an account, so this succeeds for any email.
  /// Throws [ApiException] with code RATE_LIMITED when asked too often.
  Future<void> forgotPassword(String email) async {
    await client.post('/auth/forgot-password', body: {'email': email}, auth: false);
  }

  /// Sets a new password with the emailed code. The backend then logs the
  /// account out everywhere. A wrong, expired or used code throws
  /// [ApiException] with code INVALID_RESET_CODE.
  Future<void> resetPassword({
    required String email,
    required String code,
    required String newPassword,
  }) async {
    await client.post(
      '/auth/reset-password',
      auth: false,
      body: {'email': email, 'code': code, 'new_password': newPassword},
    );
  }

  // ---------------------------------------------------------------- user

  Future<AppUser> me() async => AppUser.fromJson(await client.get('/users/me') as Json);

  Future<AppUser> updateMe({String? fullName, String? phoneNumber, String? timezone}) async {
    final data = await client.patch('/users/me', body: {
      if (fullName != null) 'full_name': fullName,
      if (phoneNumber != null) 'phone_number': phoneNumber,
      if (timezone != null) 'timezone': timezone,
    });
    return AppUser.fromJson(data as Json);
  }

  /// Allows (true) or stops (false) the bottle's camera for this account.
  /// Withdrawing consent deletes every stored photo of the account.
  Future<AppUser> setPhotoConsent(bool consent) async {
    final data = await client.patch('/users/me', body: {'photo_consent': consent});
    return AppUser.fromJson(data as Json);
  }

  // ------------------------------------------------------------- catalog

  Future<List<CatalogItem>> searchCatalog(String query, {int limit = 8}) async {
    if (query.trim().length < 2) return const [];
    final data = await client.get('/catalog', query: {'q': query.trim(), 'limit': '$limit'});
    return _list(data, CatalogItem.fromJson);
  }

  // ----------------------------------------------------------- medicines

  Future<List<Medicine>> medicines() async =>
      _list(await client.get('/medicines'), Medicine.fromJson);

  Future<Medicine> createMedicine({
    String? name,
    int? catalogId,
    int pillsPerDose = 1,
    String? notes,
  }) async {
    final data = await client.post('/medicines', body: {
      if (name != null && name.isNotEmpty) 'name': name,
      if (catalogId != null) 'catalog_id': catalogId,
      'pills_amount_taken': pillsPerDose,
      if (notes != null && notes.isNotEmpty) 'notes': notes,
    });
    return Medicine.fromJson(data as Json);
  }

  /// Stops a medicine. History is kept; its slot and schedules are cleared.
  Future<void> archiveMedicine(String medicineId) => client.delete('/medicines/$medicineId');

  // ------------------------------------------------------------- devices

  Future<List<Device>> devices() async => _list(await client.get('/devices'), Device.fromJson);

  Future<Device> pairDevice(String serialNumber, String pairingCode, {String? name}) async {
    final data = await client.post('/devices/pair', body: {
      'serial_number': serialNumber,
      'pairing_code': pairingCode,
      if (name != null && name.isNotEmpty) 'name': name,
    });
    return Device.fromJson(data as Json);
  }

  Future<void> unpairDevice(String deviceId) => client.delete('/devices/$deviceId');

  /// Renames the bottle and/or switches its camera. Send at least one.
  Future<Device> updateDevice(String deviceId, {String? name, bool? cameraEnabled}) async {
    final data = await client.patch('/devices/$deviceId', body: {
      if (name != null) 'name': name,
      if (cameraEnabled != null) 'camera_enabled': cameraEnabled,
    });
    return Device.fromJson(data as Json);
  }

  Future<Device> setCameraEnabled(String deviceId, bool enabled) =>
      updateDevice(deviceId, cameraEnabled: enabled);

  Future<List<Slot>> slots(String deviceId) async =>
      _list(await client.get('/devices/$deviceId/slots'), Slot.fromJson);

  Future<Slot> assignSlot(String deviceId, int slotNumber, String? medicineId, {int? pills}) async {
    final data = await client.put('/devices/$deviceId/slots/$slotNumber', body: {
      'medicine_id': medicineId,
      if (pills != null) 'pills_remaining': pills,
    });
    return Slot.fromJson(data as Json);
  }

  Future<Slot> refillSlot(String deviceId, int slotNumber, int pills) async {
    final data = await client.patch(
      '/devices/$deviceId/slots/$slotNumber/refill',
      body: {'pills_remaining': pills},
    );
    return Slot.fromJson(data as Json);
  }

  // ----------------------------------------------------------- schedules

  Future<List<Schedule>> schedules() async =>
      _list(await client.get('/schedules'), Schedule.fromJson);

  /// [times] are "HH:MM" in the patient's own timezone.
  Future<Schedule> createSchedule({
    required String medicineId,
    required String slotId,
    required List<String> times,
    List<int> daysOfWeek = const [1, 2, 3, 4, 5, 6, 7],
    DateTime? startDate,
  }) async {
    final data = await client.post('/schedules', body: {
      'medicine_id': medicineId,
      'slot_id': slotId,
      'times': times,
      'days_of_week': daysOfWeek,
      'start_date': _day(startDate ?? DateTime.now()),
    });
    return Schedule.fromJson(data as Json);
  }

  // --------------------------------------------------------------- doses

  Future<List<Dose>> dosesToday() async =>
      _list(await client.get('/doses/today'), Dose.fromJson);

  Future<List<Dose>> doses({DateTime? from, DateTime? to, String? status}) async {
    final data = await client.get('/doses', query: {
      'from': from == null ? null : _day(from),
      'to': to == null ? null : _day(to),
      'status': status,
    });
    return _list(data, Dose.fromJson);
  }

  Future<Adherence> adherence({DateTime? from, DateTime? to}) async {
    final data = await client.get('/doses/adherence', query: {
      'from': from == null ? null : _day(from),
      'to': to == null ? null : _day(to),
    });
    return Adherence.fromJson(data as Json);
  }

  Future<Dose> takeDose(String doseId) async =>
      Dose.fromJson(await client.post('/doses/$doseId/take') as Json);

  Future<Dose> skipDose(String doseId) async =>
      Dose.fromJson(await client.post('/doses/$doseId/skip') as Json);

  /// Answers "Did you take it?" for a dose with needsConfirmation. Throws
  /// [ApiException] with code DOSE_CONFIRMATION_NOT_NEEDED (409) when it was
  /// already answered. Patient only.
  Future<Dose> confirmDose(String doseId, {required bool taken}) async =>
      Dose.fromJson(await client.post('/doses/$doseId/confirm', body: {'taken': taken}) as Json);

  /// The drawer photos behind a dose, oldest first. Each url works for a few
  /// minutes only: call again for fresh links. Patient only (404 for others).
  Future<List<DosePhoto>> getDosePhotos(String doseId) async =>
      _list(await client.get('/doses/$doseId/photos'), DosePhoto.fromJson);

  // ---------------------------------------------------------- caregivers

  /// The caregivers looking after me (patient view).
  Future<List<CareLink>> myCaregivers() async => (await client.get('/caregivers') as List)
      .cast<Json>()
      .map((j) => CareLink.fromJson(j, 'caregiver'))
      .toList();

  Future<CareLink> addCaregiver(String email, {bool notifyOnMissed = true}) async {
    final data = await client.post('/caregivers', body: {
      'email': email,
      'notify_on_missed': notifyOnMissed,
    });
    return CareLink.fromJson(data as Json, 'caregiver');
  }

  Future<void> removeCareLink(String linkId) => client.delete('/caregivers/$linkId');

  /// The patients I look after (caregiver view).
  Future<List<CareLink>> myPatients() async => (await client.get('/caregivers/patients') as List)
      .cast<Json>()
      .map((j) => CareLink.fromJson(j, 'patient'))
      .toList();

  Future<List<Dose>> patientDosesToday(String patientId) async =>
      _list(await client.get('/caregivers/patients/$patientId/doses/today'), Dose.fromJson);

  Future<Adherence> patientAdherence(String patientId) async => Adherence.fromJson(
      await client.get('/caregivers/patients/$patientId/adherence') as Json);

  // ------------------------------------------------------- notifications

  Future<List<AppNotification>> notifications({bool unreadOnly = false}) async {
    final data = await client.get('/notifications', query: {
      if (unreadOnly) 'unread_only': 'true',
    });
    return _list(data, AppNotification.fromJson);
  }

  Future<int> unreadCount() async =>
      ((await client.get('/notifications/unread-count')) as Json)['unread'] as int;

  Future<void> markAllRead() => client.post('/notifications/read-all');

  Future<void> markRead(String notificationId) =>
      client.post('/notifications/${Uri.encodeComponent(notificationId)}/read');

  // ------------------------------------------------- push notifications

  /// Registers this phone for pushes. Safe to repeat (every login, new token).
  Future<void> registerPushToken(String token, String platform) =>
      client.post('/users/me/push-tokens', body: {'token': token, 'platform': platform});

  /// Stops pushes to this phone. Call before logout.
  Future<void> unregisterPushToken(String token) =>
      client.delete('/users/me/push-tokens/${Uri.encodeComponent(token)}');

  /// Sends a test push to every phone of the signed-in user.
  Future<PushTestResult> sendTestPush() async =>
      PushTestResult.fromJson(await client.post('/users/me/push-test') as Json);
}
