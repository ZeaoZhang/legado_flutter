import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/pages/dict/dict_query_dialog.dart';
import 'package:legado_ios/services/reading/page_animation_manager.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/widgets/reading/text_selection_widget.dart';
import 'package:url_launcher/url_launcher_string.dart';

/// 阅读页面视图
class ReadingPageView extends StatefulWidget {
  final List<TextPage> pages;
  final int currentPageIndex;
  final PageAnimationManager animationManager;
  final Function(PageDirection direction)? onPageTurn;

  const ReadingPageView({
    super.key,
    required this.pages,
    required this.currentPageIndex,
    required this.animationManager,
    this.onPageTurn,
  });

  @override
  State<ReadingPageView> createState() => _ReadingPageViewState();
}

class _ReadingPageViewState extends State<ReadingPageView> {
  TextSelection? _selection;
  bool _isSelecting = false;

  void _clearSelection() {
    if (_selection != null) {
      setState(() {
        _selection = null;
      });
    }
  }

  void _handleLongPressStart(LongPressStartDetails details) {
    final page = widget.pages[widget.currentPageIndex];
    final char = page.getCharAt(
      details.localPosition.dx,
      details.localPosition.dy,
    );
    if (char != null) {
      setState(() {
        _isSelecting = true;
        _selection = TextSelection(
          baseOffset: char.index,
          extentOffset: char.index + 1,
        );
      });
    }
  }

  void _handleLongPressMoveUpdate(LongPressMoveUpdateDetails details) {
    if (!_isSelecting) return;
    final page = widget.pages[widget.currentPageIndex];
    final char = page.getCharAt(
      details.localPosition.dx,
      details.localPosition.dy,
    );
    if (char != null && _selection != null) {
      setState(() {
        _selection = _selection!.copyWith(extentOffset: char.index + 1);
      });
    }
  }

  void _handleLongPressEnd(LongPressEndDetails details) {
    if (_isSelecting) {
      _showSelectionMenu();
      setState(() {
        _isSelecting = false;
      });
    }
  }

  void _showSelectionMenu() {
    final page = widget.pages[widget.currentPageIndex];
    if (_selection == null || !_selection!.isValid) return;

    final selectedText = page.text.substring(
      _selection!.start,
      _selection!.end,
    );

    final startChar = page.getCharByIndex(_selection!.start);
    final menuPosition = startChar != null
        ? Offset(startChar.x, startChar.y - 50) // Show menu above the selection
        : Offset.zero;

    showDialog(
      context: context,
      barrierColor: Colors.transparent,
      builder: (context) {
        final mediaQuery = MediaQuery.of(context);
        final safeTop = mediaQuery.padding.top + 12;
        final safeLeft = 12.0;
        final maxMenuWidth = mediaQuery.size.width - (safeLeft * 2);
        final left = menuPosition.dx.clamp(
          safeLeft,
          mediaQuery.size.width - safeLeft - maxMenuWidth.clamp(0, 320),
        );
        final top = menuPosition.dy.clamp(
          safeTop,
          mediaQuery.size.height - mediaQuery.padding.bottom - 120,
        );

        void handleAction(TextSelectionAction action) {
          switch (action) {
            case TextSelectionAction.share:
              ShareHelper.shareText(selectedText, context: context);
              break;
            case TextSelectionAction.copy:
              Clipboard.setData(ClipboardData(text: selectedText));
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
              break;
            case TextSelectionAction.search:
              // 在浏览器中搜索
              final url = Uri.encodeFull(
                'https://www.baidu.com/s?wd=$selectedText',
              );
              launchUrlString(url);
              break;
            case TextSelectionAction.translate:
            case TextSelectionAction.dict:
              // 调用词典/翻译服务
              showDictQueryDialog(context, selectedText);
              break;
            case TextSelectionAction.highlight:
            case TextSelectionAction.note:
              // 高亮和笔记功能由父组件处理
              break;
          }
          _clearSelection();
          Navigator.pop(context);
        }

        return Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  _clearSelection();
                  Navigator.pop(context);
                },
              ),
            ),
            Positioned(
              left: left,
              top: top,
              child: SafeArea(
                child: TextSelectionMenu(
                  selectedText: selectedText,
                  position: menuPosition,
                  onAction: handleAction,
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.pages.isEmpty) {
      // 空内容时不阻塞手势，让上层依旧可响应返回/菜单等操作
      return const IgnorePointer(child: Center(child: Text('暂无内容')));
    }

    return AnimatedBuilder(
      animation: widget.animationManager.animationController,
      builder: (context, child) {
        return GestureDetector(
          onPanStart: widget.animationManager.onPanStart,
          onPanUpdate: widget.animationManager.onPanUpdate,
          onPanEnd: widget.animationManager.onPanEnd,
          onTap: () {
            if (_selection != null) {
              _clearSelection();
            } else {
              // 处理点击事件，可以用于显示/隐藏菜单
            }
          },
          onLongPressStart: _handleLongPressStart,
          onLongPressMoveUpdate: _handleLongPressMoveUpdate,
          onLongPressEnd: _handleLongPressEnd,
          child: CustomPaint(
            painter: ReadingPagePainter(
              pages: widget.pages,
              currentPageIndex: widget.currentPageIndex,
              animationManager: widget.animationManager,
              selection: _selection,
            ),
            size: Size.infinite,
          ),
        );
      },
    );
  }
}

/// 阅读页面绘制器
class ReadingPagePainter extends CustomPainter {
  final List<TextPage> pages;
  final int currentPageIndex;
  final PageAnimationManager animationManager;
  final TextSelection? selection;

  ReadingPagePainter({
    required this.pages,
    required this.currentPageIndex,
    required this.animationManager,
    this.selection,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (pages.isEmpty) return;

    // 获取当前页面和相邻页面
    final currentPage = currentPageIndex < pages.length
        ? pages[currentPageIndex]
        : null;
    final nextPage = (currentPageIndex + 1) < pages.length
        ? pages[currentPageIndex + 1]
        : null;
    final previousPage = (currentPageIndex - 1) >= 0
        ? pages[currentPageIndex - 1]
        : null;

    // 创建页面位置信息
    final position = PagePosition(
      dx: animationManager.animationController.value * size.width,
      dy: 0,
      width: size.width,
      height: size.height,
    );

    // 使用动画管理器绘制页面
    animationManager.drawPage(
      canvas,
      size,
      currentPage,
      nextPage,
      previousPage,
      position,
      selection: selection,
    );
  }

  @override
  bool shouldRepaint(ReadingPagePainter oldDelegate) {
    return oldDelegate.currentPageIndex != currentPageIndex ||
        oldDelegate.animationManager.animationController.value !=
            animationManager.animationController.value ||
        oldDelegate.selection != selection;
  }
}
