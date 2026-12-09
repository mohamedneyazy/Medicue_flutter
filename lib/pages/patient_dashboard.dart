
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import 'add_medicine_page.dart';
import 'caregivers_page.dart';
import 'devices_page.dart';
import 'dose_photos_page.dart';
import 'notifications_page.dart';
import 'privacy_camera_page.dart';

class PatientDashboard extends StatefulWidget {
  const PatientDashboard({super.key});

  @override
  State<PatientDashboard> createState() => _PatientDashboardState();
}

class _PatientDashboardState extends State<PatientDashboard> {
  int selectedIndex = 0;

  // Data from the backend
  List<Dose> todayDoses = [];
  List<Medicine> medicines = [];
  List<Schedule> schedules = [];
  List<Dose> historyDoses = [];
  Adherence? weekAdherence;
  int unread = 0;

  bool loading = true;
  Object? loadError;
  final Set<String> busyDoses = {};

  @override
  void initState() {
    super.initState();
    loadAll();
    session.push?.received.addListener(loadAll); // a push arrived: refresh
  }

  @override
  void dispose() {
    session.push?.received.removeListener(loadAll);
    super.dispose();
  }

  Future<void> loadAll() async {
    setState(() {
      loading = todayDoses.isEmpty && medicines.isEmpty;
      loadError = null;
    });
    try {
      final api = session.api;
      final weekAgo = DateTime.now().subtract(const Duration(days: 6));
      final results = await Future.wait([
        api.dosesToday(),
        api.medicines(),
        api.schedules(),
        api.doses(from: weekAgo),
        api.adherence(from: weekAgo),
        api.unreadCount(),
      ]);
      if (!mounted) return;
      setState(() {
        todayDoses = results[0] as List<Dose>;
        medicines = results[1] as List<Medicine>;
        schedules = results[2] as List<Schedule>;
        historyDoses = (results[3] as List<Dose>)
          ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
        weekAdherence = results[4] as Adherence;
        unread = results[5] as int;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        loadError = e;
        loading = false;
      });
    }
  }

  int get takenCount => todayDoses.where((d) => d.isDone).length;

  int get remainingCount => todayDoses.where((d) => d.isPending).length;

  /// Doses the bottle wasn't sure about (today and the last 7 days), newest first.
  List<Dose> get dosesToConfirm {
    final byId = <String, Dose>{
      for (final d in [...historyDoses, ...todayDoses])
        if (d.needsConfirmation) d.id: d,
    };
    return byId.values.toList()..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
  }

  Future<void> answerConfirmation(Dose dose, bool taken) async {
    setState(() => busyDoses.add(dose.id));
    try {
      if (await sendDoseConfirmation(context, dose.id, taken: taken)) await loadAll();
    } finally {
      if (mounted) setState(() => busyDoses.remove(dose.id));
    }
  }

  void openPhotos(Dose dose) => openPage(DosePhotosPage(dose: dose));

