import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/page_delegate.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';

/// 滚动翻页动画代理
class ScrollPageDelegate extends PageDelegate {
  ScrollPageDelegate({required super.animationController})
    : super(animationType: PageAnimationType.scroll);

  @override
  void onPanStart(DragStartDetails details) {
    // 滚动模式下的拖拽开始处理
  }

  @override
  void onPanUpdate(DragUpdateDetails details) {
    // 滚动模式下的拖拽更新处理
  }

  @override
  void onPanEnd(DragEndDetails details) {
    // 滚动模式下的拖拽结束处理
  }

  @override
  void drawPage(
    Canvas canvas,
    Size size,
    TextPage? currentPage,
    TextPage? nextPage,
    TextPage? previousPage,
    PagePosition position, {
    TextSelection? selection,
  }) {
    // 滚动模式下的页面绘制
  }

  @override
  PageDirection? calculateDirection(DragUpdateDetails details) {
    // 根据拖拽方向计算翻页方向
    if (details.delta.dy < 0) {
      return PageDirection.forward;
    } else if (details.delta.dy > 0) {
      return PageDirection.backward;
    }
    return null;
  }

  @override
  bool canTurnPage(
    PageDirection direction,
    int currentPageIndex,
    int totalPages,
  ) {
    switch (direction) {
      case PageDirection.forward:
        return currentPageIndex < totalPages - 1;
      case PageDirection.backward:
        return currentPageIndex > 0;
    }
  }

  @override
  Future<void> completeAnimation(PageDirection direction) async {
    await animationController.forward();
  }

  @override
  Future<void> cancelAnimation() async {
    await animationController.reverse();
  }

  @override
  void dispose() {
    // 释放资源
  }

  Widget buildTransition({
    required Widget child,
    required Animation<double> animation,
    required TextPage? currentPage,
    required TextPage? nextPage,
    required PageAnimationType animationType,
  }) {
    return _ScrollTransition(
      animation: animation,
      currentPage: currentPage,
      nextPage: nextPage,
      child: child,
    );
  }
}

/// 滚动过渡动画组件
class _ScrollTransition extends StatelessWidget {
  final Animation<double> animation;
  final Widget child;
  final TextPage? currentPage;
  final TextPage? nextPage;

  const _ScrollTransition({
    required this.animation,
    required this.child,
    this.currentPage,
    this.nextPage,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) {
        // 计算滚动偏移
        final offset = Offset(
          0.0,
          -animation.value * MediaQuery.of(context).size.height,
        );

        return Stack(
          children: [
            // 当前页面
            if (currentPage != null)
              Transform.translate(
                offset: offset,
                child: SizedBox(
                  width: double.infinity,
                  height: double.infinity,
                  child: _buildPageContent(currentPage!),
                ),
              ),

            // 下一页面（从下方滑入）
            if (nextPage != null)
              Transform.translate(
                offset: Offset(
                  0.0,
                  MediaQuery.of(context).size.height + offset.dy,
                ),
                child: SizedBox(
                  width: double.infinity,
                  height: double.infinity,
                  child: _buildPageContent(nextPage!),
                ),
              ),
          ],
        );
      },
      child: child,
    );
  }

  Widget _buildPageContent(TextPage page) {
    return Container(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 章节标题
          Text(
            page.chapterTitle,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 16),

          // 页面内容
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                page.text,
                style: const TextStyle(fontSize: 16, height: 1.6),
              ),
            ),
          ),

          // 页码信息
          if (page.pageIndex >= 0)
            Padding(
              padding: const EdgeInsets.only(top: 8.0),
              child: Text(
                '第 ${page.pageIndex + 1} 页',
                style: const TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
            ),
        ],
      ),
    );
  }
}
