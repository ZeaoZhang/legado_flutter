import 'package:json_annotation/json_annotation.dart';

part 'content_edit_record.g.dart';

/// 内容编辑记录类型
enum ContentEditType {
  /// 纠错
  @JsonValue('correction')
  correction,

  /// 补充
  @JsonValue('addition')
  addition,

  /// 删除
  @JsonValue('deletion')
  deletion,

  /// 替换
  @JsonValue('replacement')
  replacement,
}

/// 内容编辑记录
///
/// 用于记录用户对章节内容的所有编辑操作
/// 支持撤销/重做和编辑历史管理
@JsonSerializable()
class ContentEditRecord {
  /// 构造函数
  ContentEditRecord({
    required this.id,
    required this.bookUrl,
    required this.bookName,
    required this.chapterIndex,
    required this.chapterName,
    required this.originalContent,
    required this.editedContent,
    required this.editType,
    this.reason = '',
    required this.createTime,
    this.isApplied = false,
    this.startOffset = 0,
    this.endOffset = 0,
  });

  /// 唯一ID (UUID)
  final String id;

  /// 书籍URL
  final String bookUrl;

  /// 书籍名称
  final String bookName;

  /// 章节索引
  final int chapterIndex;

  /// 章节名称
  final String chapterName;

  /// 原始内容
  final String originalContent;

  /// 编辑后内容
  final String editedContent;

  /// 编辑类型
  final ContentEditType editType;

  /// 编辑原因/备注
  final String reason;

  /// 创建时间
  final DateTime createTime;

  /// 是否已应用
  final bool isApplied;

  /// 编辑开始位置（用于定位编辑范围）
  final int startOffset;

  /// 编辑结束位置
  final int endOffset;

  /// 从JSON创建
  factory ContentEditRecord.fromJson(Map<String, dynamic> json) =>
      _$ContentEditRecordFromJson(json);

  /// 转换为JSON
  Map<String, dynamic> toJson() => _$ContentEditRecordToJson(this);

  /// 复制并修改部分字段
  ContentEditRecord copyWith({
    String? id,
    String? bookUrl,
    String? bookName,
    int? chapterIndex,
    String? chapterName,
    String? originalContent,
    String? editedContent,
    ContentEditType? editType,
    String? reason,
    DateTime? createTime,
    bool? isApplied,
    int? startOffset,
    int? endOffset,
  }) {
    return ContentEditRecord(
      id: id ?? this.id,
      bookUrl: bookUrl ?? this.bookUrl,
      bookName: bookName ?? this.bookName,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterName: chapterName ?? this.chapterName,
      originalContent: originalContent ?? this.originalContent,
      editedContent: editedContent ?? this.editedContent,
      editType: editType ?? this.editType,
      reason: reason ?? this.reason,
      createTime: createTime ?? this.createTime,
      isApplied: isApplied ?? this.isApplied,
      startOffset: startOffset ?? this.startOffset,
      endOffset: endOffset ?? this.endOffset,
    );
  }

  /// 获取编辑类型的显示文本
  String get editTypeDisplay {
    switch (editType) {
      case ContentEditType.correction:
        return '纠错';
      case ContentEditType.addition:
        return '补充';
      case ContentEditType.deletion:
        return '删除';
      case ContentEditType.replacement:
        return '替换';
    }
  }

  /// 判断是否与另一个编辑记录冲突
  /// 如果两个编辑的范围有重叠，则认为冲突
  bool conflictsWith(ContentEditRecord other) {
    if (bookUrl != other.bookUrl || chapterIndex != other.chapterIndex) {
      return false;
    }

    // 检查范围是否重叠
    return (startOffset < other.endOffset && endOffset > other.startOffset);
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is ContentEditRecord && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'ContentEditRecord{id: $id, bookName: $bookName, chapterName: $chapterName, editType: $editType, isApplied: $isApplied}';
  }
}
