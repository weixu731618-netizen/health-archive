import 'package:drift/drift.dart' as drift;
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../data/app_database.dart';
import '../main.dart';
import '../widgets/ios_nav.dart';
import '../widgets/health_ui.dart';
import '../widgets/toast.dart';
import '../widgets/current_profile_badge.dart';
import '../services/notification_service.dart';
import '../utils/format.dart';
import '../utils/reminder_schedule.dart';

/// 用药记录页（MVP）：真实可增删改存。
class MedicationPage extends StatefulWidget {
  const MedicationPage({super.key});

  @override
  State<MedicationPage> createState() => _MedicationPageState();
}

class _MedicationPageState extends State<MedicationPage> {
  List<Medication> _items = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    final repo = appRepository;
    if (repo != null) {
      final list = await repo.getAllMedications();
      if (mounted) {
        setState(() {
          _items = list;
          _loading = false;
        });
      }
    } else if (mounted) {
      setState(() => _loading = false);
    }
  }

  Future<void> _addOrEdit([Medication? existing]) async {
    final r = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
          builder: (_) => MedicationEditPage(medication: existing)),
    );
    if (r == true) _load();
  }

  Future<void> _delete(Medication m) async {
    final ok = await showCupertinoDialog<bool>(
      context: context,
      builder: (ctx) => CupertinoAlertDialog(
        title: const Text('删除这条用药记录？'),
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
    if (ok != true) return;
    final repo = appRepository;
    if (repo != null) {
      await repo.deleteMedication(m.id);
      await repo.deleteMedicationReminder(m.id);
      await syncReminders();
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return IosLargeTitleScaffold(
      title: '用药记录',
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
      trailing: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: const Size(32, 32),
        onPressed: () => _addOrEdit(),
        child: const Icon(CupertinoIcons.add, size: 24),
      ),
      children: _loading
          ? const [
              Padding(
                padding: EdgeInsets.only(top: 80),
                child: Center(child: CupertinoActivityIndicator()),
              )
            ]
          : _items.isEmpty
              ? const [
                  Padding(
                    padding: EdgeInsets.only(top: 60),
                    child: Center(
                      child: Text('暂无用药记录，点右上角 + 添加',
                          style: TextStyle(
                              fontSize: 14, color: AppColors.textSecondary)),
                    ),
                  )
                ]
              : [
                  for (final m in _items) ...[
                    _medCard(m),
                    const SizedBox(height: 12),
                  ],
                ],
    );
  }

  Widget _medCard(Medication m) {
    final detail = [
      if (m.dosage != null)
        '${m.dosage}${m.dosageUnit ?? ''}'
      else if (m.dosageUnit != null)
        m.dosageUnit!,
      if ((m.usage ?? '').isNotEmpty) m.usage!,
      if (m.timesPerDay != null) '每日 ${m.timesPerDay ?? ''} 次',
      if (m.startDate != null) '起 ${formatDate(m.startDate!)}',
      if (m.endDate != null) '止 ${formatDate(m.endDate!)}',
    ].join(' · ');
    return HealthCard(
      onTap: () => _addOrEdit(m),
      padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
      child: Row(
        children: [
          const Icon(CupertinoIcons.capsule,
              size: 22, color: AppColors.primary),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m.name,
                    style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.textPrimary)),
                const SizedBox(height: 2),
                Text(
                  '${m.status}${detail.isEmpty ? '' : ' · $detail'}'
                  '${(m.notes ?? '').isEmpty ? '' : ' · ${m.notes}'}',
                  style: const TextStyle(
                      fontSize: 13, color: AppColors.textSecondary),
                ),
              ],
            ),
          ),
          CupertinoButton(
            padding: const EdgeInsets.all(8),
            minimumSize: const Size(0, 0),
            onPressed: () => _delete(m),
            child: const Icon(CupertinoIcons.delete,
                size: 20, color: AppColors.abnormal),
          ),
        ],
      ),
    );
  }
}

class MedicationEditPage extends StatefulWidget {
  final Medication? medication;
  const MedicationEditPage({super.key, this.medication});

  @override
  State<MedicationEditPage> createState() => _MedicationEditPageState();
}

