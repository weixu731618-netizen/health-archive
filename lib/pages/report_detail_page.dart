import 'dart:convert';
import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../data/app_database.dart';
import '../main.dart';
import '../widgets/toast.dart';
import '../widgets/health_ui.dart';
import '../widgets/ios_nav.dart';
import '../widgets/ios_button.dart';
import '../widgets/ios_tap.dart';
import '../models/app_metadata.dart';
import '../models/body_area_health.dart';
import '../models/body_directory.dart';
import '../models/danger_signals.dart';
import '../models/report_models.dart'
    show ExamSummary, kUnlinkedReportType;
import '../widgets/archive_group.dart';
import 'original_report_page.dart';
import '../utils/format.dart';
import '../utils/report_export.dart';
import '../utils/report_image_save.dart';
import '../widgets/current_profile_badge.dart';
import '../widgets/health_status_card.dart';
import '../widgets/normal_items_toggle.dart';
import 'imaging_report_page.dart' show imagingReportTypes;
import 'manual_metric_entry_page.dart';

/// 检查详情页。
/// - 不传 [reportId] → 显示空状态，不注入演示数据。
/// - 报告导入：传 [reportId] → 加载并显示真实报告（信息 / 原始图 / 指标 / 删除）。
class ReportDetailPage extends StatefulWidget {
  final int? reportId;

  const ReportDetailPage({super.key, this.reportId});

  @override
  State<ReportDetailPage> createState() => _ReportDetailPageState();
}

class _ReportDetailPageState extends State<ReportDetailPage> {
  MedicalReport? _report;
  List<HealthMetric> _metrics = [];
  List<String> _organs = const [];
  bool _loading = true;
  String? _error;
  bool _showNormalMetrics = false;

  bool get _isImported => widget.reportId != null;

  @override
  void initState() {
    super.initState();
    if (_isImported) _load();
  }

  Future<void> _load() async {
    final repo = appRepository;
    final rid = widget.reportId;
    if (repo == null || rid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final report = await repo.getReportById(rid);
      if (report != null && report.profileId != repo.activeProfileId) {
        throw StateError('档案已切换');
      }
      final metrics = await repo.getMetricsByReport(rid);
      final organs = await repo.getReportOrgans(rid);
      if (mounted) {
        setState(() {
          _report = report;
          _metrics = metrics;
          _organs = organs;
          _loading = false;
          _error = report == null ? '报告不存在或已删除' : null;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '加载失败';
        });
      }
    }
  }

  bool get _isFailed => _report?.recognitionStatus == 'failed';
  bool get _isUnlinked => _report?.reportType == kUnlinkedReportType;

  /// 未关联记录归类：选一个已知类型 → 把 reportType 改过去，变成正式的影像/病历报告。
  Future<void> _reclassifyUnlinked() async {
    final picked = await showCupertinoModalPopup<String>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('归类为哪一种？'),
        actions: [
          for (final t in imagingReportTypes)
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, t),
              child: Text(t),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (picked == null || !mounted) return;
    await appRepository!.updateReportInfo(widget.reportId!, reportType: picked);
    await _load();
  }

  /// 「归类里没有合适的」→ 把这份的识别文字 + 原图通过系统分享发给开发者（用户自己），
  /// 由开发者判断要不要新增一类处理。
  Future<void> _sendUnlinkedToDev() async {
    final r = _report;
    if (r == null) return;
    final lines = <String>[
      '【未关联记录 · 待判断是否新增类型】',
      'App 版本：${AppMetadata.versionName}+${AppMetadata.versionCode}',
      '记录时间：${formatDate(r.reportDate)}',
      if (r.hospitalName.trim().isNotEmpty) '医院：${r.hospitalName}',
      '',
      '—— 识别出的文字 ——',
      (r.rawText ?? '').trim().isEmpty ? '（无）' : r.rawText!.trim(),
    ];
    final img = r.sourceImagePath;
    final withImage = img != null &&
        !img.toLowerCase().endsWith('.pdf') &&
        File(img).existsSync();
    await SharePlus.instance.share(ShareParams(
      text: lines.join('\n'),
      files: withImage ? [XFile(img)] : null,
      subject: '健康档案 · 未关联记录反馈',
    ));
  }

