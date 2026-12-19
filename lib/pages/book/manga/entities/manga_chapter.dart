import 'package:legado_ios/pages/book/manga/entities/manga_page.dart';

/// 漫画章节数据模型
class MangaChapter {
  const MangaChapter({
    required this.chapterIndex,
    required this.chapterName,
    required this.pages,
    required this.imageCount,
  });

  /// 章节索引
  final int chapterIndex;

  /// 章节名称
  final String chapterName;

  /// 页面列表
  final List<MangaPage> pages;

  /// 图片总数
  final int imageCount;

  @override
  String toString() {
    return 'MangaChapter(chapterIndex: $chapterIndex, '
        'chapterName: $chapterName, imageCount: $imageCount)';
  }
}
