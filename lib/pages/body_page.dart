import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../main.dart';
import '../services/notification_service.dart';
import '../models/body_area_health.dart';
import '../models/chronic_condition_dictionary.dart';
import '../models/metric_dictionary.dart';
import '../utils/format.dart';
import '../widgets/health_status_card.dart';
import '../widgets/health_ui.dart';
import '../widgets/ios_nav.dart';
import '../data/health_repository.dart';
import '../models/body_directory.dart';
import '../widgets/normal_items_toggle.dart';
import '../widgets/profile_switcher.dart';
import 'add_page.dart';
import 'daily_history_page.dart';
import 'metric_history_page.dart';
import 'reminders_page.dart';
import 'report_detail_page.dart';
import 'original_report_page.dart';
import '../utils/report_export.dart';
import '../widgets/toast.dart';

/// 「身体」tab = 器官导航：各部位最近有什么记录、哪里需要关注、哪里暂无资料。
/// 纯读档案聚合，不做慢病管理，不做体检计划，不打健康评分。
class BodyPage extends StatefulWidget {
  const BodyPage({super.key});

  @override
  State<BodyPage> createState() => _BodyPageState();
}

class _AreaRow {
  final BodyAreaHealthSummary area;
  final List<ReportHeader> reports;
  final DailyHealthRecord? daily;
  final bool longTerm;
  const _AreaRow(this.area, this.reports, this.daily, this.longTerm);

  bool get hasData =>
      reports.isNotEmpty ||
      area.metrics.isNotEmpty ||
      daily != null ||
      longTerm;
  bool get attention => area.status == '异常' || area.status == '需关注';

  DateTime? get latest {
    final dates = [
      if (reports.isNotEmpty) reports.first.reportDate,
      if (area.latestMeasuredAt case final date?) date,
      if (daily != null) daily!.measuredAt,
    ];
    return dates.isEmpty ? null : dates.reduce((a, b) => a.isAfter(b) ? a : b);
  }
}

enum _View { saved, all, attention }