  Future<void> _editInfoText(
      String label, String current, Future<void> Function(String) save) async {
    final ctrl = TextEditingController(text: current);
    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: Text('修改$label'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: ctrl,
            autofocus: true,
            placeholder: '填写$label',
          ),
        ),
        actions: [
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
              child: const Text('保存')),
        ],
      ),
    );
    if (result == null) return;
    try {
      await save(result);
      await _load();
    } catch (_) {
      if (mounted) {
        showToast(context, '保存失败，请重试');
      }
    }
  }

  Future<void> _editDate() async {
    final repo = appRepository;
    final rid = widget.reportId;
    final current = _report?.reportDate;
    if (repo == null || rid == null || current == null) return;
    final now = DateTime.now();
    final picked = await pickCupertinoDate(
      context,
      initial: current,
      minimumDate: DateTime(2000),
      maximumDate: DateTime(now.year, now.month, now.day),
    );
    if (picked == null) return;
    try {
      await repo.updateReportDate(rid, picked);
      await _load();
    } catch (_) {
      if (mounted) {
        showToast(context, '保存失败，请重试');
      }
    }
  }

  Future<void> _addMetricsManually() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const ManualMetricEntryPage()),
    );
    if (mounted) _load();
  }

  Future<void> _shareReport() async {
    final report = _report;
    if (report == null) return;
    try {
      final shared = await shareReport(report);
      if (!shared && mounted) {
        showToast(context, '该报告没有可导出的原图或文字');
      }
    } catch (e) {
      if (mounted) {
        showToast(context, '分享失败，请重试');
      }
    }
  }

  Future<void> _deleteReport() async {
    final repo = appRepository;
    final rid = widget.reportId;
    if (repo == null || rid == null) return;
    final confirm = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除这份报告？'),
        content: const Text('与该报告关联的检查指标也会一并删除，且无法恢复。'),
        actions: [
          CupertinoDialogAction(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      final imagePath = _report?.sourceImagePath;
      await repo.deleteReportCascade(rid);
      // 数据库行删除成功后再清理本地原图文件，避免遗留占用存储空间。
      await deleteManagedReportImage(imagePath);
      // F6：报告可能关联过复查提醒，删除后重排一次，避免提醒悬空。
      try {
        await syncReminders();
      } catch (_) {}
      if (mounted) {
        showToast(context, '报告已删除');
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        showToast(context, '删除失败，请重试');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return IosLargeTitleScaffold(
      title: '报告详情',
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      trailing: (_isImported && _report != null)
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              minimumSize: const Size(32, 32),
              onPressed: _shareReport,
              child: const Icon(CupertinoIcons.share, size: 22),
            )
          : null,
      children: _isImported ? _buildImported() : [_buildPlaceholder()],
    );
  }

  Widget _buildPlaceholder() {
    return const Padding(
      padding: EdgeInsets.fromLTRB(24, 80, 24, 24),
      child: Text(
        '没有可显示的报告。请从首页拍照或导入资料。',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 14, color: AppColors.textSecondary),
      ),
    );
  }

  List<Widget> _buildImported() {
    return [
        if (_loading)
          const Padding(
            padding: EdgeInsets.all(48),
            child: Center(child: CupertinoActivityIndicator()),
          )
        else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Text(_error!,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 14, color: AppColors.textSecondary)),
                const SizedBox(height: 12),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    CupertinoButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const Text('返回'),
                    ),
                    const SizedBox(width: 8),
                    CupertinoButton(
                      color: AppColors.primary.withValues(alpha: 0.12),
                      onPressed: () {
                        setState(() {
                          _loading = true;
                          _error = null;
                        });
                        _load();
                      },
                      child: const Text('重试',
                          style: TextStyle(color: AppColors.primary)),
                    ),
                  ],
                ),
              ],
            ),
          )
        else ...[
          const CurrentProfileBadge(),
          if (_isFailed) ...[
            _FailedNotice(onAddMetrics: _addMetricsManually),
            const SizedBox(height: 12),
          ],
          if (_isUnlinked) ...[
            _UnlinkedNotice(
              onReclassify: _reclassifyUnlinked,
              onSendToDev: _sendUnlinkedToDev,
            ),
            const SizedBox(height: 12),
          ],
          if (_dangerSignals.isNotEmpty) ...[
            _DangerSignalCard(signals: _dangerSignals),
            const SizedBox(height: 12),
          ],
          HealthCard(
            child: Column(
              children: [
                _InfoRow(
                  label: '医院',
                  value: (_report?.hospitalName ?? '').trim().isEmpty
                      ? '未填写'
                      : _report!.hospitalName,
                  onTap: () => _editInfoText(
                    '医院',
                    _report?.hospitalName ?? '',
                    (v) => appRepository!
                        .updateReportInfo(widget.reportId!, hospitalName: v),
                  ),
                ),
                _InfoRow(
                  label: '检查日期',
                  value:
                      _report == null ? '—' : formatDate(_report!.reportDate),
                  onTap: _report == null ? null : _editDate,
                ),
                _InfoRow(
                  label: '类型',
                  value: (_report?.reportType ?? '').trim().isEmpty
                      ? '未填写'
                      : _report!.reportType,
                  onTap: () => _editInfoText(
                    '类型',
                    _report?.reportType ?? '',
                    (v) => appRepository!
                        .updateReportInfo(widget.reportId!, reportType: v),
                  ),
                ),
              ],
            ),
          ),
          if ((_report?.sourceImagePath ?? '').isNotEmpty) ...[
            const SizedBox(height: 12),
            _originalRow(_report!.sourceImagePath!),
          ],
          const SizedBox(height: 12),
          HealthCard(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: HealthRow(
              title: _effectiveAreas.isEmpty ? '选择身体部位' : '关联部位',
              subtitle: _effectiveAreas.isEmpty ? null : _effectiveAreas.join('、'),
              trailing: const Icon(CupertinoIcons.chevron_forward, size: 15, color: CupertinoColors.systemGrey2),
              onTap: _editAreas,
            ),
          ),
          if (_exam != null && !_exam!.isEmpty) ...[
            _ExamSummaryView(exam: _exam!),
          ],
          if ((_report?.rawText ?? '').trim().isNotEmpty) ...[
            const HealthSectionHeader('报告结论'),
            HealthCard(
              child: Text(
                _report!.rawText!.trim(),
                style: const TextStyle(
                    fontSize: 14, color: AppColors.textPrimary, height: 1.5),
              ),
            ),
          ],
          // 影像/病理等图文报告没有结构化指标，收起「检查指标」区块；
          // 若连结论文字也没有，给一句说明避免页面过空。
          if (_metrics.isNotEmpty) ...[
            const HealthSectionHeader('检查指标'),
            for (final m in _attentionMetrics) ...[
              _ImportedMetricCard(metric: m),
              const SizedBox(height: 12),
            ],
            if (_attentionMetrics.isEmpty)
              for (final m in _normalMetrics) ...[
                _ImportedMetricCard(metric: m),
                const SizedBox(height: 12),
              ]
            else ...[
              NormalItemsToggle(
                expanded: _showNormalMetrics,
                hiddenCount: _normalMetrics.length,
                onTap: () =>
                    setState(() => _showNormalMetrics = !_showNormalMetrics),
              ),
              if (_showNormalMetrics) ...[
                const SizedBox(height: 12),
                for (final m in _normalMetrics) ...[
                  _ImportedMetricCard(metric: m),
                  const SizedBox(height: 12),
                ],
              ],
            ],
          ] else if (!_isFailed && (_report?.rawText ?? '').trim().isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('本报告为图文报告，未录入文字内容',
                  style:
                      TextStyle(fontSize: 14, color: AppColors.textSecondary)),
            ),
          const SizedBox(height: 24),
          // F7：分享入口只保留 AppBar 右上角图标，正文不再重复放按钮。
          // F8：删除是破坏性操作，放最底、用弱化的红色文字按钮，不与其它操作抢视觉。
          Center(
            child: CupertinoButton(
              onPressed: _deleteReport,
              child: const Text('删除报告',
                  style: TextStyle(color: AppColors.abnormal)),
            ),
          ),
        ],
      ];
  }

  bool _needsAttention(HealthMetric m) =>
      isMetricAbnormalStatus(m.status) || isMetricAttentionStatus(m.status);

  /// 异常/需关注的指标：始终展示在前；正常（含未判断）的可折叠。
  List<DangerSignal> get _dangerSignals => dangerSignalsForMetrics(_metrics);

  /// 体检报告的结构化附加块（总检结论 / 建议 / 各科所见 / 一般项目）。
  ExamSummary? get _exam {
    final raw = _report?.examSummary;
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final j = jsonDecode(raw);
      return j is Map ? ExamSummary.fromJson(j) : null;
    } catch (_) {
      return null;
    }
  }

  List<HealthMetric> get _attentionMetrics {
    final list = _metrics.where(_needsAttention).toList();
    list.sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return list;
  }

  List<HealthMetric> get _normalMetrics {
    final list = _metrics.where((m) => !_needsAttention(m)).toList();
    list.sort((a, b) => b.measuredAt.compareTo(a.measuredAt));
    return list;
  }

  Future<void> _editAreas() async {
    final report = _report;
    final repo = appRepository;
    if (report == null || repo == null || report.profileId != repo.activeProfileId) return;
    final fixed = affectedBodyAreasForMetrics(_metrics).toSet();
    final selected = _organs.map(normalizeReportArea).toSet();
    final result = await Navigator.of(context).push<Set<String>>(
      CupertinoPageRoute(builder: (_) => _AreaPicker(fixed: fixed, selected: selected)),
    );
    if (result == null || !mounted || repo.activeProfileId != report.profileId) return;
    try {
      await repo.setReportOrgans(report.id, result, profileId: report.profileId);
      if (mounted) setState(() => _organs = result.toList());
    } catch (_) {
      if (mounted) showToast(context, '关联部位保存失败，请重试');
    }
  }

  /// 关联器官 = 显式关联（影像 / 图文报告手选）∪ 从指标推导（化验单）。
  List<String> get _effectiveAreas {
    final set = <String>{
      ..._organs.map(normalizeReportArea),
      ...affectedBodyAreasForMetrics(_metrics),
    }..removeWhere((e) => e.trim().isEmpty);
    final list = set.toList()..sort();
    return list;
  }

  Widget _originalRow(String path) {
    final pdf = path.toLowerCase().endsWith('.pdf');
    return ArchiveGroup(rows: [
      ArchiveRow(pdf ? CupertinoIcons.doc_text : CupertinoIcons.photo, '查看原始报告',
        () => Navigator.of(context).push(CupertinoPageRoute<void>(
          builder: (_) => OriginalReportPage(path: path, onShare: _shareReport))),
        value: pdf ? 'PDF' : '图片'),
    ]);
  }
}

