import 'dart:io';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import '../widgets/ios_nav.dart';
import 'package:pdfx/pdfx.dart' as pdf;

class OriginalReportPage extends StatefulWidget {
  final String path;
  final VoidCallback onShare;
  const OriginalReportPage(
      {super.key, required this.path, required this.onShare});

  @override
  State<OriginalReportPage> createState() => _OriginalReportPageState();
}

class _OriginalReportPageState extends State<OriginalReportPage> {
  pdf.PdfController? _controller;
  pdf.PdfDocument? _document;
  int _page = 1;
  bool _failed = false;
  bool get _isPdf => widget.path.toLowerCase().endsWith('.pdf');

  @override
  void initState() {
    super.initState();
    if (_isPdf) _openPdf();
  }

  Future<void> _openPdf() async {
    try {
      final document = await pdf.PdfDocument.openFile(widget.path);
      if (!mounted) {
        await document.close();
        return;
      }
      setState(() {
        _document = document;
        _controller = pdf.PdfController(document: Future.value(document));
      });
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _controller?.dispose();
    _document?.close();
    super.dispose();
  }

  static const _error = Center(child: Text('无法打开原件，请检查文件是否仍在本机。'));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: archiveNavigationBar(
          _document == null ? '原始报告' : '$_page / ${_document!.pagesCount}',
          trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: widget.onShare,
              child: const Icon(CupertinoIcons.share, semanticLabel: '分享报告'))),
      body: SafeArea(child: _preview()),
    );
  }

  Widget _preview() {
    if (_failed) return _error;
    if (!_isPdf) {
      return InteractiveViewer(
          maxScale: 6,
          child: Center(
              child: Image.file(File(widget.path),
                  fit: BoxFit.contain, errorBuilder: (_, __, ___) => _error)));
    }
    if (_controller == null) {
      return const Center(child: CupertinoActivityIndicator());
    }
    return pdf.PdfView(
        controller: _controller!,
        onPageChanged: (page) {
          if (mounted) setState(() => _page = page);
        },
        onDocumentError: (_) {
          if (mounted) setState(() => _failed = true);
        });
  }
}