class _BodyPageState extends State<BodyPage> with ArchiveRefresh<BodyPage> {
  List<HealthMetric> _real = [];
  List<_AreaRow> _rows = const [];
  List<ReportHeader> _unassigned = const [];
  bool _loading = true;
  bool _failed = false;
  bool _expanded = false;
  _View _view = _View.saved;
  String _query = '';
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!mounted) return;
    final generation = ++_generation;
    final repo = appRepository;
    if (repo == null) {
      setState(() => _loading = false);
      return;
    }
    final pid = repo.activeProfileId;
    try {
      final metrics = await repo.getAllMetrics();
      final directory = BodyDirectory(await repo.getReportHeaders(), metrics,
          await repo.getAllReportOrganLinks());
      final daily = <String, DailyHealthRecord>{};
      for (final d in await repo.getAllDailyRecords()) {
        for (final name in areasForDailyType(d.type)) {
          daily.putIfAbsent(name, () => d);
        }
      }
      final longTerm = {
        for (final d in await repo.getChronicDiseases())
          if (d.status != '已恢复') ..._areasForCondition(d.conditionCode),
      };
      final summaries = {
        for (final a in buildBodyAreaHealthFromMetrics(metrics)) a.name: a
      };
      if (!mounted ||
          generation != _generation ||
          pid != repo.activeProfileId) {
        return;
      }
      setState(() {
        _real = metrics;
        _rows = [
          for (final name in coreBodyAreaOrder)
            _AreaRow(summaries[name]!, directory.byArea[name] ?? const [],
                daily[name], longTerm.contains(name)),
        ];
        _unassigned = directory.unassigned;
        _loading = false;
        _failed = false;
      });
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
    }
  }

  Future<void> _add([String? name]) async {
    await showAddDataSheet(context, contextArea: name);
    refreshWhenVisible(_load);
  }

  Future<void> _open(_AreaRow row) async {
    FocusScope.of(context).unfocus();
    await Navigator.of(context).push(CupertinoPageRoute<void>(
      builder: (_) => BodySystemDetailPage(area: row.area, allMetrics: _real),
    ));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.trim().isNotEmpty;
    final saved = _rows.where((r) => r.hasData).toList();
    final visible = _rows.where((r) {
      if (searching) return matchesBodyArea(r.area.name, _query);
      return switch (_view) {
        _View.saved => r.hasData,
        _View.all => true,
        _View.attention => r.attention,
      };
    }).toList();
    if (_view != _View.all && !searching) {
      visible.sort((a, b) => (b.latest?.millisecondsSinceEpoch ?? 0)
          .compareTo(a.latest?.millisecondsSinceEpoch ?? 0));
    }
    return IosLargeTitleScaffold(
      title: '身体',
      onRefresh: _load,
      trailing: const Material(
          type: MaterialType.transparency, child: ProfileSwitcher()),
      children: [
        if (_loading)
          const Padding(
              padding: EdgeInsets.all(48),
              child: Center(child: CupertinoActivityIndicator()))
        else if (_failed)
          CupertinoButton(onPressed: _load, child: const Text('加载失败，点此重试'))
        else ...[
          const SizedBox(height: 8),
          CupertinoSearchTextField(
            placeholder: '查找部位，如肾脏、甲状腺、膝盖',
            onChanged: (value) => setState(() => _query = value),
          ),
          if (!searching) ...[
            const SizedBox(height: 14),
            CupertinoSlidingSegmentedControl<_View>(
              groupValue: _view,
              children: const {
                _View.saved: Text('有资料'),
                _View.all: Text('全部部位'),
                _View.attention: Text('需要关注'),
              },
              onValueChanged: (v) {
                if (v != null) setState(() => _view = v);
              },
            ),
          ],
          if (!searching && _view == _View.saved && _unassigned.isNotEmpty) ...[
            const SizedBox(height: 16),
            HealthCard(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
                child: Column(children: [
                  HealthRow(
                    leading: const Icon(CupertinoIcons.tray,
                        color: AppColors.primary),
                    title: '待归类报告',
                    trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text('${_unassigned.length} 份',
                          style:
                              const TextStyle(color: AppColors.textSecondary)),
                      const SizedBox(width: 8),
                      Icon(
                          _expanded
                              ? CupertinoIcons.chevron_up
                              : CupertinoIcons.chevron_down,
                          size: 15),
                    ]),
                    onTap: () => setState(() => _expanded = !_expanded),
                  ),
                  if (_expanded)
                    for (final report in _unassigned)
                      _ReportSourceCard(
                          report: report,
                          metricCount: 0,
                          onTap: () async {
                            await Navigator.of(context).push(
                                CupertinoPageRoute<void>(
                                    builder: (_) =>
                                        ReportDetailPage(reportId: report.id)));
                            if (mounted) await _load();
                          }),
                ])),
          ],
          if (visible.isNotEmpty) ...[
            HealthSectionHeader(searching
                ? '匹配部位'
                : _view == _View.saved
                    ? '最近更新'
                    : _view == _View.all
                        ? '身体部位'
                        : '指标需关注'),
            HealthCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                for (final row in visible) ...[
                  if (row != visible.first)
                    const Divider(
                        height: 1,
                        thickness: 0.4,
                        indent: 40,
                        color: Color(0xFFDADAE0)),
                  _AreaListRow(row: row, onTap: () => _open(row)),
                ],
              ]),
            ),
          ] else if (!searching &&
              _view == _View.saved &&
              saved.isEmpty &&
              _unassigned.isEmpty)
            _BodyEmptyState(onAdd: _add)
          else if (searching || _view != _View.saved)
            Padding(
                padding: const EdgeInsets.all(28),
                child: Text(searching ? '未找到匹配的部位' : '暂无需要关注的指标',
                    textAlign: TextAlign.center)),
        ],
      ],
    );
  }
}

