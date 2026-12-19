import 'package:legado_ios/models/content_edit_record.dart';
import 'package:legado_ios/repositories/content_edit_repository.dart';
import 'package:uuid/uuid.dart';

/// 内容编辑服务
///
/// 负责处理章节内容的编辑、应用、撤销等操作
class ContentEditService {
  final ContentEditRepository _repository = ContentEditRepository();
  final Uuid _uuid = const Uuid();

  /// 创建并保存编辑记录
  Future<ContentEditRecord> createEditRecord({
    required String bookUrl,
    required String bookName,
    required int chapterIndex,
    required String chapterName,
    required String originalContent,
    required String editedContent,
    required ContentEditType editType,
    String reason = '',
    int startOffset = 0,
    int endOffset = 0,
  }) async {
    final ContentEditRecord record = ContentEditRecord(
      id: _uuid.v4(),
      bookUrl: bookUrl,
      bookName: bookName,
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      originalContent: originalContent,
      editedContent: editedContent,
      editType: editType,
      reason: reason,
      createTime: DateTime.now(),
      isApplied: false,
      startOffset: startOffset,
      endOffset: endOffset,
    );

    await _repository.saveRecord(record);
    return record;
  }

  /// 应用编辑到内容
  ///
  /// 将编辑记录应用到原始内容，返回修改后的内容
  String applyEdit(String content, ContentEditRecord record) {
    if (record.isApplied) {
      return content;
    }

    switch (record.editType) {
      case ContentEditType.replacement:
        // 替换指定范围的内容
        if (record.startOffset >= 0 &&
            record.endOffset <= content.length &&
            record.startOffset < record.endOffset) {
          return content.substring(0, record.startOffset) +
              record.editedContent +
              content.substring(record.endOffset);
        }
        // 如果没有指定范围，尝试查找并替换原始内容
        return content.replaceAll(record.originalContent, record.editedContent);

      case ContentEditType.addition:
        // 在指定位置插入内容
        if (record.startOffset >= 0 && record.startOffset <= content.length) {
          return content.substring(0, record.startOffset) +
              record.editedContent +
              content.substring(record.startOffset);
        }
        // 默认追加到末尾
        return content + record.editedContent;

      case ContentEditType.deletion:
        // 删除指定范围的内容
        if (record.startOffset >= 0 &&
            record.endOffset <= content.length &&
            record.startOffset < record.endOffset) {
          return content.substring(0, record.startOffset) +
              content.substring(record.endOffset);
        }
        // 删除匹配的内容
        return content.replaceAll(record.originalContent, '');

      case ContentEditType.correction:
        // 纠错：智能替换（类似替换，但更智能）
        return content.replaceAll(record.originalContent, record.editedContent);
    }
  }

  /// 批量应用编辑
  ///
  /// 按照创建时间顺序应用所有编辑
  Future<String> applyAllEdits(
    String originalContent,
    List<ContentEditRecord> records,
  ) async {
    String content = originalContent;

    // 按创建时间排序
    final List<ContentEditRecord> sortedRecords =
        List<ContentEditRecord>.from(records)..sort(
          (ContentEditRecord a, ContentEditRecord b) =>
              a.createTime.compareTo(b.createTime),
        );

    for (final ContentEditRecord record in sortedRecords) {
      if (record.isApplied) {
        content = applyEdit(content, record);
      }
    }

    return content;
  }

  /// 获取应用所有已启用编辑后的内容
  Future<String> getEditedContent(
    String bookUrl,
    int chapterIndex,
    String originalContent,
  ) async {
    final List<ContentEditRecord> records = await _repository
        .getAppliedRecordsByChapter(bookUrl, chapterIndex);

    return await applyAllEdits(originalContent, records);
  }

  /// 应用编辑并标记为已应用
  Future<String> applyAndMarkEdit(
    String content,
    ContentEditRecord record,
  ) async {
    final String editedContent = applyEdit(content, record);
    await _repository.markAsApplied(record.id);
    return editedContent;
  }

  /// 撤销编辑
  Future<void> unapplyEdit(String recordId) async {
    await _repository.markAsUnapplied(recordId);
  }

  /// 删除编辑记录
  Future<void> deleteEdit(String recordId) async {
    await _repository.deleteRecord(recordId);
  }

  /// 获取章节的所有编辑记录
  Future<List<ContentEditRecord>> getChapterEdits(
    String bookUrl,
    int chapterIndex,
  ) async {
    return await _repository.getRecordsByChapter(bookUrl, chapterIndex);
  }

  /// 获取书籍的所有编辑记录
  Future<List<ContentEditRecord>> getBookEdits(String bookUrl) async {
    return await _repository.getRecordsByBookUrl(bookUrl);
  }

  /// 检查编辑冲突
  Future<List<ContentEditRecord>> checkConflicts(
    ContentEditRecord record,
  ) async {
    return await _repository.findConflictingEdits(record);
  }

  /// 清除章节的所有编辑
  Future<void> clearChapterEdits(String bookUrl, int chapterIndex) async {
    await _repository.deleteRecordsByChapter(bookUrl, chapterIndex);
  }

  /// 清除书籍的所有编辑
  Future<void> clearBookEdits(String bookUrl) async {
    await _repository.deleteRecordsByBookUrl(bookUrl);
  }

  /// 导出编辑记录为JSON
  Future<List<Map<String, dynamic>>> exportEdits(String bookUrl) async {
    final List<ContentEditRecord> records = await _repository
        .getRecordsByBookUrl(bookUrl);
    return records.map((ContentEditRecord r) => r.toJson()).toList();
  }

  /// 从JSON导入编辑记录
  Future<void> importEdits(List<Map<String, dynamic>> jsonList) async {
    final List<ContentEditRecord> records = jsonList
        .map((Map<String, dynamic> json) => ContentEditRecord.fromJson(json))
        .toList();
    await _repository.saveRecords(records);
  }

  /// 获取编辑统计信息
  Future<EditStatistics> getEditStatistics(String bookUrl) async {
    final List<ContentEditRecord> records = await _repository
        .getRecordsByBookUrl(bookUrl);

    int correctionCount = 0;
    int additionCount = 0;
    int deletionCount = 0;
    int replacementCount = 0;
    int appliedCount = 0;

    for (final ContentEditRecord record in records) {
      if (record.isApplied) {
        appliedCount++;
      }

      switch (record.editType) {
        case ContentEditType.correction:
          correctionCount++;
          break;
        case ContentEditType.addition:
          additionCount++;
          break;
        case ContentEditType.deletion:
          deletionCount++;
          break;
        case ContentEditType.replacement:
          replacementCount++;
          break;
      }
    }

    return EditStatistics(
      totalCount: records.length,
      appliedCount: appliedCount,
      correctionCount: correctionCount,
      additionCount: additionCount,
      deletionCount: deletionCount,
      replacementCount: replacementCount,
    );
  }
}

/// 编辑统计信息
class EditStatistics {
  const EditStatistics({
    required this.totalCount,
    required this.appliedCount,
    required this.correctionCount,
    required this.additionCount,
    required this.deletionCount,
    required this.replacementCount,
  });

  final int totalCount;
  final int appliedCount;
  final int correctionCount;
  final int additionCount;
  final int deletionCount;
  final int replacementCount;

  int get unappliedCount => totalCount - appliedCount;
}
