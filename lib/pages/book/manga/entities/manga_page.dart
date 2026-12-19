/// 漫画页面数据模型
class MangaPage {
  const MangaPage({
    required this.chapterIndex,
    required this.chapterSize,
    required this.imageUrl,
    required this.index,
    required this.imageCount,
    required this.chapterName,
  });

  /// 总章节位置
  final int chapterIndex;

  /// 总章节数量
  final int chapterSize;

  /// 当前图片URL
  final String imageUrl;

  /// 当前章节内的页面位置
  final int index;

  /// 当前章节内容总数
  final int imageCount;

  /// 章节名称
  final String chapterName;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is MangaPage &&
        other.chapterIndex == chapterIndex &&
        other.imageUrl == imageUrl &&
        other.index == index;
  }

  @override
  int get hashCode => Object.hash(chapterIndex, imageUrl, index);

  @override
  String toString() {
    return 'MangaPage(chapterIndex: $chapterIndex, '
        'imageUrl: $imageUrl, index: $index, '
        'imageCount: $imageCount, chapterName: $chapterName)';
  }
}