class _AreaListRow extends StatelessWidget {
  final _AreaRow row;
  final VoidCallback onTap;
  const _AreaListRow({required this.row, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final daily = row.daily;
    final details = [
      if (row.reports.isNotEmpty) '${row.reports.length} 份报告',
      if (row.latest case final date?) formatDate(date),
      if (row.reports.isEmpty && daily != null)
        dailyReadingHint(daily.type, daily.value1, daily.value2),
      if (row.longTerm && row.latest == null) '长期关注',
    ];
    return HealthRow(
      leading: Icon(
          row.reports.isNotEmpty
              ? CupertinoIcons.folder_fill
              : row.hasData
                  ? CupertinoIcons.doc_text
                  : CupertinoIcons.folder,
          color: row.hasData ? AppColors.primary : CupertinoColors.systemGrey3,
          size: 25),
      title: row.area.name,
      subtitle: details.isEmpty ? null : details.join(' · '),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        if (row.attention)
          Text(
              row.area.abnormalCount > 0
                  ? '${row.area.abnormalCount} 项指标异常'
                  : '需关注',
              style: const TextStyle(fontSize: 12, color: AppColors.warning)),
        const SizedBox(width: 6),
        const Icon(CupertinoIcons.chevron_forward,
            size: 15, color: CupertinoColors.systemGrey2),
      ]),
      onTap: onTap,
    );
  }
}

/// 慢病字典的 conditionCode → 受影响的身体部位集合。
Set<String> _areasForCondition(String? code) {
  final def = findChronicCondition(code);
  if (def == null) return const {};
  final out = <String>{};
  for (final mid in def.relatedMetricIds) {
    final d = findMetricDefinition(mid);
    if (d != null) out.add(bodyAreaForSystem(d.bodySystem));
  }
  for (final dt in def.relatedDailyTypes) {
    final a = _areaForDailyType(dt);
    if (a != null) out.add(a);
  }
  return out;
}

/// 一条复查 / 随访提醒 → 受影响的身体部位集合。
/// 先按 conditionCode 走字典；再用提醒标题里是否包含部位名兜底。
Set<String> _areasForReminder(Reminder r) {
  final out = <String>{
    ..._areasForCondition(r.conditionCode),
    if (r.areaName != null) r.areaName!
  };
  for (final area in coreBodyAreaOrder) {
    for (final seg in area.split('/')) {
      if (seg.trim().isNotEmpty && r.title.contains(seg.trim())) out.add(area);
    }
  }
  return out;
}

String? _areaForDailyType(String t) {
  switch (t) {
    case 'blood_pressure':
    case 'heart_rate':
      return '心血管';
    case 'blood_glucose':
    case 'weight':
    case 'waist':
      return '内分泌/代谢';
  }
  return null;
}

class _BodyEmptyState extends StatelessWidget {
  final VoidCallback onAdd;
  const _BodyEmptyState({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 24, 24, 40),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(CupertinoIcons.person_crop_circle,
              size: 48, color: AppColors.insufficient),
          const SizedBox(height: 16),
          const Text('还没有身体健康记录',
              textAlign: TextAlign.center,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: AppColors.textPrimary)),
          const SizedBox(height: 8),
          const Text('添加检查资料后，指标会自动归入对应身体部位，并逐步形成你的身体健康档案。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary)),
          const SizedBox(height: 20),
          Center(
            child: CupertinoButton.filled(
              onPressed: onAdd,
              child: const Text('添加健康资料'),
            ),
          ),
        ],
      ),
    );
  }
}

/// 身体部位详情页：摘要 / 关联指标 / 历史趋势 / 来源报告。
class BodySystemDetailPage extends StatefulWidget {
  final BodyAreaHealthSummary area;
  final List<HealthMetric> allMetrics;
  final bool isExample;

  const BodySystemDetailPage({
    super.key,
    required this.area,
    required this.allMetrics,
    this.isExample = false,
  });

  @override
  State<BodySystemDetailPage> createState() => _BodySystemDetailPageState();
}

