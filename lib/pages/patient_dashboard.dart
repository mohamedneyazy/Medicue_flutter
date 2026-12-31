import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/adherence_stats.dart';
import '../services/app_prefs.dart';
import '../services/app_session.dart';
import '../widgets/adherence_progress.dart';
import '../widgets/animations.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dose_tile.dart';
import '../widgets/phone_settings.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import 'add_medicine_page.dart';
import 'caregivers_page.dart';
import 'chat_page.dart';
import 'devices_page.dart';
import 'dose_history_page.dart';
import 'dose_photos_page.dart';
import 'medicine_details_page.dart';
import 'notifications_page.dart';
import 'report_page.dart';
import 'privacy_camera_page.dart';
import 'profile_widgets.dart';
import 'settings_page.dart';
import '../l10n/tr.dart';

class PatientDashboard extends StatefulWidget {
  const PatientDashboard({super.key});

  @override
  State<PatientDashboard> createState() => _PatientDashboardState();
}

class _PatientDashboardState extends State<PatientDashboard> with WidgetsBindingObserver {
  int selectedIndex = 0;

  // Data from the backend
  List<Dose> todayDoses = [];
  List<Medicine> medicines = [];
  List<Medicine> stoppedMedicines = [];
  List<Schedule> schedules = [];

  /// The last 30 days, newest first (streak, week strip, doses to confirm).
  List<Dose> historyDoses = [];
  int unread = 0;

  bool loading = true;
  Object? loadError;
  final Set<String> busyDoses = {};

  /// Bumped after every reload so the History tab reloads too.
  int reloads = 0;
  bool showStopped = false;