class _AreaPicker extends StatefulWidget {
  final Set<String> fixed;
  final Set<String> selected;
  const _AreaPicker({required this.fixed, required this.selected});

  @override
  State<_AreaPicker> createState() => _AreaPickerState();
}

class _AreaPickerState extends State<_AreaPicker> {
  late final _chosen = {...widget.selected};
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final options = {...coreBodyAreaOrder, ...widget.selected}
        .where((name) => matchesBodyArea(name, _query));
    return Scaffold(
      appBar: archiveNavigationBar('关联部位', trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        onPressed: () => Navigator.pop(context, _chosen),
        child: const Text('完成'),
      )),
      body: SafeArea(child: ListView(
        padding: const EdgeInsets.all(16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          CupertinoSearchTextField(placeholder: '搜索器官或身体部位', onChanged: (v) => setState(() => _query = v)),
          Padding(padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(widget.fixed.isEmpty ? '可选择多个部位，原件只保存一份。' : '可选择多个部位。由检查指标关联的部位会自动保留。',
              style: const TextStyle(color: AppColors.textSecondary, fontSize: 14))),
          if (options.isEmpty) const Text('未找到匹配的部位')
          else HealthCard(padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Column(children: [
              for (final name in options)
                _option(name),
            ])),
        ],
      )),
    );
  }

  Widget _option(String name) {
    final fixed = widget.fixed.contains(name);
    final selected = fixed || _chosen.contains(name);
    return Semantics(selected: selected, enabled: !fixed, child: CupertinoButton(
      padding: EdgeInsets.zero,
      onPressed: fixed ? null : () => setState(() {
        if (!_chosen.remove(name)) _chosen.add(name);
      }),
      child: Row(children: [
        Expanded(child: Text(name, style: const TextStyle(color: AppColors.textPrimary))),
        if (fixed) const Text('指标关联', style: TextStyle(color: AppColors.textSecondary, fontSize: 13)),
        const SizedBox(width: 8),
        Icon(selected ? CupertinoIcons.check_mark_circled_solid : CupertinoIcons.circle,
          color: fixed || !selected ? CupertinoColors.systemGrey3 : AppColors.primary),
      ]),
    ));
  }
}