class _BodySystemDetailPageState extends State<BodySystemDetailPage>
    with ArchiveRefresh<BodySystemDetailPage> {
  late List<HealthMetric> _allMetrics = widget.allMetrics;
  late BodyAreaHealthSummary _area = widget.area;
  bool _showNormalMetrics = false;
  bool _showAllReports = false;

  /// 本部位的未完成复查 / 随访提醒（取最早到期的一条）。
  Reminder? _recheck;

  /// 本部位关联到的已确认慢性病名称。
  List<String> _longTerm = const [];

  /// reportId → 报告（用于「历史报告」列表显示日期 / 医院 / 类型）。
  List<ReportHeader> _reports = const [];
  bool _loading = true;
  bool _failed = false;

  /// 本部位相关的日常记录类型 → 最近一条（血压 / 血糖 / 体重 / 心率 / 腰围）。
  Map<String, DailyHealthRecord> _dailyByType = const {};

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final repo = appRepository;
    if (repo == null || widget.isExample) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final pid = repo.activeProfileId;
    try {
      final list = await repo.getAllMetrics();
      final summaries = buildBodyAreaHealthFromMetrics(list);
      final area = summaries.firstWhere(
        (s) => s.name == widget.area.name,
        orElse: () => BodyAreaHealthSummary(
          name: widget.area.name,
          status: '数据不足',
          metrics: const [],
        ),
      );

      Reminder? recheck;
      try {
        final reminders = await repo.getActiveReminders();
        final mine = [
          for (final r in reminders)
            if (r.enabled &&
                (r.kind == 'recheck' || r.kind == 'followup') &&
                r.completedAt == null &&
                r.dueDate != null &&
                _areasForReminder(r).contains(widget.area.name))
              r,
        ]..sort((a, b) => a.dueDate!.compareTo(b.dueDate!));
        recheck = mine.isEmpty ? null : mine.first;
      } catch (_) {}

      var longTerm = const <String>[];
      try {
        final diseases = await repo.getChronicDiseases();
        longTerm = [
          for (final d in diseases)
            if (d.status != '已恢复' &&
                _areasForCondition(d.conditionCode).contains(widget.area.name))
              d.name,
        ];
      } catch (_) {}

      final directory = BodyDirectory(await repo.getReportHeaders(), list,
          await repo.getAllReportOrganLinks());

      var dailyByType = const <String, DailyHealthRecord>{};
      try {
        final dailies = await repo.getAllDailyRecords(); // 时间倒序
        final out = <String, DailyHealthRecord>{};
        for (final d in dailies) {
          if (areasForDailyType(d.type).contains(widget.area.name)) {
            out.putIfAbsent(d.type, () => d);
          }
        }
        dailyByType = out;
      } catch (_) {}

      if (mounted && repo.activeProfileId == pid) {
        setState(() {
          _allMetrics = list;
          _area = area;
          _recheck = recheck;
          _longTerm = longTerm;
          _reports = directory.byArea[widget.area.name] ?? const [];
          _loading = false;
          _failed = false;
          _dailyByType = dailyByType;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _failed = true;
          _loading = false;
        });
      }
    }
  }

  /// 参与判定的核心指标（standardized 且非 advisoryOnly）。
  List<BodyAreaMetricEvidence> get _coreMetrics =>
      _area.metrics.where((m) => m.counts).toList();

  /// 每个指标去重后只保留最新一条：异常/需关注的排前，正常/数据不足的可折叠。
  List<BodyAreaMetricEvidence> get _attentionMetrics =>
      _coreMetrics.where((m) => m.needsAttention).toList();

  List<BodyAreaMetricEvidence> get _normalMetrics =>
      _coreMetrics.where((m) => !m.needsAttention).toList();

  /// 非核心 / 仅提示项：只收录展示，不参与本部位判定。
  List<BodyAreaMetricEvidence> get _referenceMetrics =>
      _area.metrics.where((m) => !m.counts).toList();

  Map<int, int> get _reportCounts {
    final counts = <int, int>{};
    for (final m in _allMetrics) {
      final id = m.reportId;
      if (id != null && bodyAreaForSystem(m.bodySystem) == _area.name) {
        counts[id] = (counts[id] ?? 0) + 1;
      }
    }
    return counts;
  }

  @override
  Widget build(BuildContext context) {
    final key = _area.keyMetric;
    final grouped = _reportCounts;
    final empty = _reports.isEmpty &&
        _area.metrics.isEmpty &&
        _dailyByType.isEmpty &&
        _longTerm.isEmpty;
    return IosLargeTitleScaffold(
      title: _area.name,
      trailing: widget.isExample
          ? null
          : CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _addForArea,
              child: const Icon(CupertinoIcons.add, semanticLabel: '添加资料'),
            ),
      onRefresh: _reload,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 24),
      children: [
        if (_loading)
          const Center(child: CupertinoActivityIndicator())
        else if (_failed)
          CupertinoButton(onPressed: _reload, child: const Text('加载失败，点此重试'))
        else ...[
          if (empty && !widget.isExample) ...[
            const SizedBox(height: 40),
            Center(child: Text('还没有${_area.name}的资料')),
            CupertinoButton(
                onPressed: _addForArea, child: const Text('添加检查资料')),
          ],
          if (_reports.isNotEmpty) ...[
            HealthSectionHeader('关联报告',
                actionLabel: _reports.length <= 3
                    ? null
                    : (_showAllReports ? '收起' : '全部 ${_reports.length} 份'),
                onAction: () =>
                    setState(() => _showAllReports = !_showAllReports)),
            HealthCard(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: Column(children: [
                for (final report
                    in _reports.take(_showAllReports ? _reports.length : 3))
                  _ReportSourceCard(
                    metricCount: grouped[report.id] ?? 0,
                    report: report,
                    onTap: () async {
                      await Navigator.of(context).push(CupertinoPageRoute<void>(
                          builder: (_) =>
                              ReportDetailPage(reportId: report.id)));
                      if (mounted) await _reload();
                    },
                  ),
              ]),
            ),
          ],
          if (!widget.isExample && _longTerm.isNotEmpty) ...[
            const HealthSectionHeader('长期关注'),
            _LongTermCard(names: _longTerm),
          ],
          if (_coreMetrics.isNotEmpty) ...[
            const HealthSectionHeader('检查指标'),
            if (widget.isExample)
              for (final m in _area.metrics) ...[
                _EvidenceCard(metric: m),
                const SizedBox(height: 12),
              ]
            else ...[
              ..._groupedMetricCards(_attentionMetrics),
              if (_attentionMetrics.isEmpty)
                ..._groupedMetricCards(_normalMetrics)
              else ...[
                NormalItemsToggle(
                  expanded: _showNormalMetrics,
                  hiddenCount: _normalMetrics.length,
                  onTap: () =>
                      setState(() => _showNormalMetrics = !_showNormalMetrics),
                ),
                if (_showNormalMetrics) ...[
                  const SizedBox(height: 12),
                  ..._groupedMetricCards(_normalMetrics),
                ],
              ],
            ],
          ],
          if (!widget.isExample && _referenceMetrics.isNotEmpty) ...[
            const HealthSectionHeader('其他指标'),
            const Padding(
              padding: EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                '以下指标仅收录展示，不参与本部位判断',
                style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
              ),
            ),
            ..._groupedMetricCards(_referenceMetrics, muted: true),
          ],
          if (key != null || _dailyByType.isNotEmpty) ...[
            const HealthSectionHeader('历史趋势'),
            if (key != null)
              _TrendEntryCard(
                metric: key,
                onTap:
                    widget.isExample ? null : () => _openHistoryByEvidence(key),
              ),
            for (final d in _dailyByType.values) ...[
              if (key != null || d != _dailyByType.values.first)
                const SizedBox(height: 12),
              _DailyTrendCard(
                record: d,
                onTap:
                    widget.isExample ? null : () => _openDailyHistory(d.type),
              ),
            ],
          ],
          if (_area.metrics.isNotEmpty) const _DisclaimerCard(),
        ],
      ],
    );
  }

  Future<void> _addForArea() async {
    await showAddDataSheet(context,
        contextArea: _area.name,
        onRecheck: _recheck == null ? _setRecheckForArea : _openRecheck,
        hasRecheck: _recheck != null);
    refreshWhenVisible(_reload);
  }

  /// 把指标卡片按「指标分类」（血糖 / 电解质 / 肝功能…）分组渲染。
  /// 只有一个分类时不显示小标题，避免多余层级。
  List<Widget> _groupedMetricCards(List<BodyAreaMetricEvidence> list,
      {bool muted = false}) {
    if (list.isEmpty) return const [];
    final groups = <String, List<BodyAreaMetricEvidence>>{};
    for (final m in list) {
      groups.putIfAbsent(m.groupLabel, () => []).add(m);
    }
    final showHeaders = groups.length > 1;
    final out = <Widget>[];
    groups.forEach((label, items) {
      if (showHeaders) {
        out.add(Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 4),
          child: Text(
            label,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ));
      }
      out.add(Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: HealthCard(
          padding: const EdgeInsets.fromLTRB(18, 6, 18, 6),
          child: Column(
            children: [
              for (final m in items)
                _RealMetricRow(
                  metric: m,
                  muted: muted,
                  onTap: muted && !m.standardized
                      ? null
                      : () => _openHistoryByEvidence(m),
                ),
            ],
          ),
        ),
      ));
    });
    return out;
  }

  Future<void> _openDailyHistory(String type) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => DailyHistoryPage(type: type)),
    );
    if (mounted) _reload();
  }

  Future<void> _openHistoryByEvidence(BodyAreaMetricEvidence metric) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => MetricHistoryPage(
          metricId: metric.metricId,
          metricName: metric.name,
          unit: _unitFromValueText(metric.valueText),
        ),
      ),
    );
    if (mounted) _reload();
  }

  Future<void> _openRecheck() async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const RemindersPage()),
    );
  }

  /// 在本页就地设一条「复查 <本系统>」提醒——不跳去指标历史页（那页又是一堆复查卡片）。
  Future<void> _setRecheckForArea() async {
    final repo = appRepository;
    if (repo == null) return;
    final months = await showCupertinoModalPopup<int>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const Text('多久之后复查？'),
        actions: [
          for (final m in const [1, 3, 6, 12])
            CupertinoActionSheetAction(
              onPressed: () => Navigator.pop(ctx, m),
              child: Text('$m 个月后'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(ctx),
          child: const Text('取消'),
        ),
      ),
    );
    if (months == null) return;
    final due = DateTime.now().add(Duration(days: months * 30));
    await repo.insertReminder(
      kind: 'recheck',
      title: '复查 ${widget.area.name}',
      detail: '${widget.area.name} · 手动设置',
      dueDate: due,
      sourceType: 'user',
      areaName: widget.area.name,
      recommendedDate: due,
    );
    await NotificationService.instance.requestPermission();
    await syncReminders();
  }
}

