import 'package:json_annotation/json_annotation.dart';

part 'bookmark.g.dart';

@JsonSerializable()
class Bookmark {
  // 时间戳（作为主键）
  final int time;

  // 书籍URL（书籍唯一标识）
  @JsonKey(name: 'book_url')
  final String? bookUrl;

  // 书籍名称
  @JsonKey(name: 'book_name')
  final String bookName;

  // 书籍作者
  @JsonKey(name: 'book_author')
  final String bookAuthor;

  // 章节索引
  @JsonKey(name: 'chapter_index')
  final int chapterIndex;

  // 章节内位置
  @JsonKey(name: 'chapter_pos')
  final int chapterPos;

  // 章节名称
  @JsonKey(name: 'chapter_name')
  final String chapterName;

  // 书本文本内容
  @JsonKey(name: 'book_text')
  final String bookText;

  // 书签内容（用户添加的备注或摘录）
  final String content;

  const Bookmark({
    required this.time,
    this.bookUrl,
    this.bookName = '',
    this.bookAuthor = '',
    this.chapterIndex = 0,
    this.chapterPos = 0,
    this.chapterName = '',
    this.bookText = '',
    this.content = '',
  });

  // 创建新书签的便利构造函数
  factory Bookmark.create({
    String? bookUrl,
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
    required String chapterName,
    required String bookText,
    String content = '',
  }) {
    return Bookmark(
      time: DateTime.now().millisecondsSinceEpoch,
      bookUrl: bookUrl,
      bookName: bookName,
      bookAuthor: bookAuthor,
      chapterIndex: chapterIndex,
      chapterPos: chapterPos,
      chapterName: chapterName,
      bookText: bookText,
      content: content,
    );
  }

  factory Bookmark.fromJson(Map<String, dynamic> json) =>
      _$BookmarkFromJson(json);

  Map<String, dynamic> toJson() => _$BookmarkToJson(this);

  Bookmark copyWith({
    int? time,
    String? bookUrl,
    String? bookName,
    String? bookAuthor,
    int? chapterIndex,
    int? chapterPos,
    String? chapterName,
    String? bookText,
    String? content,
  }) {
    return Bookmark(
      time: time ?? this.time,
      bookUrl: bookUrl ?? this.bookUrl,
      bookName: bookName ?? this.bookName,
      bookAuthor: bookAuthor ?? this.bookAuthor,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterPos: chapterPos ?? this.chapterPos,
      chapterName: chapterName ?? this.chapterName,
      bookText: bookText ?? this.bookText,
      content: content ?? this.content,
    );
  }

  // 获取创建时间的DateTime对象
  DateTime get createdTime => DateTime.fromMillisecondsSinceEpoch(time);

  // 获取格式化的创建时间字符串
  String get formattedTime {
    final dateTime = createdTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 获取书籍的唯一标识
  String get bookKey => '$bookName-$bookAuthor';

  // 获取显示用的章节信息
  String get chapterInfo => '第${chapterIndex + 1}章 $chapterName';

  // 检查是否有用户备注内容
  bool get hasContent => content.isNotEmpty;

  // 获取显示的文本摘录（限制长度）
  String getDisplayText([int maxLength = 100]) {
    if (bookText.length <= maxLength) {
      return bookText;
    }
    return '${bookText.substring(0, maxLength)}...';
  }

  @override
  String toString() {
    return 'Bookmark(time: $time, bookName: $bookName, chapterName: $chapterName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Bookmark &&
        other.time == time &&
        other.bookName == bookName &&
        other.bookAuthor == bookAuthor &&
        other.chapterIndex == chapterIndex &&
        other.chapterPos == chapterPos;
  }

  @override
  int get hashCode => time.hashCode;
}
