import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart' show Scaffold;

import '../main.dart';

CupertinoNavigationBar archiveNavigationBar(String title, {Widget? trailing}) =>
    CupertinoNavigationBar(
      middle: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: trailing,
      backgroundColor: AppColors.background,
      border: null,
    );

/// iOS 大标题页脚手架：顶部 [CupertinoSliverNavigationBar]（下滑时收缩成居中小标题，
/// 带发丝线 + 毛玻璃），正文以 slivers 传入。取代 Material 的 `Scaffold` + `AppBar`。
///
/// - [trailing]：导航栏右侧（一个 widget；多个自己用 Row 包）。
/// - [onRefresh]：非空则加 [CupertinoSliverRefreshControl]（下拉刷新）。
/// - [bottomBar]：固定在底部的条（原 `Scaffold.bottomNavigationBar`）。
/// - [padding]：包在 slivers 外层的 [SliverPadding]，默认左右 16、底部 24。
class IosLargeTitleScaffold extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Future<void> Function()? onRefresh;
  final List<Widget> children;
  final Widget? bottomBar;
  final EdgeInsets padding;

  const IosLargeTitleScaffold({
    super.key,
    required this.title,
    required this.children,
    this.trailing,
    this.onRefresh,
    this.bottomBar,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 16, 24),
  });

  @override
  Widget build(BuildContext context) {
    // 一级页保留大标题，推入的详情页用紧凑导航，给正文留出空间。
    final compact = ModalRoute.of(context)?.isFirst == false;
    final scroll = CustomScrollView(
      physics:
          const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        if (!compact)
          CupertinoSliverNavigationBar(
            largeTitle: Text(title),
            trailing: trailing,
            backgroundColor: AppColors.background.withValues(alpha: 0.85),
          ),
        if (onRefresh != null)
          CupertinoSliverRefreshControl(onRefresh: onRefresh),
        SliverPadding(
          padding: padding,
          sliver: SliverList(delegate: SliverChildListDelegate(children)),
        ),
      ],
    );
    // 用 Material 的 Scaffold 承载（提供 DefaultTextStyle / IconTheme /
    // ScaffoldMessenger），导航栏本身是 Cupertino 的大标题 sliver。
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: compact ? archiveNavigationBar(title, trailing: trailing) : null,
      body: SafeArea(top: false, child: scroll),
      bottomNavigationBar: bottomBar,
    );
  }
}

/// 拍照、识别、核对之间使用 pushReplacement，首个路由结束时可能仍在录入。
/// 等原页面重新可见再读取档案，避免只在保存前刷新一次。
mixin ArchiveRefresh<T extends StatefulWidget> on State<T> {
  VoidCallback? _pendingRefresh;

  void refreshWhenVisible(VoidCallback refresh) {
    if (!mounted) return;
    _pendingRefresh = refresh;
    _checkVisibility();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _checkVisibility();
  }

  void _checkVisibility() {
    final visible = ModalRoute.isCurrentOf(context) ?? true;
    if (visible && _pendingRefresh != null) {
      final refresh = _pendingRefresh!;
      _pendingRefresh = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) refresh();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }
}
