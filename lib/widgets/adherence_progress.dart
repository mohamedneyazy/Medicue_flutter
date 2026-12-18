import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../services/adherence_stats.dart';
import 'animations.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';

/// "This week": adherence %, the change against last week, the streak and
/// the best streak. Used on the patient's home and on a caregiver's patient
/// page ([patientName] set).
class WeeklyProgressCard extends StatelessWidget {
  final AdherenceStats stats;
  final String? patientName;
  final VoidCallback? onTap;

  const WeeklyProgressCard({super.key, required this.stats, this.patientName, this.onTap});

  static const _good = Color(0xFF239B68);
  static const _ok = Color(0xFFD58B25);
  static const _bad = Color(0xFFC63B3B);

  Color _colorFor(int percent) => percent >= 90 ? _good : percent >= 70 ? _ok : _bad;

  String _message() {
    final p = stats.weekPercent;
    if (p == null) return tr('Your week starts with your first dose.');
    if (patientName != null) {
      return stats.missedThisWeek == 0
          ? tr('{name} hasn’t missed a dose this week.', {'name': patientName})
          : tr('{name} missed {doses} this week.', {
              'name': patientName,
              'doses': trCount(stats.missedThisWeek, '{n} dose', '{n} doses'),
            });
    }
    if (p >= 90) return tr('Excellent! Keep it up.');
    if (p >= 70) return tr('Good. A few doses slipped this week.');
    return tr('Let’s get back on track. Phone reminders can help.');
  }

  @override
  Widget build(BuildContext context) {
    final p = stats.weekPercent;
    final color = p == null ? AppColors.textGrey : _colorFor(p);
    final change = stats.change;
    return Pressable(
      onTap: onTap,
      child: CardBox(
        key: const Key('weekly-progress'),
        margin: EdgeInsets.zero,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ProgressRing(
                  value: (p ?? 0) / 100,
                  size: 64,
                  stroke: 7,
                  color: color,
                  center: Text(
                    p == null ? '—' : '$p%',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: color),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('This week'),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        p == null
                            ? tr('No finished doses yet')
                            : tr('{taken} of {total} doses taken', {
                                'taken': stats.takenThisWeek,
                                'total': stats.finishedThisWeek,
                              }),
                        style: const TextStyle(fontSize: 12.5, color: AppColors.textGrey),
                      ),
                      if (change != null) ...[
                        const SizedBox(height: 4),
                        _ChangeChip(change: change),
                      ],
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              _message(),
              key: const Key('weekly-message'),
              style: const TextStyle(fontSize: 13, color: AppColors.dark, height: 1.3),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _StatBox(
                    icon: '🔥',
                    value: trCount(stats.streak, '{n} day', '{n} days'),
                    label: tr('Current streak'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatBox(
                    icon: '🏆',
                    value: trCount(stats.bestStreak, '{n} day', '{n} days'),
                    label: tr('Best streak'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ChangeChip extends StatelessWidget {
  final int change;
  const _ChangeChip({required this.change});

  @override
  Widget build(BuildContext context) {
    final (icon, color, text) = change > 0
        ? (Icons.trending_up_rounded, const Color(0xFF239B68), tr('{n}% better than last week', {'n': change}))
        : change < 0
        ? (Icons.trending_down_rounded, const Color(0xFFC63B3B), tr('{n}% lower than last week', {'n': -change}))
        : (Icons.trending_flat_rounded, AppColors.textGrey, tr('Same as last week'));
    return Row(
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            text,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
          ),
        ),
      ],
    );
  }
}

class _StatBox extends StatelessWidget {
  final String icon;
  final String value;
  final String label;
  const _StatBox({required this.icon, required this.value, required this.label});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Row(
      children: [
        Text(icon, style: const TextStyle(fontSize: 20)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                value,
                style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
              ),
              Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
            ],
          ),
        ),
      ],
    ),
  );
}
