import '../data/app_database.dart';
import '../models/chronic_condition_dictionary.dart';
import '../models/followup_template.dart';

/// 慢病升级 步骤4：随访计划自动排期（纯计算）。
///
/// 对每个慢病、每个随访项，算出「下次该查的日期」：
///   dueDate = 锚点 + 建议间隔
/// 锚点 = 以下里最新的一个：该项相关指标 / 日常的最近记录、上次「已复查」时间、
/// 疾病确诊日期。没有锚点时沿用已有排期，仅首次从今天起算。

class PlannedFollowUp {
  final String conditionCode;
  final String conditionName;
  final String itemKey;
  final String itemLabel;
  final String title;
  final String? detail;
  final DateTime dueDate;

  const PlannedFollowUp({
    required this.conditionCode,
    required this.conditionName,
    required this.itemKey,
    required this.itemLabel,
    required this.title,
    required this.detail,
    required this.dueDate,
  });

  /// 幂等对齐键：同 (慢病, 随访项) 只保留一条。
  String get dedupeKey => '$conditionCode|$itemKey';
}

/// 规划一个档案的全部随访项。
///
/// [lastCompletedByKey]：dedupeKey → 上次标记「已复查」的时间。
List<PlannedFollowUp> planFollowUps({
  required List<Disease> chronicDiseases,
  required List<HealthMetric> metrics,
  required List<DailyHealthRecord> daily,
  Map<String, DateTime> lastCompletedByKey = const {},
  Map<String, DateTime> existingDueByKey = const {},
  DateTime? now,
}) {
  final ts = now ?? DateTime.now();
  final out = <PlannedFollowUp>[];
  final seen = <String>{};

  // 每类历史记录只遍历一次，多个随访项可复用最近日期。
  final latestMetrics = <String, DateTime>{};
  final latestDaily = <String, DateTime>{};
  void remember(Map<String, DateTime> dates, String key, DateTime date) {
    final previous = dates[key];
    if (previous == null || date.isAfter(previous)) dates[key] = date;
  }

  for (final metric in metrics) {
    remember(latestMetrics, metric.metricId, metric.measuredAt);
  }
  for (final record in daily) {
    remember(latestDaily, record.type, record.measuredAt);
  }

  for (final disease in chronicDiseases) {
    final code = disease.conditionCode;
    if (code == null) continue;
    final tpl = followUpTemplateFor(code);
    if (tpl == null) continue;
    final condName = findChronicCondition(code)?.name ?? disease.name;

    for (final item in tpl.items) {
      final key = '$code|${item.key}';
      if (!seen.add(key)) continue; // 同一档案同病去重

      final anchors = <DateTime>[
        for (final id in item.metricIds)
          if (latestMetrics[id] case final d?) d,
        for (final type in item.dailyTypes)
          if (latestDaily[type] case final d?) d,
        if (lastCompletedByKey[key] case final d?) d,
        if (disease.foundDate case final d?) d,
      ];
      // 每次刷新都从今天起算会让首个随访永远无法到期。
      final due = anchors.isEmpty
          ? existingDueByKey[key] ?? ts.add(item.interval)
          : anchors.reduce((a, b) => a.isAfter(b) ? a : b).add(item.interval);

      out.add(PlannedFollowUp(
        conditionCode: code,
        conditionName: condName,
        itemKey: item.key,
        itemLabel: item.label,
        // 标题只放复查项本身；关联的慢性病名字通过 conditionCode 在详情页体现，
        // 不在首页 / 提醒列表标题里高频重复疾病名。
        title: item.label,
        detail: item.note.isEmpty
            ? '关联长期关注：$condName · 建议${item.intervalText}检查一次'
            : '关联长期关注：$condName · 建议${item.intervalText}检查一次。${item.note}',
        dueDate: due,
      ));
    }
  }

  out.sort((a, b) => a.dueDate.compareTo(b.dueDate));
  return out;
}