  Future<void> markAsTaken(Dose dose) async {
    setState(() => busyDoses.add(dose.id));
    try {
      final updated = await session.api.takeDose(dose.id);
      if (!mounted) return;
      showInfo(context, updated.status == DoseStatus.late
          ? 'Marked as taken (late).'
          : 'Medication marked as taken!');
      await loadAll();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busyDoses.remove(dose.id));
    }
  }

  Future<void> skip(Dose dose) async {
    setState(() => busyDoses.add(dose.id));
    try {
      await session.api.skipDose(dose.id);
      if (!mounted) return;
      showInfo(context, 'Dose skipped.');
      await loadAll();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busyDoses.remove(dose.id));
    }
  }

  Future<void> openAddMedicinePage() async {
    final added = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (context) => const AddMedicinePage(),
      ),
    );

    if (!mounted) return;

    if (added == true) {
      showInfo(context, 'Medicine added successfully!');
      await loadAll();
    }
  }

  Future<void> stopMedicine(Medicine medicine) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Stop ${medicine.name}?'),
        content: const Text(
          'Reminders for this medicine stop and its bottle slot is emptied. '
          'Your dose history is kept.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Stop')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await session.api.archiveMedicine(medicine.id);
      if (!mounted) return;
      showInfo(context, '${medicine.name} stopped.');
      await loadAll();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await loadAll();
  }

  void changePage(int index) {
    setState(() {
      selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (loading) {
      body = const Center(child: CircularProgressIndicator(color: AppColors.primary));
    } else if (loadError != null && todayDoses.isEmpty && medicines.isEmpty) {
      body = ErrorRetry(error: loadError!, onRetry: loadAll);
    } else {
      body = RefreshIndicator(
        onRefresh: loadAll,
        color: AppColors.primary,
        child: [
          buildHomePage,
          buildMedicinesPage,
          buildHistoryPage,
          buildProfilePage,
        ][selectedIndex](),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(child: body),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: selectedIndex,
        onTap: changePage,
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.white,
        selectedItemColor: AppColors.primary,
        unselectedItemColor: AppColors.textGrey,
        selectedFontSize: 12,
        unselectedFontSize: 12,
        elevation: 8,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.home_outlined),
            activeIcon: Icon(Icons.home),
            label: 'Home',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.medication_outlined),
            activeIcon: Icon(Icons.medication),
            label: 'Medicines',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.history),
            label: 'History',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profile',
          ),
        ],
      ),
    );
  }

  // HOME PAGE

  String get greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Good morning';
    if (hour < 18) return 'Good afternoon';
    return 'Good evening';
  }

  Widget buildHomePage() {
    final next = todayDoses.where((d) => d.isPending).firstOrNull;

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildHeader(),

          const SizedBox(height: 25),

          Text(
            '$greeting, ${session.user?.firstName ?? ''} 👋',
            style: const TextStyle(
              fontSize: 23,
              fontWeight: FontWeight.bold,
              color: AppColors.dark,
            ),
          ),

          const SizedBox(height: 6),

          const Text(
            'Let’s keep your health on track today.',
            style: TextStyle(
              fontSize: 14,
              color: AppColors.textGrey,
            ),
          ),

          const SizedBox(height: 25),

          buildProgressCard(),

          const SizedBox(height: 25),

          if (dosesToConfirm.isNotEmpty) ...[
            sectionTitle('Please Confirm'),
            const SizedBox(height: 12),
            ...dosesToConfirm.map(
              (d) => ConfirmDoseCard(
                dose: d,
                busy: busyDoses.contains(d.id),
                onAnswer: (taken) => answerConfirmation(d, taken),
                onSeePhoto: () => openPhotos(d),
              ),
            ),
            const SizedBox(height: 15),
          ],

          sectionTitle('Next Medication'),

          const SizedBox(height: 12),

          if (todayDoses.isEmpty)
            buildEmptyCard(
              medicines.isEmpty
                  ? 'Add your first medicine to start getting reminders.'
                  : 'No doses scheduled for today.',
            )
          else if (next == null)
            buildAllDoneCard()
          else
            buildNextMedication(next),

          const SizedBox(height: 25),

          sectionTitle('Today’s Medicines'),

          const SizedBox(height: 12),

          if (todayDoses.isEmpty)
            buildEmptyCard('Nothing for today.')
          else
            ...todayDoses.map(buildDoseItem),

          const SizedBox(height: 25),

          sectionTitle('Quick Access'),

          const SizedBox(height: 12),

          buildQuickAccess(),

          const SizedBox(height: 20),
        ],
      ),
    );
  }

  // HEADER

  Widget buildHeader() {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Row(
          children: [
            Container(
              width: 45,
              height: 45,
              decoration: BoxDecoration(
                color: AppColors.lightBlue,
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.medical_services_outlined,
                color: AppColors.primary,
                size: 26,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'MediCue',
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: AppColors.dark,
              ),
            ),
          ],
        ),
        IconButton(
          onPressed: () => openPage(const NotificationsPage()),
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(
              Icons.notifications_none_rounded,
              color: AppColors.dark,
              size: 27,
            ),
          ),
        ),
      ],
    );
  }

  // DAILY PROGRESS

  Widget buildProgressCard() {
    final progress = todayDoses.isEmpty ? 0.0 : takenCount / todayDoses.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [
            AppColors.primary,
            Color(0xFF087F91),
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Today’s Progress',
            style: TextStyle(
              color: Colors.white,
              fontSize: 17,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              SizedBox(
                width: 90,
                height: 90,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 85,
                      height: 85,
                      child: CircularProgressIndicator(
                        value: progress,
                        strokeWidth: 8,
                        backgroundColor: Colors.white.withValues(alpha: 0.25),
                        valueColor:
                        const AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    ),
                    Text(
                      '${(progress * 100).round()}%',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 20,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 25),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$takenCount of ${todayDoses.length} doses',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '$remainingCount medications remaining',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.9),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // NEXT MEDICATION

  Widget buildNextMedication(Dose dose) {
    final busy = busyDoses.contains(dose.id);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Row(
            children: [
              const IconTile(Icons.medication_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dose.medicineName,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      'Bottle slot ${dose.slotNumber} • take by ${formatTime(dose.windowEnd)}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textGrey,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.access_time,
                color: AppColors.primary,
                size: 18,
              ),
              const SizedBox(width: 5),
              Text(
                formatTime(dose.scheduledAt),
                style: const TextStyle(
                  color: AppColors.dark,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: busy ? null : () => markAsTaken(dose),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: const Text('Mark as Taken'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: busy ? null : () => skip(dose),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                child: const Text('Skip'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget buildAllDoneCard() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      child: const Row(
        children: [
          Icon(
            Icons.check_circle,
            color: AppColors.primary,
            size: 35,
          ),
          SizedBox(width: 12),
          Expanded(
            child: Text(
              'Great job! You have completed all your medications for today.',
              style: TextStyle(
                color: AppColors.dark,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget buildEmptyCard(String text) {
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: AppColors.textGrey),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: const TextStyle(color: AppColors.dark))),
        ],
      ),
    );
  }

  // DOSE ITEM

  Widget buildDoseItem(Dose dose, {bool showDay = false}) {
    final canSeePhoto = (dose.isDone && dose.takenByBottle) || dose.needsConfirmation;
    return CardBox(
      child: Row(
        children: [
          const IconTile(Icons.medication_outlined),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dose.medicineName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  [
                    showDay ? formatDayTime(dose.scheduledAt) : formatTime(dose.scheduledAt),
                    'Slot ${dose.slotNumber}',
                    if (dose.takenAt != null) 'taken ${formatTime(dose.takenAt!)}',
                    // Older servers: no verified_by, only the source.
                    if (dose.verifiedBy == null && dose.source == 'device') 'by bottle',
                  ].join(' • '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textGrey,
                  ),
                ),
                if (DoseVerificationBadge.showsFor(dose) || canSeePhoto) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (DoseVerificationBadge.showsFor(dose)) DoseVerificationBadge(dose),
                      if (canSeePhoto)
                        InkWell(
                          onTap: () => openPhotos(dose),
                          borderRadius: BorderRadius.circular(8),
                          child: const Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.photo_outlined, size: 15, color: AppColors.primary),
                                SizedBox(width: 3),
                                Text('See photo',
                                    style: TextStyle(
                                        fontSize: 12,
                                        color: AppColors.primary,
                                        fontWeight: FontWeight.w600)),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          StatusBadge(dose.status),
        ],
      ),
    );
  }

  // QUICK ACCESS

  Widget buildQuickAccess() {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 2.5,
      children: [
        quickAccessItem(
          Icons.calendar_month_outlined,
          'My Schedule',
              () => changePage(1),
        ),
        quickAccessItem(
          Icons.history,
          'Dose History',
              () => changePage(2),
        ),
        quickAccessItem(
          Icons.people_outline,
          'Caregivers',
              () => openPage(const CaregiversPage()),
        ),
        quickAccessItem(
          Icons.medication_liquid_outlined,
          'My Bottle',
              () => openPage(const DevicesPage()),
        ),
      ],
    );
  }

  Widget quickAccessItem(
      IconData icon,
      String title,
      VoidCallback onTap,
      ) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              color: AppColors.primary,
              size: 21,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  color: AppColors.dark,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget sectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.bold,
        color: AppColors.dark,
      ),
    );
  }

  // MEDICINES PAGE

  static const _dayNames = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String scheduleText(Medicine medicine) {
    final active = schedules.where((s) => s.medicineId == medicine.id && s.isActive).toList();
    if (active.isEmpty) return 'No reminders set';
    return active.map((s) {
      final times = s.times.join(', ');
      if (s.daysOfWeek.length == 7) return 'Daily at $times';
      return '${s.daysOfWeek.map((d) => _dayNames[d - 1]).join(', ')} at $times';
    }).join(' • ');
  }

  Widget buildMedicinesPage() {
    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(height: 10),
          const Text(
            'My Medicines',
            style: TextStyle(
              fontSize: 24,
              fontWeight: FontWeight.bold,
              color: AppColors.dark,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Manage and keep track of your medications.',
            style: TextStyle(
              color: AppColors.textGrey,
              fontSize: 14,
            ),
          ),
          const SizedBox(height: 25),

          if (medicines.isEmpty) buildEmptyCard('No medicines yet.'),

          ...medicines.map(
            (medicine) => CardBox(
              child: Row(
                children: [
                  const IconTile(Icons.medication_outlined),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          medicine.name,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          [
                            '${medicine.pillsPerDose} per dose',
                            if (medicine.notes != null) medicine.notes!,
                          ].join(' • '),
                          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          scheduleText(medicine),
                          style: const TextStyle(fontSize: 12, color: AppColors.primary),
                        ),
                      ],
                    ),
                  ),
                  PopupMenuButton<String>(
                    onSelected: (_) => stopMedicine(medicine),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'stop', child: Text('Stop medicine')),
                    ],
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 15),

          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: openAddMedicinePage,
              icon: const Icon(Icons.add),
              label: const Text('Add New Medicine'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(13),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  // HISTORY PAGE

  Widget buildHistoryPage() {
    final a = weekAdherence;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 10),
        const Text(
          'Dose History',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Your last 7 days.',
          style: TextStyle(
            color: AppColors.textGrey,
            fontSize: 14,
          ),
        ),
        const SizedBox(height: 20),
        if (a != null) AdherenceCard(adherence: a),
        const SizedBox(height: 15),
        if (historyDoses.isEmpty)
          buildEmptyCard('No doses in the last 7 days.')
        else
          ...historyDoses.map((d) => buildDoseItem(d, showDay: true)),
      ],
    );
  }

  // PROFILE PAGE

  Future<void> editName() async {
    final name = await promptText(
      context,
      title: 'Personal Information',
      label: 'Full name',
      initial: session.user?.fullName,
      validator: (v) => (v == null || v.trim().isEmpty) ? 'Please enter your name' : null,
    );
    if (name == null) return;
    try {
      session.updateUser(await session.api.updateMe(fullName: name));
      if (mounted) setState(() {});
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget buildProfilePage() {
    final user = session.user;
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 10),
        const Text(
          'My Profile',
          style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.bold,
            color: AppColors.dark,
          ),
        ),
        const SizedBox(height: 30),
        Center(
          child: Column(
            children: [
              Container(
                width: 95,
                height: 95,
                decoration: const BoxDecoration(
                  color: AppColors.lightBlue,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.person,
                  size: 55,
                  color: AppColors.primary,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                user?.fullName ?? '',
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                  color: AppColors.dark,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Patient Account • ${user?.email ?? ''}',
                style: const TextStyle(
                  color: AppColors.textGrey,
                  fontSize: 14,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 35),
        profileOption(Icons.person_outline, 'Personal Information', editName),
        profileOption(Icons.medication_liquid_outlined, 'My Bottle',
            () => openPage(const DevicesPage())),
        profileOption(Icons.people_outline, 'My Caregivers',
            () => openPage(const CaregiversPage())),
        profileOption(Icons.privacy_tip_outlined, 'Privacy & camera',
            () => openPage(const PrivacyCameraPage())),
        profileOption(Icons.notifications_outlined, 'Notifications',
            () => openPage(const NotificationsPage())),
        profileOption(Icons.logout, 'Log Out', () => session.logout()),
      ],
    );
  }

  Widget profileOption(IconData icon, String title, VoidCallback onTap) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: ListTile(
        leading: Icon(
          icon,
          color: AppColors.primary,
        ),
        title: Text(
          title,
          style: const TextStyle(
            color: AppColors.dark,
            fontWeight: FontWeight.w500,
            fontSize: 14,
          ),
        ),
        trailing: const Icon(
          Icons.arrow_forward_ios,
          size: 15,
          color: AppColors.textGrey,
        ),
        onTap: onTap,
      ),
    );
  }
}

/// Adherence summary: share of doses taken, plus the counts behind it.
class AdherenceCard extends StatelessWidget {
  final Adherence adherence;
  final String title;
  const AdherenceCard({super.key, required this.adherence, this.title = 'Adherence (7 days)'});

  @override
  Widget build(BuildContext context) {
    final a = adherence;
    Widget count(String label, int value, Color color) => Column(
          children: [
            Text('$value',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
          ],
        );
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title,
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark)),
              const Spacer(),
              Text(
                a.adherencePercent == null ? '—' : '${a.adherencePercent!.round()}%',
                style: const TextStyle(
                    fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.primary),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              count('Taken', a.taken, statusColors(DoseStatus.taken).$2),
              count('Late', a.late, statusColors(DoseStatus.late).$2),
              count('Missed', a.missed, statusColors(DoseStatus.missed).$2),
              count('Skipped', a.skipped, statusColors(DoseStatus.skipped).$2),
            ],
          ),
        ],
      ),
    );
  }
}
