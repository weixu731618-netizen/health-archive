import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';
import '../models/backup_nudge.dart';
import '../widgets/health_ui.dart';
import '../widgets/ios_nav.dart';
import '../widgets/profile_switcher.dart';
import '../widgets/archive_group.dart';
import 'privacy_page.dart';
import 'medication_page.dart';
import 'report_capture_page.dart';
import 'report_import_page.dart';

const double _kContentMaxWidth = 720;

class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with ArchiveRefresh<HomePage> {
  // —— 换机不丢数据（V1 无登录 / 云同步，只靠本地 zip 备份）——
  static const String _kRestoreHintDismissedKey = 'home_restore_hint_dismissed';
  static const String _kBackupNudgeAckKey = 'home_backup_nudge_ack_at';

  /// 本机还没有任何报告 / 指标：可能是新装机，提示可从旧机备份恢复。
  bool _dbEmpty = false;
  bool _restoreHintDismissed = false;

  /// 攒够报告且上次备份后又有新报告：提示导出一份本地备份。
  bool _showBackupNudge = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = appRepository;
    if (repo == null) return;
    try {
      final reports = await repo.getReportStats();
      final dbEmpty = reports.count == 0 && !await repo.hasMetrics();
      bool restoreHintDismissed = false;
      DateTime? nudgeAckAt;
      try {
        final prefs = await SharedPreferences.getInstance();
        restoreHintDismissed =
            prefs.getBool(_kRestoreHintDismissedKey) ?? false;
        final ack = prefs.getString(_kBackupNudgeAckKey);
        if (ack != null) nudgeAckAt = DateTime.tryParse(ack);
      } catch (_) {}
      final lastBackupAt = await localBackupService.getLastBackupAt();
      final showNudge = shouldShowBackupNudge(
        reportCount: reports.count,
        newestReportCreatedAt: reports.newest,
        lastBackupAt: lastBackupAt,
        nudgeAckAt: nudgeAckAt,
      );

      if (mounted) {
        setState(() {
          _dbEmpty = dbEmpty;
          _restoreHintDismissed = restoreHintDismissed;
          _showBackupNudge = showNudge;
        });
      }
    } catch (error) {
      debugPrint('读取备份提示失败：${error.runtimeType}');
    }
  }

  Future<void> _dismissRestoreHint() async {
    setState(() => _restoreHintDismissed = true);
    try {
      await (await SharedPreferences.getInstance())
          .setBool(_kRestoreHintDismissedKey, true);
    } catch (_) {}
  }

  Future<void> _dismissBackupNudge() async {
    setState(() => _showBackupNudge = false);
    try {
      await (await SharedPreferences.getInstance())
          .setString(_kBackupNudgeAckKey, DateTime.now().toIso8601String());
    } catch (_) {}
  }

  Future<void> _push(Widget page) => Navigator.of(context)
      .push(MaterialPageRoute(builder: (_) => page))
      .then((_) => refreshWhenVisible(_load));

  @override
  Widget build(BuildContext context) {
    return IosLargeTitleScaffold(
      title: '健康档案',
      trailing: const Material(
          type: MaterialType.transparency, child: ProfileSwitcher()),
      onRefresh: _load,
      children: [
        Center(
            child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: _kContentMaxWidth),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const SizedBox(height: 12),
            CupertinoButton(
              color: AppColors.primary,
              borderRadius: BorderRadius.circular(18),
              padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 16),
              onPressed: () => _push(const ReportCapturePage()),
              child: const Row(children: [
                Icon(CupertinoIcons.camera_viewfinder,
                    size: 38, color: Colors.white),
                SizedBox(width: 16),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text('拍照建档',
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: Colors.white)),
                      SizedBox(height: 4),
                      Text('检查报告、病历或处方',
                          style: TextStyle(
                              fontSize: 14, color: Color(0xE6FFFFFF))),
                    ])),
                Icon(CupertinoIcons.chevron_forward,
                    size: 18, color: Colors.white),
              ]),
            ),
            const SizedBox(height: 16),
            ArchiveGroup(rows: [
              ArchiveRow(
                  CupertinoIcons.photo,
                  '从相册导入',
                  () => _push(
                      const ReportImportPage(source: ImportSource.gallery)),
                  color: CupertinoColors.systemBlue),
              ArchiveRow(
                  CupertinoIcons.folder,
                  '从文件导入',
                  () =>
                      _push(const ReportImportPage(source: ImportSource.file)),
                  value: 'PDF / 图片',
                  color: CupertinoColors.systemIndigo),
            ]),
            const HealthSectionHeader('用药'),
            ArchiveGroup(rows: [
              ArchiveRow(CupertinoIcons.capsule, '新增用药',
                  () => _push(const MedicationEditPage())),
              ArchiveRow(CupertinoIcons.list_bullet, '用药记录',
                  () => _push(const MedicationPage()),
                  color: CupertinoColors.systemGrey),
            ]),
            if (_dbEmpty && !_restoreHintDismissed) ...[
              const SizedBox(height: 20),
              _RestoreHintCard(
                  onTap: () => _push(const PrivacyPage()),
                  onDismiss: _dismissRestoreHint),
            ],
            if (!_dbEmpty && _showBackupNudge) ...[
              const SizedBox(height: 20),
              _BackupNudgeCard(
                  onTap: () => _push(const PrivacyPage()),
                  onDismiss: _dismissBackupNudge),
            ],
          ]),
        )),
      ],
    );
  }
}

class _IconTile extends StatelessWidget {
  final IconData icon;
  final double size;
  const _IconTile(this.icon, {required this.size});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, size: size * 0.5, color: AppColors.primary),
    );
  }
}

class _HintCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  const _HintCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    return Dismissible(
      key: ValueKey('home-hint-$title'),
      direction: DismissDirection.horizontal,
      onDismissed: (_) => onDismiss(),
      child: HealthCard(
        onTap: onTap,
        padding: const EdgeInsets.fromLTRB(16, 14, 10, 14),
        child: Row(
          children: [
            _IconTile(icon, size: 40),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(subtitle,
                      style: const TextStyle(
                          fontSize: 13, color: AppColors.textSecondary)),
                ],
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onDismiss,
              child: const Padding(
                padding: EdgeInsets.all(6),
                child: Icon(CupertinoIcons.xmark,
                    size: 15, color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RestoreHintCard extends StatelessWidget {
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  const _RestoreHintCard({required this.onTap, required this.onDismiss});

  @override
  Widget build(BuildContext context) => _HintCard(
        icon: CupertinoIcons.arrow_counterclockwise,
        title: '在旧手机备份过？',
        subtitle: '从备份文件恢复健康档案',
        onTap: onTap,
        onDismiss: onDismiss,
      );
}

class _BackupNudgeCard extends StatelessWidget {
  final VoidCallback onTap;
  final VoidCallback onDismiss;
  const _BackupNudgeCard({required this.onTap, required this.onDismiss});

  @override
  Widget build(BuildContext context) => _HintCard(
        icon: CupertinoIcons.archivebox,
        title: '建议备份健康档案',
        subtitle: '导出一份备份文件，换手机 / 重装不丢数据',
        onTap: onTap,
        onDismiss: onDismiss,
      );
}