class _RealMetricRow extends StatelessWidget {
  final BodyAreaMetricEvidence metric;
  final VoidCallback? onTap;

  /// 弱化显示（「其他指标」区）：状态用灰字而非彩色 chip，附「未标准化 / 仅供参考」。
  final bool muted;

  const _RealMetricRow({
    required this.metric,
    required this.onTap,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final hasRange = metric.referenceMin != null && metric.referenceMax != null;
    final dateText =
        metric.measuredAt == null ? '' : ' · ${formatDate(metric.measuredAt!)}';
    final tag =
        !metric.standardized ? '未标准化' : (metric.advisoryOnly ? '仅供参考' : '');
    return HealthRow(
      title: metric.name,
      subtitle: '${metric.valueText}'
          '${hasRange ? ' · 参考 ${_fmt(metric.referenceMin!)}–${_fmt(metric.referenceMax!)}' : ''}'
          '$dateText'
          '${muted && tag.isNotEmpty ? ' · $tag' : ''}',
      trailing: muted
          ? Text(
              metric.status,
              style:
                  const TextStyle(fontSize: 13, color: AppColors.textSecondary),
            )
          : StatusChip(
              text: metric.status,
              color: valueStatusColor(metric.status),
            ),
      onTap: onTap,
    );
  }
}

class _EvidenceCard extends StatelessWidget {
  final BodyAreaMetricEvidence metric;

