import 'package:drift/native.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:health_archive/data/app_database.dart';
import 'package:health_archive/data/health_repository.dart';
import 'package:health_archive/main.dart';
import 'package:health_archive/pages/original_report_page.dart';
import 'package:health_archive/models/body_area_health.dart';
import 'package:health_archive/models/body_directory.dart';
import 'package:health_archive/utils/imaging_text_parse.dart';

void main() {
  late AppDatabase db;
  late HealthRepository repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    appRepository = repo = HealthRepository(db);
    await repo.ensureDefaultPersonProfile();
  });

  tearDown(() async {
    appRepository = null;
    await db.close();
  });

  Future<int> report(String type, int day) => repo.insertReport(
        hospitalName: '示例医院',
        reportType: type,
        reportDate: DateTime(2026, 8, day),
        recognitionStatus: 'confirmed',
      );

  Future<void> body(WidgetTester t) async {
    t.view.physicalSize = const Size(375, 812);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(const HealthArchiveApp());
    await t.pumpAndSettle();
    await t.tap(find.descendant(
        of: find.byType(CupertinoTabBar), matching: find.text('身体')));
    await t.pumpAndSettle();
  }

  test('标准名称可回读，旧版别名和新增部位均可检索', () {
    for (final name in coreBodyAreaOrder) {
      expect(bodyAreaForSystem(name), name);
    }
    expect(normalizeReportArea('甲状腺'), '内分泌/代谢');
    expect(matchesBodyArea('骨骼关节', '膝盖'), isTrue);
    expect(guessBodyAreas('颅脑 MRI、乳腺超声、牙周检查、肌腱超声'),
        containsAll(['脑与神经', '乳腺', '口腔牙齿', '肌肉与软组织']));
  });

  test('同份报告关联多部位不重复，跨日期保留历史，遗漏部位进入待归类', () async {
    final a = await report('化验单', 1);
    final b = await report('复查', 9);
    final c = await report('其他资料', 5);
    await repo.setReportOrgans(a, ['肝胆', '肾脏/泌尿']);
    for (final id in [a, b]) {
      await repo.insertMetric(
          metricId: 'ALT',
          metricName: 'ALT',
          value: 12,
          unit: 'U/L',
          referenceMin: null,
          referenceMax: null,
          status: '正常',
          bodySystem: '肝脏',
          measuredAt: DateTime(2026, 8, id),
          reportId: id);
    }
    final d = BodyDirectory(await repo.getReportHeaders(),
        await repo.getAllMetrics(), await repo.getAllReportOrganLinks());
    expect(d.byArea['肝胆']!.map((r) => r.id), [b, a]);
    expect(d.byArea['肾脏/泌尿']!.single.id, a);
    expect(d.unassigned.single.id, c);
    final other = await repo.insertPersonProfile(displayName: '家人');
    await repo.setActiveProfileId(other);
    expect(await repo.getReportHeaders(), isEmpty);
    await expectLater(repo.setReportOrgans(a, ['心血管']), throwsStateError);
    await repo.setActiveProfileId(HealthRepository.defaultProfileId);
    expect(await repo.getReportOrgans(a), contains('肝胆'));
  });

  testWidgets('没有指标的影像可从目录找到，默认只展示最新三份', (t) async {
    for (var i = 1; i <= 4; i++) {
      await repo.setReportOrgans(await report('影像$i', i), ['肾脏/泌尿']);
    }
    await repo.insertReminder(
        kind: 'recheck', title: '复查肾脏', dueDate: DateTime(2026));
    await body(t);
    expect(find.textContaining('4 份报告'), findsOneWidget);
    await t.tap(find.text('肾脏/泌尿'));
    await t.pumpAndSettle();
    expect(find.text('影像4'), findsOneWidget);
    expect(find.text('影像1'), findsNothing);
    expect(find.text('检查指标'), findsNothing);
    await t.tap(find.text('全部 4 份'));
    await t.pumpAndSettle();
    expect(find.text('影像1'), findsOneWidget);
  });

  testWidgets('待归类可选多个部位，返回目录后立即更新', (t) async {
    final id = await report('门诊病历', 8);
    await body(t);
    for (final label in ['待归类报告', '门诊病历', '选择身体部位', '脑与神经', '心血管', '完成']) {
      await t.tap(find.text(label).first);
      await t.pumpAndSettle();
    }
    expect(await repo.getReportOrgans(id), unorderedEquals(['脑与神经', '心血管']));
    await t.tap(find.byType(CupertinoNavigationBarBackButton).first);
    await t.pumpAndSettle();
    expect(find.text('待归类报告'), findsNothing);
    expect(find.textContaining('1 份报告'), findsNWidgets(2));
  });

  testWidgets('空档案可按器官别名找到部位并进入新增入口', (t) async {
    await body(t);
    await t.enterText(find.byType(CupertinoSearchTextField), '甲状腺');
    await t.pumpAndSettle();
    await t.tap(find.text('内分泌/代谢'));
    await t.pumpAndSettle();
    await t.tap(find.text('添加检查资料'));
    await t.pumpAndSettle();
    expect(find.text('从文件导入'), findsOneWidget);
  });

  testWidgets('点原件直接进入预览，提醒仅在加号里出现', (t) async {
    final id = await repo.insertReport(
        hospitalName: '医院',
        reportDate: DateTime(2026),
        reportType: '超声',
        sourceImagePath: '/test/missing.jpg');
    await repo.setReportOrgans(id, ['肝胆']);
    await body(t);
    await t.tap(find.text('肝胆'));
    await t.pumpAndSettle();
    expect(find.text('设置复查提醒'), findsNothing);
    await t.tap(find.text('原件'));
    await t.pumpAndSettle();
    expect(find.byType(OriginalReportPage), findsOneWidget);
    Navigator.of(t.element(find.byType(OriginalReportPage))).pop();
    await t.pumpAndSettle();
    await t.tap(find.byIcon(CupertinoIcons.add));
    await t.pumpAndSettle();
    expect(find.text('设置复查提醒'), findsOneWidget);
  });

  testWidgets('录入页面被核对页替换后，在返回时刷新目录', (t) async {
    await body(t);
    await t.tap(find.text('添加健康资料'));
    await t.pumpAndSettle();
    await t.tap(find.text('新增用药'));
    await t.pumpAndSettle();
    final nav = Navigator.of(t.element(find.text('药物名称')));
    nav.pushReplacement(CupertinoPageRoute<void>(
        builder: (_) => const CupertinoPageScaffold(child: Text('模拟核对'))));
    await t.pumpAndSettle();
    await repo.setReportOrgans(await report('检查', 3), ['呼吸系统']);
    nav.pop();
    await t.pumpAndSettle();
    expect(find.text('呼吸系统'), findsOneWidget);
  });

  testWidgets('按器官筛选记录包含显式关联的影像', (t) async {
    await repo.setReportOrgans(await report('CT', 1), ['肾脏/泌尿']);
    await report('超声', 2);
    await t.pumpWidget(const HealthArchiveApp());
    await t.pumpAndSettle();
    for (final label in ['记录', '筛选', '肾脏/泌尿', '应用']) {
      final target = find.text(label).last;
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }
    expect(find.text('CT · 图文报告'), findsOneWidget);
    expect(find.text('超声 · 图文报告'), findsNothing);
  });
}
