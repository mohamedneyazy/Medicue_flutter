import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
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
      title: 'Add a caregiver',
      label: "Caregiver's email",
      keyboardType: TextInputType.emailAddress,
      validator: emailValidator,
      action: 'Add',
    );
    if (email == null) return;
    try {
      final link = await session.api.addCaregiver(email);
      if (!mounted) return;
      showInfo(context, '${link.person.fullName} will be told if you miss a dose.');
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> remove(CareLink link) async {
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
      appBar: AppBar(backgroundColor: AppColors.background, title: const Text('My Caregivers')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: add,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.person_add_alt),
        label: const Text('Add caregiver'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : error != null && links.isEmpty
              ? ErrorRetry(error: error!, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 90),
                    children: [
                      const Text(
                        'Caregivers can see your doses and adherence, and get an alert when '
                        'you miss a dose. They need a MediCue caregiver account.',
                        style: TextStyle(color: AppColors.textGrey, fontSize: 13),
                      ),
                      const SizedBox(height: 16),
                      if (links.isEmpty)
                        const CardBox(
                          padding: EdgeInsets.all(18),
                          child: Text('No caregivers yet.', style: TextStyle(color: AppColors.dark)),
                        ),
                      ...links.map(
                        (link) => CardBox(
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
                                            fontWeight: FontWeight.bold, color: AppColors.dark)),
                                    Text(link.person.email,
                                        style: const TextStyle(
                                            fontSize: 12, color: AppColors.textGrey)),
                                  ],
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove',
                                onPressed: () => remove(link),
                                icon: const Icon(Icons.close, color: AppColors.textGrey),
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
