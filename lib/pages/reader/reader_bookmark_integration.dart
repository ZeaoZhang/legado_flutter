/// 阅读器书签集成示例
///
/// 这个文件展示了如何在阅读器中集成书签功能
/// 包括：添加书签、查看书签、跳转到书签位置等
///
/// 使用方法：
/// 1. 在阅读器页面导入相关依赖
/// 2. 添加书签按钮到阅读器菜单
/// 3. 实现添加书签和跳转功能
library;

import 'package:flutter/material.dart';

import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/pages/book/bookmark/widgets/bookmark_add_dialog.dart';
import 'package:legado_ios/utils/app_router.dart';

/// 阅读器书签集成类
/// 提供在阅读器中使用书签功能的辅助方法
class ReaderBookmarkIntegration {
  /// 添加书签到当前阅读位置
  ///
  /// [context] 上下文
  /// [bookmarkService] 书签服务实例
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// [chapterIndex] 章节索引
  /// [chapterName] 章节名称
  /// [chapterPos] 章节内位置
  /// [bookText] 内容摘要（前后200字）
  static Future<void> addBookmarkAtCurrentPosition({
    required BuildContext context,
    required BookmarkService bookmarkService,
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required String chapterName,
    required int chapterPos,
    required String bookText,
  }) async {
    // 创建书签对象
    final bookmark = Bookmark.create(
      bookName: bookName,
      bookAuthor: bookAuthor,
      chapterIndex: chapterIndex,
      chapterPos: chapterPos,
      chapterName: chapterName,
      bookText: bookText,
    );

    // 检查是否已存在
    final hasExisting = bookmarkService.hasBookmarkAt(
      bookName,
      bookAuthor,
      chapterIndex,
      chapterPos,
    );

    if (hasExisting) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('该位置已有书签')));
      }
      return;
    }

    // 显示添加书签对话框
    final result = await BookmarkAddDialog.show(context, bookmark);

    if (result != null) {
      // 添加书签
      final success = await bookmarkService.addBookmark(result);

      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(success ? '书签添加成功' : '书签添加失败'),
            action: success
                ? SnackBarAction(
                    label: '查看',
                    onPressed: () {
                      context.goToBookmark(
                        bookName: bookName,
                        bookAuthor: bookAuthor,
                      );
                    },
                  )
                : null,
          ),
        );
      }
    }
  }

  /// 打开书签列表
  ///
  /// [context] 上下文
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// Returns: 如果用户点击了某个书签，返回书签位置信息
  static Future<Map<String, int>?> openBookmarkList({
    required BuildContext context,
    required String bookName,
    required String bookAuthor,
  }) async {
    return context.pushToBookmarkPage(
      bookName: bookName,
      bookAuthor: bookAuthor,
    );
  }

  /// 检查当前页是否有书签
  ///
  /// [bookmarkService] 书签服务实例
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// [chapterIndex] 章节索引
  /// [chapterPos] 章节内位置
  static bool hasBookmarkAtPosition({
    required BookmarkService bookmarkService,
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
  }) {
    return bookmarkService.hasBookmarkAt(
      bookName,
      bookAuthor,
      chapterIndex,
      chapterPos,
    );
  }

  /// 获取当前书籍的所有书签
  ///
  /// [bookmarkService] 书签服务实例
  /// [bookName] 书名
  /// [bookAuthor] 作者
  static List<Bookmark> getBookBookmarks({
    required BookmarkService bookmarkService,
    required String bookName,
    required String bookAuthor,
  }) {
    return bookmarkService.getBookmarksByBook(bookName, bookAuthor);
  }
}

/// 阅读器菜单中的书签按钮示例
class ReaderBookmarkButton extends StatelessWidget {
  final BookmarkService bookmarkService;
  final String bookName;
  final String bookAuthor;
  final int currentChapterIndex;
  final String currentChapterName;
  final int currentChapterPos;
  final String Function() getContentSnippet;
  final Function(int chapterIndex, int chapterPos) onJumpToPosition;

