import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/adherence_stats.dart';
import '../services/app_session.dart';
import '../widgets/adherence_progress.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dose_tile.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import 'report_page.dart';
import 'dose_history_page.dart';
import 'notifications_page.dart';
import 'patient_dashboard.dart' show AdherenceCard;
import 'profile_widgets.dart';
import '../widgets/phone_settings.dart';

/// Home screen for caregiver accounts: the patients who added me.
class CaregiverDashboard extends StatefulWidget {
  const CaregiverDashboard({super.key});

  @override
  State<CaregiverDashboard> createState() => _CaregiverDashboardState();
}

class _CaregiverDashboardState extends State<CaregiverDashboard> {
  List<CareLink> patients = [];

  /// Invites from patients waiting for me to accept or decline.
  List<CareLink> invites = [];
  final Set<String> answering = {};
  Map<String, Adherence> adherence = {};
  int unread = 0;
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
    session.push?.received.addListener(load); // a push arrived: refresh
  }

  @override
  void dispose() {
    session.push?.received.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final api = session.api;
      final results = await Future.wait([api.myPatients(), api.myInvites()]);
      final links = results[0];
      final pending = results[1];
      final byPatient = <String, Adherence>{};
      await Future.wait(
        links.map((l) async {
          byPatient[l.person.id] = await api.patientAdherence(l.person.id);
        }),
      );
      final count = await api.unreadCount();
      if (!mounted) return;
      setState(() {
        patients = links;
        invites = pending;
        adherence = byPatient;
        unread = count;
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

  Future<void> openPage(Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    if (mounted) await load();
  }

  Future<void> answerInvite(CareLink invite, bool accept) async {
    if (!accept) {
      final ok = await confirmAction(
        context,
        title: tr('Decline the invite from {name}?', {'name': invite.person.fullName}),
        message: tr('You won’t see their doses or get their alerts. They can invite you again.'),
        action: tr('Decline'),
        destructive: true,
        icon: Icons.person_remove_outlined,
      );
      if (!ok || !mounted) return;
    }
    setState(() => answering.add(invite.id));
    try {
      if (accept) {
        await session.api.acceptInvite(invite.id);
      } else {
        await session.api.removeCareLink(invite.id);
      }
      if (!mounted) return;
      showInfo(
        context,
        accept
            ? tr('You now look after {name}.', {'name': invite.person.fullName})
            : tr('Invite declined.'),
      );
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => answering.remove(invite.id));
    }
  }

  Widget _inviteCard(CareLink invite) {
    final busy = answering.contains(invite.id);
    final name = invite.person.fullName;
    return CardBox(
      key: Key('invite-${invite.id}'),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.lightBlue,
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.primary),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('{name} invited you', {'name': name}),
                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                    ),
                    Text(
                      invite.person.email,
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            tr('If you accept, you can see their doses and adherence and get an alert when '
                'they miss a dose.'),
            style: const TextStyle(fontSize: 13, color: AppColors.textGrey, height: 1.35),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: Key('decline-${invite.id}'),
                  onPressed: busy ? null : () => answerInvite(invite, false),
                  child: Text(tr('Decline')),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  key: Key('accept-${invite.id}'),
                  onPressed: busy ? null : () => answerInvite(invite, true),
                  child: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(tr('Accept')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  int get totalMissed => adherence.values.fold(0, (sum, a) => sum + a.missed);

  @override
  Widget build(BuildContext context) {
    final user = session.user;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child:
            loading
                ? const SkeletonList(count: 4, itemHeight: 84)
                : error != null && patients.isEmpty && invites.isEmpty
                ? ErrorRetry(error: error!, onRetry: load)
                : RefreshIndicator(
                  onRefresh: load,
                  color: AppColors.primary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(20),
                    children: [
                      Row(
                        children: [
                          const IconTile(Icons.medical_services_outlined),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'MediCue',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: AppColors.dark,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: tr('Notifications'),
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
                          const SizedBox(width: 4),
                          Tooltip(
                            message: tr('My profile'),
                            child: InkWell(
                              customBorder: const CircleBorder(),
                              onTap: () => openPage(CaregiverProfilePage(patients: patients)),
                              child: CircleAvatar(
                                radius: 19,
                                backgroundColor: AppColors.primary,
                                child: Text(
                                  (user?.fullName.trim().isNotEmpty ?? false)
                                      ? user!.fullName.trim()[0].toUpperCase()
                                      : '?',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 25),
                      FadeSlideIn(
                        child: Text(
                          tr('Hello, {name} 👋', {'name': user?.firstName ?? ''}),
                          style: const TextStyle(
                            fontSize: 23,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      FadeSlideIn(
                        index: 1,
                        child: Text(
                          patients.isEmpty
                              ? tr('The people you look after will show up here.')
                              : totalMissed == 0
                              ? tr('Everyone is on track this week.')
                              : tr('{doses} this week across your patients.', {
                                  'doses': trCount(totalMissed, '{n} missed dose', '{n} missed doses'),
                                }),
                          style: const TextStyle(fontSize: 14, color: AppColors.textGrey),
                        ),
                      ),
                      const SizedBox(height: 22),
                      if (invites.isNotEmpty) ...[
                        Text(
                          tr('Invites'),
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final invite in invites) _inviteCard(invite),
                        const SizedBox(height: 14),
                      ],
                      if (patients.isEmpty && invites.isEmpty)
                        EmptyState(
                          icon: Icons.people_outline,
                          title: tr('No patients yet'),
                          message:
                              tr('Ask your patient to invite you as a caregiver in MediCue '
                                  'using your email: {email}', {'email': user?.email ?? ''}),
                          actionLabel: tr('Copy my email'),
                          onAction: () {
                            Clipboard.setData(ClipboardData(text: user?.email ?? ''));
                            showInfo(context, tr('Email copied.'));
                          },
                        ),
                      for (final (i, link) in patients.indexed)
                        FadeSlideIn(
                          key: ValueKey('p-${link.id}'),
                          index: i + 2,
                          child: _patientCard(link),
                        ),
                    ],
                  ),
                ),
      ),
    );
  }

  Widget _patientCard(CareLink link) {
    final a = adherence[link.person.id];
    final percent = a?.adherencePercent;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: () => openPage(PatientDetailPage(link: link)),
        child: CardBox(
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Hero(
                tag: 'patient-${link.person.id}',
                child: CircleAvatar(
                  radius: 24,
                  backgroundColor: AppColors.lightBlue,
                  child: Text(
                    link.person.fullName.isEmpty ? '?' : link.person.fullName[0].toUpperCase(),
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      link.person.fullName,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      a == null
                          ? link.person.email
                          : tr('{missed} missed • {taken} taken this week', {'missed': a.missed, 'taken': a.taken + a.late}),
                      style: TextStyle(
                        fontSize: 12,
                        color:
                            (a?.missed ?? 0) > 0
                                ? statusColors(DoseStatus.missed).$2
                                : AppColors.textGrey,
                      ),
                    ),
                    if (!link.notifyOnMissed)
                      Padding(
                        padding: EdgeInsets.only(top: 3),
                        child: Text(
                          tr('Missed-dose alerts off'),
                          style: TextStyle(fontSize: 11, color: AppColors.textGrey),
                        ),
                      ),
                  ],
                ),
              ),
              ProgressRing(
                value: (percent ?? 0) / 100,
                size: 50,
                stroke: 5,
                center: Text(
                  percent == null ? '—' : '${percent.round()}%',
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
              ),
              const Icon(Icons.chevron_right, color: AppColors.textGrey),
            ],
          ),
        ),
      ),
    );
  }
}

/// One patient, as their caregiver sees it: today, the full history, and
/// the missed-dose alert switch for this link.
class PatientDetailPage extends StatefulWidget {
  final CareLink link;
  const PatientDetailPage({super.key, required this.link});

  @override
  State<PatientDetailPage> createState() => _PatientDetailPageState();
}

class _PatientDetailPageState extends State<PatientDetailPage> {
  List<Dose> today = [];
  Adherence? week;

  /// Weekly % and streaks from the last 30 days; null if they didn't load.
  AdherenceStats? progress;
  bool loading = true;
  Object? error;
  late bool notify = widget.link.notifyOnMissed;
  bool savingNotify = false;

  Person get patient => widget.link.person;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final id = patient.id;
      final results = await Future.wait([
        session.api.patientDosesToday(id),
        session.api.patientAdherence(id),
      ]);
      AdherenceStats? stats;
      try {
        final monthAgo = dateOnly(DateTime.now()).subtract(const Duration(days: 29));
        final history = await session.api.patientDoses(id, from: monthAgo);
        final byId = {for (final d in history) d.id: d, for (final d in results[0] as List<Dose>) d.id: d};
        stats = AdherenceStats.fromDoses(byId.values);
      } catch (_) {
        // Optional: the page works without it.
      }
      if (!mounted) return;
      setState(() {
        today = (results[0] as List<Dose>)..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
        week = results[1] as Adherence;
        progress = stats;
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

  Future<void> setNotify(bool value) async {
    setState(() {
      notify = value;
      savingNotify = true;
    });
    try {
      await session.api.setNotifyOnMissed(widget.link.id, value);
      if (mounted) {
        showInfo(
          context,
          value
              ? tr('You will be alerted when {name} misses a dose.', {'name': patient.fullName})
              : tr('Missed-dose alerts for {name} are off.', {'name': patient.fullName}),
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => notify = !value);
      showError(context, e);
    } finally {
      if (mounted) setState(() => savingNotify = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
          title: Text(patient.fullName),
          actions: [
            IconButton(
              tooltip: tr('Report'),
              icon: const Icon(Icons.description_outlined),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ReportPage(
                    patientName: patient.fullName,
                    madeBy: session.user?.fullName,
                    loadDoses: (from, to) =>
                        session.api.patientDoses(patient.id, from: from, to: to),
                    loadAdherence: (from, to) =>
                        session.api.patientAdherence(patient.id, from: from, to: to),
                  ),
                ),
              ),
            ),
          ],
          bottom: TabBar(
            labelColor: AppColors.primary,
            unselectedLabelColor: AppColors.textGrey,
            indicatorColor: AppColors.primary,
            indicatorSize: TabBarIndicatorSize.label,
            tabs: [Tab(text: tr('Today')), Tab(text: tr('History'))],
          ),
        ),
        body: TabBarView(
          children: [
            _todayTab(),
            DoseHistoryView(
              loadDoses: (from, to) => session.api.patientDoses(patient.id, from: from, to: to),
              loadAdherence:
                  (from, to) => session.api.patientAdherence(patient.id, from: from, to: to),
              doseTile: (d) => DoseTile(d, caregiverView: true),
            ),
          ],
        ),
      ),
    );
  }

  Widget _todayTab() {
    if (loading) return const SkeletonList(count: 4);
    if (error != null) return ErrorRetry(error: error!, onRetry: load);
    final p = patient;
    return RefreshIndicator(
      onRefresh: load,
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(20),
        children: [
          FadeSlideIn(
            child: CardBox(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      Hero(
                        tag: 'patient-${p.id}',
                        child: CircleAvatar(
                          radius: 24,
                          backgroundColor: AppColors.lightBlue,
                          child: Text(
                            p.fullName.isEmpty ? '?' : p.fullName[0].toUpperCase(),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: AppColors.primary,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              p.email,
                              style: const TextStyle(
                                color: AppColors.dark,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (p.phoneNumber != null)
                              Text(
                                p.phoneNumber!,
                                style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                              ),
                            if (p.timezone != null)
                              Text(
                                tr('Time zone: {tz}', {'tz': p.timezone}),
                                style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    key: const Key('notify-on-missed-switch'),
                    contentPadding: EdgeInsets.zero,
                    secondary: Icon(
                      notify
                          ? Icons.notifications_active_outlined
                          : Icons.notifications_off_outlined,
                      color: notify ? AppColors.primary : AppColors.textGrey,
                    ),
                    title: Text(
                      tr('Missed-dose alerts'),
                      style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
                    ),
                    subtitle: Text(
                      notify
                          ? tr('You get an alert when {name} misses a dose.', {'name': p.fullName})
                          : tr('You won’t be alerted about missed doses.'),
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                    value: notify,
                    onChanged: savingNotify ? null : setNotify,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          if (progress != null)
            FadeSlideIn(
              index: 1,
              child: Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: WeeklyProgressCard(stats: progress!, patientName: patient.fullName),
              ),
            ),
          if (week != null) FadeSlideIn(index: 1, child: AdherenceCard(adherence: week!)),
          const SizedBox(height: 10),
          const SectionHeader('Today'),
          const SizedBox(height: 8),
          if (today.isEmpty)
            EmptyState(
              icon: Icons.event_available_outlined,
              title: tr('No doses today'),
              compact: true,
            ),
          for (final (i, d) in today.indexed)
            FadeSlideIn(
              key: ValueKey('t-${d.id}'),
              index: i + 2,
              child: DoseTile(d, caregiverView: true),
            ),
        ],
      ),
    );
  }
}

/// The caregiver's own profile: personal info, alert switches per patient,
/// how patients connect, log out and delete account.
class CaregiverProfilePage extends StatefulWidget {
  final List<CareLink> patients;
  const CaregiverProfilePage({super.key, required this.patients});

  @override
  State<CaregiverProfilePage> createState() => _CaregiverProfilePageState();
}

class _CaregiverProfilePageState extends State<CaregiverProfilePage> {
  late final Map<String, bool> notify = {for (final l in widget.patients) l.id: l.notifyOnMissed};
  final Set<String> saving = {};

  Future<void> toggle(CareLink link, bool value) async {
    setState(() {
      notify[link.id] = value;
      saving.add(link.id);
    });
    try {
      await session.api.setNotifyOnMissed(link.id, value);
    } catch (e) {
      if (!mounted) return;
      setState(() => notify[link.id] = !value);
      showError(context, e);
    } finally {
      if (mounted) setState(() => saving.remove(link.id));
    }
  }

  Future<void> stopCaring(CareLink link) async {
    final ok = await confirmAction(
      context,
      title: tr('Stop following {name}?', {'name': link.person.fullName}),
      message: tr('You will no longer see their doses or get alerts. They can add you again later.'),
      action: tr('Stop'),
      destructive: true,
      icon: Icons.link_off,
    );
    if (!ok) return;
    try {
      await session.api.removeCareLink(link.id);
      if (!mounted) return;
      showInfo(context, tr('You no longer follow {name}.', {'name': link.person.fullName}));
      Navigator.pop(context);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = session.user;
    final alertsOn = notify.values.where((v) => v).length;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('My Profile'))),
      body: ListenableBuilder(
        listenable: session,
        builder:
            (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
              children: [
                ProfileHeader(
                  name: session.user?.fullName ?? '',
                  subtitle: tr('Caregiver account • {email}', {'email': user?.email ?? ''}),
                  stats: [('Patients', '${widget.patients.length}'), ('Alerts on', '$alertsOn')],
                ),
                const SizedBox(height: 22),
                FadeSlideIn(
                  child: ProfileOption(
                    Icons.person_outline,
                    'Personal information',
                    () => showPersonalInfoSheet(context),
                  ),
                ),
                FadeSlideIn(
                  index: 1,
                  child: ProfileOption(
                    Icons.notifications_outlined,
                    'Notifications',
                    () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const NotificationsPage()),
                    ),
                  ),
                ),
                FadeSlideIn(
                  index: 2,
                  child: ProfileOption(
                    Icons.share_outlined,
                    'How patients invite me',
                    () {
                      Clipboard.setData(ClipboardData(text: user?.email ?? ''));
                      showInfo(context, tr('Email copied. Patients invite you under My Caregivers.'));
                    },
                    subtitle: tr('Tap to copy {email}', {'email': user?.email ?? tr('your email')}),
                  ),
                ),
                if (widget.patients.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  const SectionHeader('Missed-dose alerts'),
                  const SizedBox(height: 8),
                  CardBox(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    child: Column(
                      children: [
                        for (final (i, link) in widget.patients.indexed) ...[
                          if (i > 0) const Divider(height: 1),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              link.person.fullName,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                                color: AppColors.dark,
                              ),
                            ),
                            subtitle: Text(
                              link.person.email,
                              style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                            ),
                            value: notify[link.id] ?? true,
                            onChanged: saving.contains(link.id) ? null : (v) => toggle(link, v),
                            secondary: IconButton(
                              tooltip: tr('Stop following'),
                              onPressed: () => stopCaring(link),
                              icon: const Icon(Icons.link_off, color: AppColors.textGrey),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                ProfileOption(
                  Icons.translate_rounded,
                  'Language and text size',
                  () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const AppearancePage()),
                  ),
                ),
                const AccountActions(),
              ],
            ),
      ),
    );
  }
}
