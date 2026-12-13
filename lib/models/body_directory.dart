import '../data/app_database.dart';
import '../data/health_repository.dart';
import 'body_area_health.dart';

/// 同一个部位的常见检索词。只影响查找入口，不对历史报告做推断或改写。
const areaAliases = <String, String>{
  '脑与神经': '头颅 颅脑 大脑 小脑 神经系统 脊髓',
  '心血管': '心脏 心电图 冠脉 血压 血脂 颈动脉',
  '呼吸系统': '肺 胸部 气管 支气管',
  '消化系统': '胃 肠 食管 脾脏',
  '肝胆': '肝脏 胆囊 胆管 肝功能',
  '胰腺': '胰脏',
  '肾脏/泌尿': '肾功能 尿常规 膀胱 输尿管 肌酐 结石',
  '内分泌/代谢': '甲状腺 血糖 糖化 糖尿病 体重 腰围',
  '血液系统': '血常规 凝血 淋巴 骨髓',
  '眼睛': '眼底 视力 视网膜 眼科',
  '耳鼻喉': '咽喉 听力 鼻窦',
  '口腔牙齿': '牙科 牙周 牙片 牙根',
  '骨骼关节': '骨科 骨密度 膝盖 半月板 颈椎 腰椎 脊柱',
  '皮肤与足部': '皮下 脚',
  '生殖系统': '妇科 男科 子宫 卵巢 前列腺',
  '乳腺': '乳房 双乳',
  '肌肉与软组织': '肌腱 韧带 筋膜',
};

bool matchesBodyArea(String area, String search) {
  final query = search.trim();
  return area.contains(query) || (areaAliases[area]?.contains(query) ?? false);
}

/// 兼容旧版保存的单个器官名；未知名称保留供用户核对。
String normalizeReportArea(String raw) {
  final mapped = bodyAreaForSystem(raw);
  return mapped == '其他' ? raw.trim() : mapped;
}

/// 每份报告保留手选部位和全部历史指标所涉及的部位，按报告 ID 去重。
Map<int, Set<String>> reportAreasById(
  Iterable<HealthMetric> metrics,
  Map<int, List<String>> links,
) {
  final areas = <int, Set<String>>{
    for (final e in links.entries)
      e.key: e.value
          .map(normalizeReportArea)
          .where(coreBodyAreaOrder.contains)
          .toSet(),
  };
  for (final m in metrics) {
    final id = m.reportId;
    if (id == null) continue;
    final area = bodyAreaForSystem(m.bodySystem);
    if (area == '其他' && m.metricId == 'UNKNOWN') continue;
    areas.putIfAbsent(id, () => {}).add(area);
  }
  return areas;
}

class BodyDirectory {
  final Map<String, List<ReportHeader>> byArea = {};
  final List<ReportHeader> unassigned = [];

  /// [reports] 由仓库按检查日期倒序返回。只纳入当前成员实际存在的报告。
  BodyDirectory(List<ReportHeader> reports, List<HealthMetric> metrics,
      Map<int, List<String>> links) {
    final areas = reportAreasById(metrics, links);
    for (final report in reports) {
      final names = areas[report.id];
      if (names == null || names.isEmpty) {
        unassigned.add(report);
      } else {
        for (final name in names) {
          byArea.putIfAbsent(name, () => []).add(report);
        }
      }
    }
  }
}