  const ReaderBookmarkButton({
    super.key,
    required this.bookmarkService,
    required this.bookName,
    required this.bookAuthor,
    required this.currentChapterIndex,
    required this.currentChapterName,
    required this.currentChapterPos,
    required this.getContentSnippet,
    required this.onJumpToPosition,
  });

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      icon: const Icon(Icons.bookmark),
      onSelected: (value) async {
        switch (value) {
          case 'add':
            await ReaderBookmarkIntegration.addBookmarkAtCurrentPosition(
              context: context,
              bookmarkService: bookmarkService,
              bookName: bookName,
              bookAuthor: bookAuthor,
              chapterIndex: currentChapterIndex,
              chapterName: currentChapterName,
              chapterPos: currentChapterPos,
              bookText: getContentSnippet(),
            );
            break;
          case 'list':
            final result = await ReaderBookmarkIntegration.openBookmarkList(
              context: context,
              bookName: bookName,
              bookAuthor: bookAuthor,
            );
            if (result != null) {
              onJumpToPosition(result['chapterIndex']!, result['chapterPos']!);
            }
            break;
        }
      },
      itemBuilder: (context) => [
        const PopupMenuItem(
          value: 'add',
          child: Row(
            children: [
              Icon(Icons.bookmark_add),
              SizedBox(width: 8),
              Text('添加书签'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'list',
          child: Row(
            children: [Icon(Icons.bookmarks), SizedBox(width: 8), Text('书签列表')],
          ),
        ),
      ],
    );
  }
}

/// 阅读器中显示书签标识的组件
class BookmarkIndicator extends StatelessWidget {
  final bool hasBookmark;

  const BookmarkIndicator({super.key, required this.hasBookmark});

  @override
  Widget build(BuildContext context) {
    if (!hasBookmark) return const SizedBox.shrink();

    final primaryColor = Theme.of(context).colorScheme.primary;
    return Positioned(
      top: 20,
      right: 10,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: primaryColor.withValues(alpha: 0.8),
          borderRadius: BorderRadius.circular(4),
        ),
        child: const Icon(Icons.bookmark, color: Colors.white, size: 20),
      ),
    );
  }
}

/// 使用示例：
///
/// 在阅读器页面中集成书签功能：
///
/// ```dart
/// class ReaderScreen extends StatefulWidget {
///   final String bookUrl;
///   const ReaderScreen({super.key, required this.bookUrl});
///
///   @override
///   State<ReaderScreen> createState() => _ReaderScreenState();
/// }
///
/// class _ReaderScreenState extends State<ReaderScreen> {
///   String bookName = '示例书籍';
///   String bookAuthor = '示例作者';
///   int currentChapterIndex = 0;
///   String currentChapterName = '第一章';
///   int currentChapterPos = 0;
///
///   /// 获取当前位置的内容摘要
///   String _getContentSnippet() {
///     // 实现获取当前位置前后200字的逻辑
///     return '这里是内容摘要...';
///   }
///
///   /// 跳转到指定位置
///   void _jumpToPosition(int chapterIndex, int chapterPos) {
///     setState(() {
///       currentChapterIndex = chapterIndex;
///       currentChapterPos = chapterPos;
///       // 实现跳转逻辑
///     });
///   }
///
///   /// 检查当前页是否有书签
///   bool _hasBookmarkAtCurrentPage() {
///     return ReaderBookmarkIntegration.hasBookmarkAtPosition(
///       bookName: bookName,
///       bookAuthor: bookAuthor,
///       chapterIndex: currentChapterIndex,
///       chapterPos: currentChapterPos,
///     );
///   }
///
///   @override
///   Widget build(BuildContext context) {
///     return Scaffold(
///       appBar: AppBar(
///         title: Text(bookName),
///         actions: [
///           // 书签按钮
///           ReaderBookmarkButton(
///             bookName: bookName,
///             bookAuthor: bookAuthor,
///             currentChapterIndex: currentChapterIndex,
///             currentChapterName: currentChapterName,
///             currentChapterPos: currentChapterPos,
///             getContentSnippet: _getContentSnippet,
///             onJumpToPosition: _jumpToPosition,
///           ),
///         ],
///       ),
///       body: Stack(
///         children: [
///           // 阅读器内容
///           Center(child: Text('阅读器内容')),
///
///           // 书签标识
///           BookmarkIndicator(
///             hasBookmark: _hasBookmarkAtCurrentPage(),
///           ),
///         ],
///       ),
///     );
///   }
/// }
/// ```