  const _EvidenceCard({required this.metric});

  @override
  Widget build(BuildContext context) {
    return HealthStatusCard(
      title: metric.name,
      value: metric.valueText,
      status: metric.status,
    );
  }
}

/// 日常记录（血压 / 血糖 / 体重 / 心率 / 腰围）的趋势入口卡，点进 DailyHistoryPage。
class _DailyTrendCard extends StatelessWidget {
  final DailyHealthRecord record;
  final VoidCallback? onTap;

  const _DailyTrendCard({required this.record, this.onTap});

  @override
  Widget build(BuildContext context) {
    return HealthCard(
      onTap: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${dailyReadingHint(record.type, record.value1, record.value2)}'
                  '${record.unit.isEmpty ? '' : ' ${record.unit}'}',
                  style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w600,
                      color: AppColors.textPrimary),
                ),
                const SizedBox(height: 3),
                Text(
                  '日常记录 · ${formatDate(record.measuredAt)}',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          const Icon(CupertinoIcons.chevron_forward,
              size: 16, color: AppColors.textSecondary),
        ],
      ),
    );
  }
}

class _TrendEntryCard extends StatelessWidget {
  final BodyAreaMetricEvidence metric;
  final VoidCallback? onTap;

  const _TrendEntryCard({required this.metric, this.onTap});