  /// Keeps "In 5 min" and "Due now" honest while the screen is open.
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    loadAll();
    session.push?.received.addListener(loadAll); // a push arrived: refresh
    WidgetsBinding.instance.addObserver(this);
    // The next-dose card counts down in words worked out at build time, so
    // without this it stays at "In 5 min" until something else rebuilds.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back after the phone was locked: the doses, the counts and the
    // countdown are all as old as the moment it was locked. A patient reading
    // "In 5 min" an hour later can take a dose the bottle already recorded.
    if (state == AppLifecycleState.resumed) loadAll();
  }

  @override
  void dispose() {
    _tick?.cancel();
    WidgetsBinding.instance.removeObserver(this);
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
      final monthAgo = dateOnly(DateTime.now()).subtract(const Duration(days: 29));
      final results = await Future.wait([
        api.dosesToday(),
        api.medicines(includeArchived: true),
        api.schedules(),
        api.doses(from: monthAgo),
        api.unreadCount(),
      ]);
      if (!mounted) return;
      final allMedicines = results[1] as List<Medicine>;
      setState(() {
        todayDoses =
            (results[0] as List<Dose>)..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        medicines = allMedicines.where((m) => m.isActive).toList();
        stoppedMedicines =
            allMedicines.where((m) => !m.isActive).toList()..sort(
              (a, b) => (b.archivedAt ?? DateTime(0)).compareTo(a.archivedAt ?? DateTime(0)),
            );
        schedules = results[2] as List<Schedule>;
        historyDoses =
            (results[3] as List<Dose>)..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
        unread = results[4] as int;
        loading = false;
        reloads++;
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
    final weekAgo = dateOnly(DateTime.now()).subtract(const Duration(days: 7));
    final byId = <String, Dose>{
      for (final d in historyDoses)
        if (d.needsConfirmation && !d.scheduledAt.toLocal().isBefore(weekAgo)) d.id: d,
      for (final d in todayDoses)
        if (d.needsConfirmation) d.id: d,
    };
    return byId.values.toList()..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
  }

  /// All doses we know of, by local day (today's list wins over history).
  Map<DateTime, List<Dose>> get dosesByDay {
    final byId = <String, Dose>{for (final d in historyDoses) d.id: d};
    for (final d in todayDoses) {
      byId[d.id] = d;
    }
    final out = <DateTime, List<Dose>>{};
    for (final d in byId.values) {
      out.putIfAbsent(dateOnly(d.scheduledAt.toLocal()), () => []).add(d);
    }
    return out;
  }

  /// Days in a row with every finished dose taken (see [AdherenceStats]).
  int get streak => AdherenceStats.fromDoses(dosesByDay.values.expand((d) => d)).streak;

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
      celebrateDoseTaken(
        context,
        message: updated.status == DoseStatus.late ? tr('Taken (late)') : tr('Dose taken!'),
      );
      await loadAll();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busyDoses.remove(dose.id));
    }
  }

  Future<void> skip(Dose dose) async {
    final ok = await confirmAction(
      context,
      title: tr('Skip this dose?'),
      message: tr('It will be recorded as skipped in your history.'),
      action: tr('Skip'),
    );
    if (!ok || !mounted) return;
    setState(() => busyDoses.add(dose.id));
    try {
      await session.api.skipDose(dose.id);
      if (!mounted) return;
      showInfo(context, tr('Dose skipped.'));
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
      MaterialPageRoute(builder: (context) => const AddMedicinePage()),
    );
    if (!mounted) return;
    if (added == true) {
      showInfo(context, tr('Medicine added successfully!'));
      await loadAll();
    }
  }

  Future<void> openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await loadAll();
  }

  void changePage(int index) => setState(() => selectedIndex = index);

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (loading) {
      body = const SkeletonList(count: 5);
    } else if (loadError != null && todayDoses.isEmpty && medicines.isEmpty) {
      body = ErrorRetry(error: loadError!, onRetry: loadAll);
    } else if (selectedIndex == 2) {
      body = buildHistoryPage();
    } else {
      body = RefreshIndicator(
        onRefresh: loadAll,
        color: AppColors.primary,
        child:
            [
              buildHomePage,
              buildMedicinesPage,
              buildHistoryPage,
              buildProfilePage,
            ][selectedIndex](),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 280),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder:
              (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, 0.02),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
          child: KeyedSubtree(key: ValueKey('tab-$selectedIndex-$loading'), child: body),
        ),
      ),
      floatingActionButton:
          selectedIndex == 1 && !loading
              ? FloatingActionButton.extended(
                onPressed: openAddMedicinePage,
                backgroundColor: AppColors.primary,
                foregroundColor: Colors.white,
                icon: const Icon(Icons.add),
                label: Text(tr('Add medicine')),
              )
              : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: changePage,
        backgroundColor: Colors.white,
        indicatorColor: AppColors.lightBlue,
        destinations: [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home_rounded, color: AppColors.primary),
            label: tr('Home'),
          ),
          NavigationDestination(
            icon: Icon(Icons.medication_outlined),
            selectedIcon: Icon(Icons.medication_rounded, color: AppColors.primary),
            label: tr('Medicines'),
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights_rounded, color: AppColors.primary),
            label: tr('History'),
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            selectedIcon: Icon(Icons.person_rounded, color: AppColors.primary),
            label: tr('Profile'),
          ),
        ],
      ),
    );
  }

  // HOME PAGE

  String get greeting {
    final hour = DateTime.now().hour;
    if (hour < 12) return tr('Good morning');
    if (hour < 18) return tr('Good afternoon');
    return tr('Good evening');
  }

  Widget buildHomePage() {
    final next = todayDoses.where((d) => d.isPending).firstOrNull;
    var i = 0;
    Widget enter(Widget child) => FadeSlideIn(index: i++, child: child);

    return SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          buildHeader(),
          const SizedBox(height: 22),
          enter(
            Text(
              tr('{greeting}, {name} 👋', {'greeting': greeting, 'name': session.user?.firstName ?? ''}),
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.bold,
                color: AppColors.dark,
              ),
            ),
          ),
          const SizedBox(height: 6),
          enter(
            Text(
              todayDoses.isNotEmpty && remainingCount == 0
                  ? tr('All done for today. Nicely done!')
                  : tr('Let’s keep your health on track today.'),
              style: const TextStyle(fontSize: 14, color: AppColors.textGrey),
            ),
          ),
          const SizedBox(height: 22),
          enter(buildProgressCard()),
          const SizedBox(height: 14),
          enter(buildAskCard()),
          const SizedBox(height: 14),
          enter(buildWeekStrip()),
          const SizedBox(height: 14),
          enter(
            WeeklyProgressCard(
              stats: AdherenceStats.fromDoses(dosesByDay.values.expand((d) => d)),
              onTap: () => changePage(2),
            ),
          ),
          const SizedBox(height: 24),
          if (dosesToConfirm.isNotEmpty) ...[
            sectionTitle('Please Confirm'),
            const SizedBox(height: 12),
            ...dosesToConfirm.map(
              (d) => FadeSlideIn(
                key: ValueKey('confirm-${d.id}'),
                child: ConfirmDoseCard(
                  dose: d,
                  busy: busyDoses.contains(d.id),
                  onAnswer: (taken) => answerConfirmation(d, taken),
                  onSeePhoto: () => openPhotos(d),
                ),
              ),
            ),
            const SizedBox(height: 15),
          ],
          sectionTitle('Next Medication'),
          const SizedBox(height: 12),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 350),
            transitionBuilder:
                (child, a) => FadeTransition(
                  opacity: a,
                  child: ScaleTransition(
                    scale: Tween(begin: 0.96, end: 1.0).animate(a),
                    child: child,
                  ),
                ),
            child: KeyedSubtree(
              key: ValueKey(next?.id ?? (todayDoses.isEmpty ? tr('empty') : tr('done'))),
              child:
                  todayDoses.isEmpty
                      ? (medicines.isEmpty
                          ? EmptyState(
                            icon: Icons.medication_outlined,
                            title: tr('Add your first medicine'),
                            message: tr('Set it up once and MediCue reminds you at the right time.'),
                            actionLabel: tr('Add medicine'),
                            onAction: openAddMedicinePage,
                            compact: true,
                          )
                          : EmptyState(
                            icon: Icons.event_available_outlined,
                            title: tr('No doses scheduled for today'),
                            message: tr('Enjoy your day!'),
                            compact: true,
                          ))
                      : next == null
                      ? buildAllDoneCard()
                      : buildNextMedication(next),
            ),
          ),
          const SizedBox(height: 24),
          sectionTitle('Today’s Medicines'),
          const SizedBox(height: 12),
          if (todayDoses.isEmpty)
            buildEmptyCard('Nothing for today.')
          else
            for (final (n, d) in todayDoses.indexed)
              FadeSlideIn(key: ValueKey('today-${d.id}'), index: n, child: buildDoseItem(d)),
          const SizedBox(height: 24),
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
        // The logo carries the name, so it replaces the old icon and "MediCue"
        // text. Flexible, or at the larger text sizes the row ran off the edge
        // of a small screen and took the notification bell with it.
        Flexible(
          child: Image.asset(
            'assets/images/medicue_logo.png',
            height: 42,
            fit: BoxFit.contain,
            alignment: AlignmentDirectional.centerStart,
            semanticLabel: tr('MediCue'),
          ),
        ),
        IconButton(
          tooltip: tr('Notifications'),
          onPressed: () => openPage(const NotificationsPage()),
          icon: Badge(
            isLabelVisible: unread > 0,
            label: Text('$unread'),
            child: const Icon(Icons.notifications_none_rounded, color: AppColors.dark, size: 27),
          ),
        ),
      ],
    );
  }

  // ASK MEDICUE

  Widget buildAskCard() => Pressable(
    onTap: () => openPage(const ChatPage()),
    child: CardBox(
      margin: EdgeInsets.zero,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          const IconTile(Icons.chat_bubble_outline_rounded),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('Ask MediCue'),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  tr('About your doses and medicines'),
                  style: const TextStyle(fontSize: 13, color: AppColors.textGrey),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: AppColors.textGrey),
        ],
      ),
    ),
  );

  // DAILY PROGRESS

  Widget buildProgressCard() {
    final progress = todayDoses.isEmpty ? 0.0 : takenCount / todayDoses.length;
    final days = streak;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.primary, Color(0xFF087F91)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: AppColors.primary.withValues(alpha: 0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr('Today’s Progress'),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
              if (days > 0)
                Flexible(
                  child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    tr('🔥 {days}-day streak', {'days': days}),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            children: [
              ProgressRing(
                value: progress,
                size: 90,
                stroke: 9,
                color: Colors.white,
                trackColor: Colors.white.withValues(alpha: 0.25),
                center: CountUpText(
                  (progress * 100).round(),
                  suffix: '%',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(width: 25),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('{taken} of {total} doses', {'taken': takenCount, 'total': todayDoses.length}),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 19,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      trCount(remainingCount, '{n} medication remaining', '{n} medications remaining'),
                      style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13),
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

  /// The last 7 days as dots: green all taken, amber partly, red missed.
  Widget buildWeekStrip() {
    final byDay = dosesByDay;
    final today = dateOnly(DateTime.now());
    return GestureDetector(
      onTap: () => changePage(2),
      child: CardBox(
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (var back = 6; back >= 0; back--)
              () {
                final day = daysBack(today, back);
                final list = byDay[day] ?? const <Dose>[];
                final finished = list.where((d) => !d.isPending).toList();
                final done = finished.where((d) => d.isDone).length;
                final Color color;
                final IconData? icon;
                if (finished.isEmpty) {
                  color = AppColors.border;
                  icon = null;
                } else if (done == finished.length) {
                  color = const Color(0xFF2BC48A);
                  icon = Icons.check_rounded;
                } else if (done > 0) {
                  color = const Color(0xFFF0B04A);
                  icon = Icons.remove_rounded;
                } else {
                  color = const Color(0xFFE2635F);
                  icon = Icons.close_rounded;
                }
                final isToday = back == 0;
                return Column(
                  children: [
                    Text(
                      weekdayInitials[day.weekday - 1],
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: isToday ? FontWeight.bold : FontWeight.w500,
                        color: isToday ? AppColors.primary : AppColors.textGrey,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TweenAnimationBuilder<double>(
                      tween: Tween(begin: 0, end: 1),
                      duration: Duration(milliseconds: 350 + (6 - back) * 70),
                      curve: Curves.easeOutBack,
                      builder: (context, s, child) => Transform.scale(scale: s, child: child),
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                          border: isToday ? Border.all(color: AppColors.primary, width: 2) : null,
                        ),
                        child: icon == null ? null : Icon(icon, size: 17, color: Colors.white),
                      ),
                    ),
                  ],
                );
              }(),
          ],
        ),
      ),
    );
  }

  // NEXT MEDICATION

  String dueText(Dose dose) {
    final diff = dose.scheduledAt.difference(DateTime.now().toUtc());
    if (diff.inMinutes <= 0) return tr('Due now • take by {time}', {'time': formatTime(dose.windowEnd)});
    if (diff.inMinutes < 60) return tr('In {n} min', {'n': diff.inMinutes});
    final h = diff.inHours;
    final m = diff.inMinutes % 60;
    return m == 0 ? tr('In {h} h', {'h': h}) : tr('In {h} h {m} min', {'h': h, 'm': m});
  }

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
                      tr('Bottle slot {slot} • {due}', {'slot': dose.slotNumber, 'due': dueText(dose)}),
                      style: const TextStyle(fontSize: 13, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.access_time, color: AppColors.primary, size: 18),
              const SizedBox(width: 5),
              Text(
                formatTime(dose.scheduledAt),
                style: const TextStyle(color: AppColors.dark, fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: busy ? null : () => markAsTaken(dose),
                  icon:
                      busy
                          ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                          : const Icon(Icons.check_circle_outline),
                  label: Text(tr('Mark as Taken')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(onPressed: busy ? null : () => skip(dose), child: Text(tr('Skip'))),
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
        gradient: const LinearGradient(
          colors: [Color(0xFFE9F9F1), Color(0xFFF4FCF8)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFBFEBD5)),
      ),
      child: Row(
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.4, end: 1),
            duration: const Duration(milliseconds: 800),
            curve: Curves.elasticOut,
            builder: (context, s, child) => Transform.scale(scale: s, child: child),
            child: const Icon(Icons.verified_rounded, color: Color(0xFF239B68), size: 38),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              tr('Great job! You have completed all your medications for today.'),
              style: TextStyle(color: AppColors.dark, fontWeight: FontWeight.w600),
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
          Expanded(child: Text(tr(text), style: const TextStyle(color: AppColors.dark))),
        ],
      ),
    );
  }

  // DOSE ITEM

  Widget buildDoseItem(Dose dose, {bool showDay = false}) =>
      DoseTile(dose, showDay: showDay, onSeePhoto: () => openPhotos(dose));

  // QUICK ACCESS

  Widget buildQuickAccess() {
    final items = [
      (Icons.calendar_month_outlined, 'My Schedule', () => changePage(1)),
      (Icons.insights_outlined, 'Dose History', () => changePage(2)),
      (Icons.people_outline, 'Caregivers', () => openPage(const CaregiversPage())),
      (Icons.medication_liquid_outlined, 'My Bottle', () => openPage(const DevicesPage())),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 2.5,
      children: [for (final (icon, title, onTap) in items) quickAccessItem(icon, title, onTap)],
    );
  }

  Widget quickAccessItem(IconData icon, String title, VoidCallback onTap) {
    return Pressable(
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
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: AppColors.lightBlue,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icon, color: AppColors.primary, size: 19),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                tr(title),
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

  Widget sectionTitle(String title) => SectionHeader(title);

  // MEDICINES PAGE

  String scheduleText(Medicine medicine) {
    final active = schedules.where((s) => s.medicineId == medicine.id && s.isActive).toList();
    if (active.isEmpty) return tr('No reminders set');
    return active
        .map((s) {
          final times = s.times.map(formatHhMm).join(appPrefs.isArabic ? '، ' : ', ');
          final until =
              s.endDate == null
                  ? ''
                  : s.hasEnded
                  ? ' • ${tr('course ended')}'
                  : ' • ${tr('until {day}', {'day': dayLabel(s.endDate!)})}';
          return '${tr('{repeat} at {times}', {'repeat': repeatLabel(s), 'times': times})}$until';
        })
        .join('\n');
  }

  Future<void> openMedicine(Medicine medicine) async {
    final stopped = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => MedicineDetailsPage(medicine: medicine)),
    );
    if (!mounted) return;
    await loadAll();
    if (stopped == true) setState(() => showStopped = true);
  }

  Widget medicineCard(Medicine medicine, {required bool stopped}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => openMedicine(medicine),
        child: CardBox(
          margin: EdgeInsets.zero,
          child: Row(
            children: [
              Hero(
                tag: medicineHeroTag(medicine.id),
                child: IconTile(
                  stopped ? Icons.medication_outlined : Icons.medication_rounded,
                  color: stopped ? AppColors.textGrey : AppColors.primary,
                  background: stopped ? const Color(0xFFF0F2F5) : AppColors.lightBlue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      medicine.name,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: stopped ? AppColors.textGrey : AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      [
                        tr('{n} per dose', {'n': medicine.pillsPerDose}),
                        if (medicine.notes != null && medicine.notes!.isNotEmpty) trNotes(medicine.notes!),
                      ].join(' • '),
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      stopped
                          ? (medicine.archivedAt == null
                              ? tr('Stopped • history kept')
                              : tr('Stopped {day} • history kept',
                                  {'day': dayLabel(medicine.archivedAt!.toLocal())}))
                          : scheduleText(medicine),
                      style: TextStyle(
                        fontSize: 12,
                        color: stopped ? AppColors.textGrey : AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textGrey),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildMedicinesPage() {
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 100),
      children: [
        const SizedBox(height: 10),
        Text(
          tr('My Medicines'),
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.dark),
        ),
        const SizedBox(height: 8),
        Text(
          tr('Tap a medicine to see its details, edit it or change its reminders.'),
          style: TextStyle(color: AppColors.textGrey, fontSize: 14),
        ),
        const SizedBox(height: 22),
        if (medicines.isEmpty)
          EmptyState(
            icon: Icons.medication_outlined,
            title: tr('No medicines yet'),
            message: tr('Add a medicine to start getting reminders from your bottle.'),
            actionLabel: tr('Add medicine'),
            onAction: openAddMedicinePage,
          ),
        for (final (i, m) in medicines.indexed)
          FadeSlideIn(
            key: ValueKey('med-${m.id}'),
            index: i,
            child: medicineCard(m, stopped: false),
          ),
        if (stoppedMedicines.isNotEmpty) ...[
          const SizedBox(height: 12),
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => setState(() => showStopped = !showStopped),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              child: Row(
                children: [
                  const Icon(Icons.inventory_2_outlined, color: AppColors.textGrey, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr('Stopped medicines ({n})', {'n': stoppedMedicines.length}),
                      style: const TextStyle(
                        fontWeight: FontWeight.w600,
                        color: AppColors.textGrey,
                      ),
                    ),
                  ),
                  AnimatedRotation(
                    turns: showStopped ? 0.5 : 0,
                    duration: const Duration(milliseconds: 250),
                    child: const Icon(Icons.expand_more, color: AppColors.textGrey),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child:
                showStopped
                    ? Column(
                      children: [
                        for (final (i, m) in stoppedMedicines.indexed)
                          FadeSlideIn(
                            key: ValueKey('stopped-${m.id}'),
                            index: i,
                            child: medicineCard(m, stopped: true),
                          ),
                      ],
                    )
                    : const SizedBox(width: double.infinity),
          ),
        ],
      ],
    );
  }

  // HISTORY PAGE

  Widget buildHistoryPage() {
    return DoseHistoryView(
      reloadSignal: reloads,
      loadDoses: (from, to) => session.api.doses(from: from, to: to),
      loadAdherence: (from, to) => session.api.adherence(from: from, to: to),
      doseTile: buildDoseItem,
      header: [
        SizedBox(height: 10),
        Text(
          tr('Dose History'),
          style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppColors.dark),
        ),
        SizedBox(height: 6),
        Text(
          tr('Pick a period, filter by status, or tap a medicine.'),
          style: TextStyle(color: AppColors.textGrey, fontSize: 14),
        ),
        SizedBox(height: 16),
      ],
    );
  }

  // PROFILE PAGE

  Future<void> editPersonalInfo() async {
    await showPersonalInfoSheet(context);
    if (mounted) setState(() {});
  }

  Widget buildProfilePage() {
    final user = session.user;
    final options = [
      ProfileOption(Icons.person_outline, 'Personal information', editPersonalInfo),
      ProfileOption(
        Icons.tune_rounded,
        'Reminder & bottle settings',
        () => openPage(const SettingsPage()),
      ),
      ProfileOption(
        Icons.medication_liquid_outlined,
        'My Bottle',
        () => openPage(const DevicesPage()),
      ),
      ProfileOption(Icons.people_outline, 'My Caregivers', () => openPage(const CaregiversPage())),
      ProfileOption(
        Icons.description_outlined,
        'Report for my doctor',
        () => openPage(
          ReportPage(
            patientName: session.user?.fullName ?? '',
            loadDoses: (from, to) => session.api.doses(from: from, to: to),
            loadAdherence: (from, to) => session.api.adherence(from: from, to: to),
          ),
        ),
      ),
      ProfileOption(
        Icons.translate_rounded,
        'Language and text size',
        () => openPage(const AppearancePage()),
      ),
      ProfileOption(
        Icons.privacy_tip_outlined,
        'Privacy & camera',
        () => openPage(const PrivacyCameraPage()),
      ),
      ProfileOption(
        Icons.notifications_outlined,
        'Notifications',
        () => openPage(const NotificationsPage()),
      ),
    ];
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(20),
      children: [
        ProfileHeader(
          name: user?.fullName ?? '',
          subtitle: tr('Patient account • {email}', {'email': user?.email ?? ''}),
          stats: [
            ('Medicines', '${medicines.length}'),
            ('Streak', tr('{n} d', {'n': streak})),
            ('Today', '$takenCount/${todayDoses.length}'),
          ],
        ),
        const SizedBox(height: 22),
        for (final (i, o) in options.indexed) FadeSlideIn(index: i, child: o),
        const SizedBox(height: 10),
        const AccountActions(),
      ],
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
    Widget count(String label, int value, Color color) => Expanded(
      child: Column(
      children: [
        CountUpText(
          value,
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color),
        ),
        const SizedBox(height: 2),
        Text(
          tr(label),
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
        ),
      ],
      ),
    );
    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              ProgressRing(
                value: (a.adherencePercent ?? 0) / 100,
                size: 54,
                stroke: 6,
                center: Text(
                  a.adherencePercent == null ? '—' : '${a.adherencePercent!.round()}%',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  tr(title),
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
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