class _MedicationEditPageState extends State<MedicationEditPage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _dosageCtrl;
  late final TextEditingController _unitCtrl;
  late final TextEditingController _usageCtrl;
  late final TextEditingController _timesCtrl;
  late final TextEditingController _notesCtrl;
  late String _status = '当前使用';
  DateTime? _start;
  DateTime? _end;
  String? _conditionCode;

  // B2：服药提醒
  bool _remindEnabled = false;
  bool _wasEnabled = false;
  bool _saving = false;
  bool _loadingReminder = false;
  List<String> _remindTimes = const [];

  bool get _isEdit => widget.medication != null;

  static const List<String> _options = ['当前使用', '已停用'];

  @override
  void initState() {
    super.initState();
    final m = widget.medication;
    _nameCtrl = TextEditingController(text: m?.name ?? '');
    _dosageCtrl = TextEditingController(text: m?.dosage ?? '');
    _unitCtrl = TextEditingController(text: m?.dosageUnit ?? '');
    _usageCtrl = TextEditingController(text: m?.usage ?? '');
    _timesCtrl = TextEditingController(text: m?.timesPerDay ?? '');
    _notesCtrl = TextEditingController(text: m?.notes ?? '');
    _status = m?.status ?? '当前使用';
    _start = m?.startDate;
    _end = m?.endDate;
    _conditionCode = m?.conditionCode;
    if (m != null) {
      _loadingReminder = true;
      _loadReminder();
    }
  }

  Future<void> _loadReminder() async {
    final m = widget.medication;
    final repo = appRepository;
    try {
      if (m == null || repo == null) return;
      final existing = await repo.getMedicationReminder(m.id);
      if (existing != null && mounted) {
        _wasEnabled = _remindEnabled = existing.enabled;
        _remindTimes =
            parseDailyTimes(existing.dailyTimes).map((t) => t.text).toList();
      }
    } catch (_) {
      if (mounted) showToast(context, '无法读取提醒，请返回后重试');
      return;
    }
    if (mounted) setState(() => _loadingReminder = false);
  }

  void _ensureTimes() {
    if (_remindTimes.isEmpty) {
      _remindTimes =
          defaultMedicationTimes(timesPerDayCount(_timesCtrl.text.trim()));
    }
  }

  Future<void> _editTime(int index) async {
    final parts = _remindTimes[index].split(':');
    final now = DateTime.now();
    final picked = await pickCupertinoDate(
      context,
      initial: DateTime(
          now.year,
          now.month,
          now.day,
          int.tryParse(parts[0]) ?? 9,
          int.tryParse(parts.length > 1 ? parts[1] : '0') ?? 0),
      mode: CupertinoDatePickerMode.time,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _remindTimes[index] =
          '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
      _remindTimes =
          parseDailyTimes(_remindTimes.join(',')).map((t) => t.text).toList();
    });
  }

  @override
  void dispose() {
    for (final c in [
      _nameCtrl,
      _dosageCtrl,
      _unitCtrl,
      _usageCtrl,
      _timesCtrl,
      _notesCtrl
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || _loadingReminder || !_formKey.currentState!.validate()) {
      return;
    }
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) return;
    final repo = appRepository;
    if (repo == null) return;
    setState(() => _saving = true);
    try {
      final profileId = widget.medication?.profileId ?? repo.activeProfileId;
      final needsSync = _remindEnabled || _wasEnabled;
      if (_remindEnabled) _ensureTimes();
      await repo.runInTransaction(() async {
        int medId;
        if (_isEdit) {
          final m = widget.medication!;
          final updated = m.copyWith(
            name: name,
            dosage: drift.Value(_dosageCtrl.text.trim().isEmpty
                ? null
                : _dosageCtrl.text.trim()),
            dosageUnit: drift.Value(
                _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim()),
            usage: drift.Value(
                _usageCtrl.text.trim().isEmpty ? null : _usageCtrl.text.trim()),
            timesPerDay: drift.Value(
                _timesCtrl.text.trim().isEmpty ? null : _timesCtrl.text.trim()),
            startDate: drift.Value(_start),
            endDate: drift.Value(_end),
            status: _status,
            notes: drift.Value(
                _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim()),
            conditionCode: drift.Value(_conditionCode),
          );
          await repo.updateMedication(updated);
          medId = m.id;
        } else {
          medId = await repo.insertMedication(
            profileId: profileId,
            name: name,
            dosage: _dosageCtrl.text.trim().isEmpty
                ? null
                : _dosageCtrl.text.trim(),
            dosageUnit:
                _unitCtrl.text.trim().isEmpty ? null : _unitCtrl.text.trim(),
            usage:
                _usageCtrl.text.trim().isEmpty ? null : _usageCtrl.text.trim(),
            timesPerDay:
                _timesCtrl.text.trim().isEmpty ? null : _timesCtrl.text.trim(),
            startDate: _start,
            endDate: _end,
            status: _status,
            notes:
                _notesCtrl.text.trim().isEmpty ? null : _notesCtrl.text.trim(),
            conditionCode: _conditionCode,
          );
        }

        if (needsSync) {
          final dose = [
            if (_dosageCtrl.text.trim().isNotEmpty)
              '${_dosageCtrl.text.trim()}${_unitCtrl.text.trim()}',
          ].join();
          await repo.setMedicationReminder(
            medicationId: medId,
            profileId: profileId,
            medName: name,
            times: _remindEnabled ? _remindTimes : const [],
            enabled: _remindEnabled,
            detail: dose.isEmpty ? null : '每次 $dose',
          );
        }
      });
      if (_remindEnabled && !_wasEnabled) {
        await NotificationService.instance.requestPermission();
      }
      if (needsSync) await syncReminders();
      if (mounted) Navigator.of(context).pop(true);
    } catch (_) {
      if (mounted) showToast(context, '保存失败，请重试');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: archiveNavigationBar(_isEdit ? '编辑用药' : '新增用药',
          trailing: CupertinoButton(
            padding: EdgeInsets.zero,
            onPressed: _saving || _loadingReminder ? null : _save,
            child:
                _saving ? const CupertinoActivityIndicator() : const Text('保存'),
          )),
      body: Form(
        key: _formKey,
        child: AbsorbPointer(
            absorbing: _saving,
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                const CurrentProfileBadge(),
                HealthCard(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                  child: Column(
                    children: [
                      HealthFieldRow(
                        label: '药物名称',
                        child: TextFormField(
                          controller: _nameCtrl,
                          decoration: _input('必填'),
                          validator: (v) => (v == null || v.trim().isEmpty)
                              ? '请输入药物名称'
                              : null,
                        ),
                      ),
                      HealthFieldRow(
                        label: '每次剂量',
                        child: Row(children: [
                          Expanded(
                              child: TextFormField(
                                  controller: _dosageCtrl,
                                  decoration: _input('数值'))),
                          const SizedBox(width: 10),
                          Expanded(
                              child: TextFormField(
                                  controller: _unitCtrl,
                                  decoration: _input('单位'))),
                        ]),
                      ),
                      HealthFieldRow(
                          label: '每日次数',
                          child: TextFormField(
                              controller: _timesCtrl,
                              decoration: _input('选填'))),
                      HealthFieldRow(
                        label: '用法',
                        child: TextFormField(
                          controller: _usageCtrl,
                          decoration: _input('口服 / 饭前 / 饭后…（选填）'),
                        ),
                      ),
                      HealthFieldRow(
                        label: '开始日期',
                        onTap: () => _pickDate(true),
                        child: _rowValue(
                            _start == null ? '未填' : formatDate(_start!)),
                      ),
                      HealthFieldRow(
                        label: '结束日期',
                        onTap: () => _pickDate(false),
                        child:
                            _rowValue(_end == null ? '未填' : formatDate(_end!)),
                      ),
                      HealthFieldRow(
                        label: '备注',
                        child: TextFormField(
                          controller: _notesCtrl,
                          maxLines: 2,
                          decoration: _input('选填'),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                CupertinoSlidingSegmentedControl<String>(
                  groupValue: _status,
                  children: {
                    for (final option in _options) option: Text(option)
                  },
                  onValueChanged: (v) {
                    if (v != null) setState(() => _status = v);
                  },
                ),
                const SizedBox(height: 14),
                HealthCard(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          const Expanded(
                              child:
                                  Text('服药提醒', style: TextStyle(fontSize: 16))),
                          if (_loadingReminder)
                            const CupertinoActivityIndicator()
                          else
                            CupertinoSwitch(
                              value: _remindEnabled,
                              onChanged: (v) => setState(() {
                                _remindEnabled = v;
                                if (v) _ensureTimes();
                              }),
                            ),
                        ],
                      ),
                      if (_remindEnabled) ...[
                        const SizedBox(height: 12),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (var i = 0; i < _remindTimes.length; i++)
                                ChoicePill(
                                  label: _remindTimes[i],
                                  selected: true,
                                  onTap: () => _editTime(i),
                                ),
                              ChoicePill(
                                label: '＋ 加时间',
                                selected: false,
                                onTap: () => setState(() {
                                  _remindTimes = parseDailyTimes(
                                          [..._remindTimes, '12:00'].join(','))
                                      .map((t) => t.text)
                                      .toList();
                                }),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            )),
      ),
    );
  }

  Widget _rowValue(String v) => Align(
        alignment: Alignment.centerRight,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            Text(v,
                style: const TextStyle(
                    fontSize: 15, color: AppColors.textPrimary)),
            const SizedBox(width: 4),
            const Icon(CupertinoIcons.chevron_forward,
                size: 15, color: AppColors.textSecondary),
          ],
        ),
      );

  Future<void> _pickDate(bool isStart) async {
    FocusScope.of(context).unfocus();
    final p = await pickCupertinoDate(
      context,
      initial: (isStart ? _start : (_end ?? _start)) ?? DateTime.now(),
      minimumDate: DateTime(1990),
      maximumDate: DateTime.now().add(const Duration(days: 365 * 3)),
    );
    if (mounted && p != null) setState(() => isStart ? _start = p : _end = p);
  }

  InputDecoration _input(String hint) => InputDecoration(
        isCollapsed: true,
        border: InputBorder.none,
        hintText: hint,
        hintStyle:
            const TextStyle(fontSize: 15, color: AppColors.textSecondary),
      );
}