  @override
  Widget build(BuildContext context) {
    return HealthStatusCard(
      title: metric.name,
      status: metric.status,
      subtitle: onTap == null ? '导入真实数据后可查看完整历史趋势' : '点击查看该指标的历史趋势',
      onTap: onTap,
    );
  }
}

class _ReportSourceCard extends StatelessWidget {
  final int metricCount;
  final ReportHeader report;
  final VoidCallback onTap;
  const _ReportSourceCard(
      {required this.metricCount, required this.report, required this.onTap});

  Future<void> _openOriginal(BuildContext context) async {
    final repo = appRepository;
    if (repo == null) return;
    try {
      final item = await repo.getReportById(report.id);
      if (!context.mounted ||
          item == null ||
          item.profileId != repo.activeProfileId) {
        return;
      }
      final path = item.sourceImagePath;
      if (path == null || path.isEmpty) {
        showToast(context, '这份报告没有原件');
        return;
      }
      await Navigator.of(context).push(CupertinoPageRoute<void>(
        builder: (viewer) => OriginalReportPage(
            path: path,
            onShare: () async {
              try {
                if (!await shareReport(item) && viewer.mounted) {
                  showToast(viewer, '没有可分享的内容');
                }
              } catch (_) {
                if (viewer.mounted) showToast(viewer, '分享失败，请重试');
              }
            }),
      ));
    } catch (_) {
      if (context.mounted) showToast(context, '无法打开原件，请重试');
    }
  }

  @override
  Widget build(BuildContext context) {
    final type = report.reportType.trim();
    return HealthRow(
      title: type.isEmpty ? '检查报告' : type,
      subtitle: [
        formatDate(report.reportDate),
        if (report.hospitalName.trim().isNotEmpty) report.hospitalName.trim(),
        if (metricCount > 0) '$metricCount 项指标',
      ].join(' · '),
      trailing: report.hasOriginal
          ? CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () => _openOriginal(context),
              child: const Text('原件', style: TextStyle(fontSize: 15)))
          : const Icon(CupertinoIcons.chevron_forward,
              size: 15, color: CupertinoColors.systemGrey2),
      onTap: onTap,
    );
  }
}

class _LongTermCard extends StatelessWidget {
  final List<String> names;
  const _LongTermCard({required this.names});

  @override
  Widget build(BuildContext context) {
    return HealthCard(
      child: Text(
        names.join('、'),
        style: const TextStyle(fontSize: 15, color: AppColors.textPrimary),
      ),
    );
  }
}

class _DisclaimerCard extends StatelessWidget {
  const _DisclaimerCard();

  @override
  Widget build(BuildContext context) {
    return const HealthCard(
      child: Text(
        '当前状态由已记录数据和参考范围整理得出，用于提示、趋势展示和来源追溯，不等同于医学诊断。',
        style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
      ),
    );
  }
}

String _fmt(double v) {
  if (v == v.roundToDouble()) return v.toStringAsFixed(0);
  return v.toString();
}

String _unitFromValueText(String valueText) {
  final parts = valueText.trim().split(RegExp(r'\s+'));
  if (parts.length <= 1) return '';
  return parts.sublist(1).join(' ');
}
