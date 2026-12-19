import 'package:json_annotation/json_annotation.dart';

part 'text_annotation.g.dart';

/// 标注类型枚举
enum AnnotationType {
  /// 下划线
  @JsonValue(0)
  underline,

  /// 波浪线
  @JsonValue(1)
  wavy,

  /// 高亮背景
  @JsonValue(2)
  highlight,
}

/// 文本标注模型
/// 用于记录用户在阅读时的划线、高亮和笔记
@JsonSerializable()
class TextAnnotation {
  /// 唯一ID（使用时间戳）
  final int id;

  /// 书籍URL
  @JsonKey(name: 'book_url')
  final String bookUrl;

  /// 书籍名称
  @JsonKey(name: 'book_name')
  final String bookName;

  /// 书籍作者
  @JsonKey(name: 'book_author')
  final String bookAuthor;

  /// 章节索引
  @JsonKey(name: 'chapter_index')
  final int chapterIndex;

  /// 章节名称
  @JsonKey(name: 'chapter_name')
  final String chapterName;

  /// 起始字符位置（在章节内容中的offset）
  @JsonKey(name: 'start_offset')
  final int startOffset;

  /// 结束字符位置（在章节内容中的offset）
  @JsonKey(name: 'end_offset')
  final int endOffset;

  /// 选中的文本内容
  @JsonKey(name: 'selected_text')
  final String selectedText;

  /// 用户添加的笔记内容
  final String note;

  /// 标注类型（0:下划线 1:波浪线 2:高亮）
  @JsonKey(name: 'annotation_type')
  final AnnotationType annotationType;

  /// 标注颜色（十六进制字符串，如 "#FF5722"）
  final String color;

  /// 创建时间
  @JsonKey(name: 'create_time')
  final int createTime;

  /// 更新时间
  @JsonKey(name: 'update_time')
  final int updateTime;

  const TextAnnotation({
    required this.id,
    required this.bookUrl,
    required this.bookName,
    this.bookAuthor = '',
    required this.chapterIndex,
    required this.chapterName,
    required this.startOffset,
    required this.endOffset,
    required this.selectedText,
    this.note = '',
    this.annotationType = AnnotationType.underline,
    this.color = '#FF5722',
    required this.createTime,
    required this.updateTime,
  });

  /// 创建新标注的便利构造函数
  factory TextAnnotation.create({
    required String bookUrl,
    required String bookName,
    String bookAuthor = '',
    required int chapterIndex,
    required String chapterName,
    required int startOffset,
    required int endOffset,
    required String selectedText,
    String note = '',
    AnnotationType annotationType = AnnotationType.underline,
    String color = '#FF5722',
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return TextAnnotation(
      id: now,
      bookUrl: bookUrl,
      bookName: bookName,
      bookAuthor: bookAuthor,
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      startOffset: startOffset,
      endOffset: endOffset,
      selectedText: selectedText,
      note: note,
      annotationType: annotationType,
      color: color,
      createTime: now,
      updateTime: now,
    );
  }

  factory TextAnnotation.fromJson(Map<String, dynamic> json) =>
      _$TextAnnotationFromJson(json);

  Map<String, dynamic> toJson() => _$TextAnnotationToJson(this);

  TextAnnotation copyWith({
    int? id,
    String? bookUrl,
    String? bookName,
    String? bookAuthor,
    int? chapterIndex,
    String? chapterName,
    int? startOffset,
    int? endOffset,
    String? selectedText,
    String? note,
    AnnotationType? annotationType,
    String? color,
    int? createTime,
    int? updateTime,
  }) {
    return TextAnnotation(
      id: id ?? this.id,
      bookUrl: bookUrl ?? this.bookUrl,
      bookName: bookName ?? this.bookName,
      bookAuthor: bookAuthor ?? this.bookAuthor,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterName: chapterName ?? this.chapterName,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
      selectedText: selectedText ?? this.selectedText,
      note: note ?? this.note,
      annotationType: annotationType ?? this.annotationType,
      color: color ?? this.color,
      createTime: createTime ?? this.createTime,
      updateTime: updateTime ?? this.updateTime,
    );
  }

  /// 获取选中文本的长度
  int get selectionLength => endOffset - startOffset;

  /// 检查是否有用户笔记
  bool get hasNote => note.isNotEmpty;

  /// 获取创建时间的DateTime对象
  DateTime get createdDateTime =>
      DateTime.fromMillisecondsSinceEpoch(createTime);

  /// 获取更新时间的DateTime对象
  DateTime get updatedDateTime =>
      DateTime.fromMillisecondsSinceEpoch(updateTime);

  /// 获取格式化的创建时间字符串
  String get formattedCreateTime {
    final dateTime = createdDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  /// 获取格式化的更新时间字符串
  String get formattedUpdateTime {
    final dateTime = updatedDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  /// 获取章节信息字符串
  String get chapterInfo => '第${chapterIndex + 1}章 $chapterName';

  /// 获取显示用的文本摘录（限制长度）
  String getDisplayText([int maxLength = 100]) {
    if (selectedText.length <= maxLength) {
      return selectedText;
    }
    return '${selectedText.substring(0, maxLength)}...';
  }

  /// 获取标注类型的显示名称
  String get annotationTypeName {
    switch (annotationType) {
      case AnnotationType.underline:
        return '下划线';
      case AnnotationType.wavy:
        return '波浪线';
      case AnnotationType.highlight:
        return '高亮';
    }
  }

  /// 检查两个标注是否重叠
  bool overlapsWith(TextAnnotation other) {
    if (chapterIndex != other.chapterIndex) {
      return false;
    }
    return !(endOffset <= other.startOffset || startOffset >= other.endOffset);
  }

  /// 检查指定位置是否在标注范围内
  bool contains(int offset) {
    return offset >= startOffset && offset < endOffset;
  }

  @override
  String toString() {
    return 'TextAnnotation(id: $id, book: $bookName, chapter: $chapterIndex, range: $startOffset-$endOffset)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TextAnnotation && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