/// 报告导入指标卡片
class _ImportedMetricCard extends StatelessWidget {
  final HealthMetric metric;
  const _ImportedMetricCard({required this.metric});

  @override
  Widget build(BuildContext context) {
    final hasRange = metric.referenceMin != null && metric.referenceMax != null;
    final rangeText = hasRange
        ? '  ·  参考 ${_fmt(metric.referenceMin!)}–${_fmt(metric.referenceMax!)}'
        : '';
    final sourceFlag =
        metric.sourceAbnormalFlag == null || metric.sourceAbnormalFlag!.isEmpty
            ? ''
            : '  ·  报告标记 ${metric.sourceAbnormalFlag}';
    return HealthCard(
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  metric.metricName,
                  style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  '${_fmt(metric.value)} ${metric.unit}$rangeText$sourceFlag',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary),
                ),
                const SizedBox(height: 4),
                Text(
                  _verificationLabel(metric.verificationStatus),
                  style: const TextStyle(
                      fontSize: 12, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          StatusChip(
            text: metric.status,
            color: valueStatusColor(metric.status),
          ),
        ],
      ),
    );
  }
}

/// 一行「标签 + 值」信息。传了 [onTap] 时整行可点、右侧显示编辑图标。
class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _InfoRow({required this.label, required this.value, this.onTap});

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 88,
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 15,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: AppColors.textPrimary,
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            const Icon(CupertinoIcons.pencil,
                size: 15, color: AppColors.textSecondary),
          ],
        ],
      ),
    );
    if (onTap == null) return row;
    return IosTap(onTap: onTap, child: row);
  }
}

