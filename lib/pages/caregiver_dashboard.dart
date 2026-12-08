import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import 'notifications_page.dart';
import 'patient_dashboard.dart' show AdherenceCard;

/// Home screen for caregiver accounts: the patients who added me.
class CaregiverDashboard extends StatefulWidget {
  const CaregiverDashboard({super.key});

  @override
  State<CaregiverDashboard> createState() => _CaregiverDashboardState();
}

class _CaregiverDashboardState extends State<CaregiverDashboard> {
  List<CareLink> patients = [];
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
      final links = await api.myPatients();
      final byPatient = <String, Adherence>{};
      await Future.wait(links.map((l) async {
        byPatient[l.person.id] = await api.patientAdherence(l.person.id);
      }));
      final count = await api.unreadCount();
      if (!mounted) return;
      setState(() {
        patients = links;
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      body: SafeArea(
        child: loading
            ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
            : error != null && patients.isEmpty
                ? ErrorRetry(error: error!, onRetry: load)
                : RefreshIndicator(
                    onRefresh: load,
                    child: ListView(
                      padding: const EdgeInsets.all(20),
                      children: [
                        Row(
                          children: [
                            const IconTile(Icons.medical_services_outlined),
                            const SizedBox(width: 10),
                            const Text('MediCue',
                                style: TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.bold, color: AppColors.dark)),
                            const Spacer(),
                            IconButton(
                              onPressed: () => openPage(const NotificationsPage()),
                              icon: Badge(
                                isLabelVisible: unread > 0,
                                label: Text('$unread'),
                                child: const Icon(Icons.notifications_none_rounded,
                                    color: AppColors.dark, size: 27),
                              ),
                            ),
                            IconButton(
                              tooltip: 'Log out',
                              onPressed: () => session.logout(),
                              icon: const Icon(Icons.logout, color: AppColors.dark),
                            ),
                          ],
                        ),
                        const SizedBox(height: 25),
                        Text(
                          'Hello, ${session.user?.firstName ?? ''} 👋',
                          style: const TextStyle(
                              fontSize: 23, fontWeight: FontWeight.bold, color: AppColors.dark),
                        ),
                        const SizedBox(height: 6),
                        const Text('The people you look after.',
                            style: TextStyle(fontSize: 14, color: AppColors.textGrey)),
                        const SizedBox(height: 25),
                        if (patients.isEmpty)
                          CardBox(
                            padding: const EdgeInsets.all(18),
                            child: Text(
                              'No patients yet. Ask your patient to add you as a caregiver '
                              'using your email: ${session.user?.email ?? ''}',
                              style: const TextStyle(color: AppColors.dark),
                            ),
                          ),
                        ...patients.map((link) {
                          final a = adherence[link.person.id];
                          return InkWell(
                            onTap: () => openPage(PatientDetailPage(patient: link.person)),
                            child: CardBox(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  const IconTile(Icons.person_outline),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(link.person.fullName,
                                            style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                                color: AppColors.dark)),
                                        const SizedBox(height: 3),
                                        Text(
                                          a == null
                                              ? link.person.email
                                              : '${a.missed} missed • ${a.taken + a.late} taken this week',
                                          style: const TextStyle(
                                              fontSize: 12, color: AppColors.textGrey),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    a?.adherencePercent == null
                                        ? '—'
                                        : '${a!.adherencePercent!.round()}%',
                                    style: const TextStyle(
                                        fontSize: 18,
                                        fontWeight: FontWeight.bold,
                                        color: AppColors.primary),
                                  ),
                                  const Icon(Icons.chevron_right, color: AppColors.textGrey),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ),
                  ),
      ),
    );
  }
}

/// One patient's day and week, as their caregiver sees it.
class PatientDetailPage extends StatefulWidget {
  final Person patient;
  const PatientDetailPage({super.key, required this.patient});

  @override
  State<PatientDetailPage> createState() => _PatientDetailPageState();
}

class _PatientDetailPageState extends State<PatientDetailPage> {
  List<Dose> today = [];
  Adherence? week;
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final id = widget.patient.id;
      final results = await Future.wait([
        session.api.patientDosesToday(id),
        session.api.patientAdherence(id),
      ]);
      if (!mounted) return;
      setState(() {
        today = results[0] as List<Dose>;
        week = results[1] as Adherence;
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

  @override
  Widget build(BuildContext context) {
    final p = widget.patient;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(p.fullName)),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : error != null
              ? ErrorRetry(error: error!, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      Text(
                        [p.email, if (p.phoneNumber != null) p.phoneNumber!].join(' • '),
                        style: const TextStyle(color: AppColors.textGrey),
                      ),
                      const SizedBox(height: 16),
                      if (week != null) AdherenceCard(adherence: week!),
                      const SizedBox(height: 16),
                      const Text('Today',
                          style: TextStyle(
                              fontSize: 18, fontWeight: FontWeight.bold, color: AppColors.dark)),
                      const SizedBox(height: 12),
                      if (today.isEmpty)
                        const CardBox(
                          padding: EdgeInsets.all(18),
                          child: Text('No doses today.', style: TextStyle(color: AppColors.dark)),
                        ),
                      ...today.map(
                        (d) => CardBox(
                          child: Row(
                            children: [
                              const IconTile(Icons.medication_outlined),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(d.medicineName,
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold, color: AppColors.dark)),
                                    Text(
                                      // Shown in this phone's time zone.
                                      [
                                        formatTime(d.scheduledAt),
                                        'Slot ${d.slotNumber}',
                                        if (d.takenAt != null) 'taken ${formatTime(d.takenAt!)}',
                                      ].join(' • '),
                                      style: const TextStyle(
                                          fontSize: 12, color: AppColors.textGrey),
                                    ),
                                    // Read-only: only the patient can confirm or see photos.
                                    if (DoseVerificationBadge.showsFor(d)) ...[
                                      const SizedBox(height: 6),
                                      DoseVerificationBadge(d),
                                      if (d.needsConfirmation)
                                        const Padding(
                                          padding: EdgeInsets.only(top: 4),
                                          child: Text(
                                            'Waiting for the patient to confirm in the app.',
                                            style: TextStyle(
                                                fontSize: 11, color: AppColors.textGrey),
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                              StatusBadge(d.status),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
    );
  }
}
