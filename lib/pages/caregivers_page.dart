import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/animations.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';

/// Patient side: the people who get an alert when I miss a dose.
class CaregiversPage extends StatefulWidget {
  const CaregiversPage({super.key});

  @override
  State<CaregiversPage> createState() => _CaregiversPageState();
}

class _CaregiversPageState extends State<CaregiversPage> {
  List<CareLink> links = [];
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
      final list = await session.api.myCaregivers();
      if (!mounted) return;
      setState(() {
        links = list;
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

  Future<void> add() async {
    final email = await promptText(
      context,
      title: tr('Invite a caregiver'),
      label: tr("Caregiver's email"),
      keyboardType: TextInputType.emailAddress,
      validator: emailValidator,
      action: tr('Send invite'),
      intro: Text(
        tr('They get an invite in the MediCue app. They see your doses only after they accept.'),
        style: const TextStyle(fontSize: 13, color: AppColors.textGrey),
      ),
    );
    if (email == null) return;
    try {
      final link = await session.api.addCaregiver(email);
      if (!mounted) return;
      showInfo(
        context,
        link.isPending
            ? tr('Invite sent to {name}. They need to accept it in their app.',
                {'name': link.person.fullName})
            : tr('{name} will be told if you miss a dose.', {'name': link.person.fullName}),
      );
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  final Set<String> saving = {};

  Future<void> setNotify(CareLink link, bool value) async {
    setState(() => saving.add(link.id));
    try {
      await session.api.setNotifyOnMissed(link.id, value);
      if (!mounted) return;
      showInfo(
          context,
          value
              ? tr('{name} will be alerted when you miss a dose.', {'name': link.person.fullName})
              : tr('{name} won’t get missed-dose alerts.', {'name': link.person.fullName}));
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving.remove(link.id));
    }
  }

  Future<void> remove(CareLink link) async {
    final ok = await confirmAction(
      context,
      title: link.isPending
          ? tr('Cancel the invite to {name}?', {'name': link.person.fullName})
          : tr('Remove {name}?', {'name': link.person.fullName}),
      message: link.isPending
          ? tr('You can invite them again later.')
          : tr('They will stop seeing your doses and getting alerts right away.'),
      action: link.isPending ? tr('Cancel invite') : tr('Remove'),
      destructive: true,
      icon: Icons.person_remove_outlined,
    );
    if (!ok) return;
    try {
      await session.api.removeCareLink(link.id);
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(tr('My Caregivers'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: add,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt),
        label: Text(tr('Invite caregiver')),
      ),
      body: loading
          ? const SkeletonList(count: 3)
          : error != null && links.isEmpty
              ? ErrorRetry(error: error!, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  color: AppColors.primary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 90),
                    children: [
                      Text(
                        tr('Caregivers can see your doses and adherence, and get an alert when '
                            'you miss a dose. They need a MediCue account and must accept your '
                            'invite first.'),
                        style: const TextStyle(color: AppColors.textGrey, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      if (links.isEmpty)
                        EmptyState(
                          icon: Icons.people_outline,
                          title: tr('No caregivers yet'),
                          message: tr('Invite a family member or nurse so someone has your back.'),
                          actionLabel: tr('Invite caregiver'),
                          onAction: add,
                        ),
                      for (final (i, link) in links.indexed)
                        FadeSlideIn(
                          key: ValueKey('cg-${link.id}'),
                          index: i,
                          child: CardBox(
                            padding: const EdgeInsetsDirectional.fromSTEB(14, 14, 6, 8),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    CircleAvatar(
                                      radius: 22,
                                      backgroundColor: AppColors.lightBlue,
                                      child: Text(
                                        link.person.fullName.isEmpty
                                            ? '?'
                                            : link.person.fullName[0].toUpperCase(),
                                        style: const TextStyle(
                                            fontWeight: FontWeight.bold,
                                            color: AppColors.primary),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(link.person.fullName,
                                              style: const TextStyle(
                                                  fontWeight: FontWeight.bold,
                                                  color: AppColors.dark)),
                                          Text(link.person.email,
                                              style: const TextStyle(
                                                  fontSize: 12, color: AppColors.textGrey)),
                                          if (link.isPending)
                                            Padding(
                                              padding: const EdgeInsets.only(top: 4),
                                              child: InfoChip(
                                                key: Key('pending-${link.id}'),
                                                label: tr('Waiting for them to accept'),
                                                icon: Icons.hourglass_top_rounded,
                                                colors: const (
                                                  Color(0xFFFFF4E5),
                                                  Color(0xFFD58B25),
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    IconButton(
                                      tooltip: link.isPending ? tr('Cancel invite') : tr('Remove'),
                                      onPressed: () => remove(link),
                                      icon: const Icon(Icons.close, color: AppColors.textGrey),
                                    ),
                                  ],
                                ),
                                SwitchListTile(
                                  key: Key('notify-switch-${link.id}'),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                                  dense: true,
                                  title: Text(tr('Alert them when I miss a dose'),
                                      style: const TextStyle(fontSize: 13, color: AppColors.dark)),
                                  value: link.notifyOnMissed,
                                  onChanged: saving.contains(link.id)
                                      ? null
                                      : (v) => setNotify(link, v),
                                ),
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