/// F1：OCR 失败落库的报告在详情页的说明 + 补录入口，避免变成死路。
class _UnlinkedNotice extends StatelessWidget {
  final VoidCallback onReclassify;
  final VoidCallback onSendToDev;
  const _UnlinkedNotice(
      {required this.onReclassify, required this.onSendToDev});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('未关联记录 · 待整理',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          const Text(
              '识别时归不到已知类型，先存了原图和文字。是哪一类可以在这里归类；'
              '如果哪一类都不合适，可以提交给开发者判断要不要新增。',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              IosButton.tinted('归类',
                  icon: CupertinoIcons.tag, onPressed: onReclassify),
              IosButton.tinted('归类里没有 · 提交给开发者',
                  icon: CupertinoIcons.paperplane, onPressed: onSendToDev),
            ],
          ),
        ],
      ),
    );
  }
}

class _FailedNotice extends StatelessWidget {
  final VoidCallback onAddMetrics;
  const _FailedNotice({required this.onAddMetrics});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('这份报告没能自动识别',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 2),
          const Text('原件已存进档案，不会丢失。你可以手动补录其中的指标。',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
          const SizedBox(height: 8),
          IosButton.tinted('补录指标',
              icon: CupertinoIcons.add, onPressed: onAddMetrics),
        ],
      ),
    );
  }
}

