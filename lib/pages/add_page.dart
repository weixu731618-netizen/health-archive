import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../main.dart';
import '../widgets/archive_group.dart';
import 'daily_health_entry_page.dart';
import 'manual_metric_entry_page.dart';
import 'medication_page.dart';
import 'report_capture_page.dart';
import 'report_import_page.dart';

/// 选择资料来源后直接进入录入流程，关闭录入页后再刷新上层列表。
Future<void> showAddDataSheet(BuildContext context,
    {String? contextArea,
    Future<void> Function()? onRecheck,
    bool hasRecheck = false}) async {
  final area = contextArea?.trim();
  final action = await showModalBottomSheet<Future<void> Function()>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: AppColors.background,
    builder: (sheet) {
      void open(Widget page) => Navigator.pop(sheet, () async {
            await Navigator.of(context)
                .push(CupertinoPageRoute<void>(builder: (_) => page));
          });
      return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Text('添加资料',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 16),
              ArchiveGroup(rows: [
                ArchiveRow(CupertinoIcons.camera, '拍照建档',
                    () => open(ReportCapturePage(initialArea: area))),
                ArchiveRow(
                    CupertinoIcons.photo,
                    '从相册导入',
                    () => open(ReportImportPage(
                        initialArea: area, source: ImportSource.gallery)),
                    color: CupertinoColors.systemBlue),
                ArchiveRow(
                    CupertinoIcons.folder,
                    '从文件导入',
                    () => open(ReportImportPage(
                        initialArea: area, source: ImportSource.file)),
                    color: CupertinoColors.systemIndigo),
              ]),
              const SizedBox(height: 16),
              ArchiveGroup(rows: [
                ArchiveRow(CupertinoIcons.capsule, '新增用药',
                    () => open(const MedicationEditPage())),
                ArchiveRow(CupertinoIcons.square_pencil, '手工录入指标',
                    () => open(const ManualMetricEntryPage()),
                    color: CupertinoColors.systemGrey),
                ArchiveRow(CupertinoIcons.heart, '日常记录',
                    () => open(const DailyHealthEntryPage()),
                    color: CupertinoColors.systemPink),
                if (onRecheck != null)
                  ArchiveRow(
                      CupertinoIcons.calendar,
                      hasRecheck ? '管理复查提醒' : '设置复查提醒',
                      () => Navigator.pop(sheet, onRecheck),
                      color: CupertinoColors.systemGrey),
              ]),
            ]),
          ));
    },
  );
  if (action != null && context.mounted) await action();
}
