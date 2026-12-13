import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../widgets/ios_nav.dart';

import '../main.dart';
import '../widgets/health_ui.dart';
import '../widgets/ios_button.dart';
import '../models/body_area_health.dart';
import '../utils/image_storage.dart';
import '../utils/pdf_support.dart';
import '../widgets/archive_group.dart';

import '../widgets/current_profile_badge.dart';
import '../widgets/error_note.dart';
import '../widgets/privacy_note.dart';
import 'report_recognition_flow.dart';

enum ImportSource { gallery, file }

/// 报告导入页（上传）：选择化验单图片或 PDF -> 识别（走共享 [startReportRecognitionFlow]）。
class ReportImportPage extends StatefulWidget {
  /// 从某个器官 / 系统详情页的 `+` 进来时传入该部位名，识别核对页会作为
  /// 「建议关联部位」默认带上。
  final String? initialArea;

  final ImportSource? source;
  const ReportImportPage({super.key, this.initialArea, this.source});

  @override
  State<ReportImportPage> createState() => _ReportImportPageState();
}

class _ReportImportPageState extends State<ReportImportPage> {
  /// 选中的报告页（图片 1 页；PDF 每页一项）。预览展示第 1 页。
  List<PickedReportImage> _pages = const [];
  PickedReportImage? get _image => _pages.isEmpty ? null : _pages.first;
  String? _error;

  bool _picking = false;

  @override
  void initState() {
    super.initState();
    final source = widget.source;
    if (source != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _pick(
            source == ImportSource.gallery
                ? () async => [await pickReportImageFromGallery()]
                : pickLabReportPages,
            closeOnCancel: true);
      });
    }
  }

  Future<void> _pickFromGallery() =>
      _pick(() async => [await pickReportImageFromGallery()]);
  Future<void> _pickFromFile() => _pick(pickLabReportPages);

  Future<void> _pick(Future<List<PickedReportImage>> Function() picker,
      {bool closeOnCancel = false}) async {
    if (_picking || _recognizing) return;
    setState(() {
      _error = null;
      _picking = true;
    });
    void cancel() {
      if (mounted &&
          closeOnCancel &&
          ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).maybePop();
      }
    }

    try {
      final picked = await picker();
      if (mounted) setState(() => _pages = picked);
    } on PickCancelled {
      cancel();
    } on StateError catch (e) {
      // 「未选择图片 / 未选择文件」是取消，不是错误 —— 静默。
      if (e.message.contains('未选择')) {
        cancel();
        return;
      }
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = '无法读取该文件，请重新选择');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  bool _recognizing = false;

  Future<void> _recognize() async {
    if (_pages.isEmpty || _recognizing) return;
    setState(() {
      _error = null;
      _recognizing = true;
    });
    // 识别流程接管：把本页（导入入口）从栈里替换掉，保存后手势返回不会撞回这里。
    await startReportRecognitionFlowPagesReplacing(context, _pages,
        initialArea: widget.initialArea);
  }

  @override
  Widget build(BuildContext context) {
    final area = widget.initialArea;
    return Scaffold(
      appBar: archiveNavigationBar('导入资料'),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const CurrentProfileBadge(),
          if (area != null && coreBodyAreaOrder.contains(area))
            Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text('关联部位：$area')),
          if (_image != null) ...[
            HealthCard(
                child: Column(children: [
              Image.memory(_image!.bytes, height: 230, fit: BoxFit.contain),
              const SizedBox(height: 8),
              Text(
                  _image!.isPdf
                      ? 'PDF · 待识别 ${_pages.length} 页'
                      : _image!.fileName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center),
            ])),
            const SizedBox(height: 16),
          ],
          if (_picking)
            const Center(child: CupertinoActivityIndicator())
          else
            ArchiveGroup(rows: [
              ArchiveRow(CupertinoIcons.photo, '从相册选择',
                  _recognizing ? null : _pickFromGallery,
                  color: CupertinoColors.systemBlue),
              ArchiveRow(CupertinoIcons.folder, '从文件选择',
                  _recognizing ? null : _pickFromFile,
                  color: CupertinoColors.systemIndigo),
            ]),
          const Padding(
              padding: EdgeInsets.fromLTRB(6, 10, 6, 16),
              child: Text('支持图片和 PDF。PDF 最多识别前 $kPdfMaxPages 页。',
                  style:
                      TextStyle(fontSize: 13, color: AppColors.textSecondary))),
          const PrivacyNote(),
          if (_error != null) ...[
            const SizedBox(height: 12),
            // 这条路只处理图片/PDF，手工录入在这里没意义（PDF 没法手录），只展示错误。
            ErrorNote(message: _error!),
          ],
          const SizedBox(height: 20),
          if (_image != null && !_picking)
            IosButton.filled(
              '识别报告',
              onPressed: _image == null || _recognizing ? null : _recognize,
              expand: true,
            ),
        ],
      ),
    );
  }
}
