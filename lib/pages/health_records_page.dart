import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import '../widgets/health_ui.dart';
import '../widgets/archive_group.dart';
import 'reminders_page.dart';
import 'notification_center_page.dart';
import '../widgets/ios_nav.dart';
import 'allergy_page.dart';
import 'condition_page.dart';
import 'medical_summary_page.dart';
import 'medication_page.dart';

/// 「健康资料」：不常看、看医生时才用的东西。从右上角头像菜单进入。

class HealthRecordsPage extends StatefulWidget {
  const HealthRecordsPage({super.key});

  @override
  State<HealthRecordsPage> createState() => _HealthRecordsPageState();
}

class _HealthRecordsPageState extends State<HealthRecordsPage> {
  int _conditions = 0;
  int _meds = 0;
  int _allergies = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = appRepository;
    if (repo == null) return;
    final c = await repo.getAllDiseases();
    final m = await repo.getAllMedications();
    final a = await repo.getAllAllergies();
    if (mounted) {
      setState(() {
        _conditions = c.length;
        _meds = m.length;
        _allergies = a.length;
      });
    }
  }

  Future<void> _push(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return IosLargeTitleScaffold(
      title: '健康资料',
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      children: [
        ArchiveGroup(rows: [
          ArchiveRow(CupertinoIcons.capsule, '用药记录',
              () => _push(const MedicationPage()),
              value: '$_meds 条'),
          ArchiveRow(
              CupertinoIcons.heart, '慢性病', () => _push(const ConditionPage()),
              value: '$_conditions 项', color: CupertinoColors.systemPink),
          ArchiveRow(CupertinoIcons.exclamationmark_triangle, '过敏史',
              () => _push(const AllergyPage()),
              value: '$_allergies 条', color: CupertinoColors.systemOrange),
        ]),
        const HealthSectionHeader('就诊'),
        ArchiveGroup(rows: [
          ArchiveRow(CupertinoIcons.doc_text, '就诊摘要',
              () => _push(const MedicalSummaryPage()),
              color: CupertinoColors.systemBlue),
        ]),
        const HealthSectionHeader('提醒与通知'),
        ArchiveGroup(rows: [
          ArchiveRow(
              CupertinoIcons.alarm, '提醒管理', () => _push(const RemindersPage()),
              color: CupertinoColors.systemIndigo),
          ArchiveRow(CupertinoIcons.bell, '通知记录',
              () => _push(const NotificationCenterPage()),
              color: CupertinoColors.systemGrey),
        ]),
      ],
    );
  }
}