/// 命中危急值 / 危险形态时的醒目提示。不是诊断。
class _DangerSignalCard extends StatelessWidget {
  final List<DangerSignal> signals;
  const _DangerSignalCard({required this.signals});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.abnormal.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.abnormal.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Row(
            children: [
              Icon(CupertinoIcons.exclamationmark_triangle_fill,
                  size: 18, color: AppColors.abnormal),
              SizedBox(width: 8),
              Text('建议尽快就医复核',
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: AppColors.abnormal)),
            ],
          ),
          const SizedBox(height: 8),
          for (final s in signals)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '· ${s.message}（${s.metricName} ${s.valueText}）',
                style: const TextStyle(
                    fontSize: 13, color: AppColors.textPrimary),
              ),
            ),
          const SizedBox(height: 4),
          const Text(
            '这是按公认的危急值范围做的提醒，不是诊断。请结合临床，必要时尽快就诊。',
            style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
          ),
        ],
      ),
    );
  }
}

/// 体检报告详情：总检结论 + 建议 + 各科所见 + 一般项目。
class _ExamSummaryView extends StatelessWidget {
  final ExamSummary exam;
  const _ExamSummaryView({required this.exam});

  @override
  Widget build(BuildContext context) {
    final g = exam.general;
    String n(double v) =>
        v == v.roundToDouble() ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
    final generalBits = <String>[
      if (g.heightCm != null) '身高 ${n(g.heightCm!)}',
      if (g.weightKg != null) '体重 ${n(g.weightKg!)}',
      if (g.bmi != null) 'BMI ${n(g.bmi!)}',
      if (g.waistCm != null) '腰围 ${n(g.waistCm!)}',
      if (g.systolic != null && g.diastolic != null)
        '血压 ${n(g.systolic!)}/${n(g.diastolic!)}',
      if (g.pulse != null) '脉搏 ${n(g.pulse!)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (exam.conclusion != null || exam.advice.isNotEmpty) ...[
          const HealthSectionHeader('总检结论'),
          HealthCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (exam.conclusion != null)
                  Text(exam.conclusion!,
                      style: const TextStyle(
                          fontSize: 14,
                          height: 1.5,
                          color: AppColors.textPrimary)),
                if (exam.advice.isNotEmpty) ...[
                  if (exam.conclusion != null) const SizedBox(height: 10),
                  const Text('建议',
                      style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 4),
                  for (final a in exam.advice)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Text('· $a',
                          style: const TextStyle(
                              fontSize: 13,
                              height: 1.4,
                              color: AppColors.textSecondary)),
                    ),
                ],
              ],
            ),
          ),
        ],
        if (generalBits.isNotEmpty) ...[
          const HealthSectionHeader('一般项目'),
          HealthCard(
            child: Text(generalBits.join('　　'),
                style: const TextStyle(
                    fontSize: 14, height: 1.6, color: AppColors.textPrimary)),
          ),
        ],
        if (exam.departments.isNotEmpty) ...[
          const HealthSectionHeader('各科所见'),
          HealthCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < exam.departments.length; i++) ...[
                  if (i > 0)
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 8),
                      child: Divider(height: 1),
                    ),
                  Text(exam.departments[i].name,
                      style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary)),
                  const SizedBox(height: 2),
                  Text(exam.departments[i].finding,
                      style: const TextStyle(
                          fontSize: 13,
                          height: 1.4,
                          color: AppColors.textSecondary)),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

String _verificationLabel(String status) {
  switch (status) {
    case 'user_modified':
      return '用户已修改';
    case 'user_confirmed':
      return '用户已确认';
    default:
      return '待核对';
  }
}

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toString();
}
