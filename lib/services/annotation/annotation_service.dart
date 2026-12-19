import 'dart:convert';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';
import 'package:legado_ios/services/annotation/text_selection_service.dart';

/// 标注服务
/// 提供标注的业务逻辑处理
import 'package:legado_ios/services/database/database_service.dart';

class AnnotationService {
  final TextAnnotationRepository _repository;

  AnnotationService({required DatabaseService databaseService})
    : _repository = TextAnnotationRepository(databaseService: databaseService);

  /// 创建新标注
  ///
  /// [bookUrl] 书籍URL
  /// [bookName] 书名
  /// [bookAuthor] 作者
  /// [chapterIndex] 章节索引
  /// [chapterName] 章节名称
  /// [selection] 选择结果
  /// [note] 笔记内容
  /// [annotationType] 标注类型
  /// [color] 标注颜色
  /// Returns: 创建的标注对象
  Future<TextAnnotation> createAnnotation({
    required String bookUrl,
    required String bookName,
    String bookAuthor = '',
    required int chapterIndex,
    required String chapterName,
    required TextSelectionResult selection,
    String note = '',
    AnnotationType annotationType = AnnotationType.underline,
    String color = '#FF5722',
  }) async {
    final annotation = TextAnnotation.create(
      bookUrl: bookUrl,
      bookName: bookName,
      bookAuthor: bookAuthor,
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      startOffset: selection.startOffset,
      endOffset: selection.endOffset,
      selectedText: selection.selectedText,
      note: note,
      annotationType: annotationType,
      color: color,
    );

    await _repository.insertAnnotation(annotation);
    return annotation;
  }

  /// 更新标注
  ///
  /// [annotation] 要更新的标注
  /// Returns: 是否更新成功
  Future<bool> updateAnnotation(TextAnnotation annotation) async {
    final result = await _repository.updateAnnotation(annotation);
    return result > 0;
  }

  /// 更新标注的笔记
  ///
  /// [annotationId] 标注ID
  /// [note] 新的笔记内容
  /// Returns: 是否更新成功
  Future<bool> updateAnnotationNote(int annotationId, String note) async {
    final result = await _repository.updateAnnotationNote(annotationId, note);
    return result > 0;
  }

  /// 更新标注颜色
  ///
  /// [annotationId] 标注ID
  /// [color] 新颜色
  /// Returns: 是否更新成功
  Future<bool> updateAnnotationColor(int annotationId, String color) async {
    final result = await _repository.updateAnnotationColor(annotationId, color);
    return result > 0;
  }

  /// 更新标注类型
  ///
  /// [annotationId] 标注ID
  /// [type] 新标注类型
  /// Returns: 是否更新成功
  Future<bool> updateAnnotationType(
    int annotationId,
    AnnotationType type,
  ) async {
    final result = await _repository.updateAnnotationType(annotationId, type);
    return result > 0;
  }

  /// 删除标注
  ///
  /// [annotationId] 标注ID
  /// Returns: 是否删除成功
  Future<bool> deleteAnnotation(int annotationId) async {
    final result = await _repository.deleteAnnotation(annotationId);
    return result > 0;
  }

  /// 批量删除标注
  ///
  /// [annotationIds] 标注ID列表
  /// Returns: 删除的数量
  Future<int> deleteAnnotations(List<int> annotationIds) async {
    return await _repository.deleteAnnotations(annotationIds);
  }

  /// 删除书籍的所有标注
  ///
  /// [bookUrl] 书籍URL
  /// Returns: 删除的数量
  Future<int> deleteBookAnnotations(String bookUrl) async {
    return await _repository.deleteBookAnnotations(bookUrl);
  }

  /// 删除章节的所有标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// Returns: 删除的数量
  Future<int> deleteChapterAnnotations(String bookUrl, int chapterIndex) async {
    return await _repository.deleteChapterAnnotations(bookUrl, chapterIndex);
  }

  /// 获取章节内的标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// Returns: 标注列表
  Future<List<TextAnnotation>> getChapterAnnotations(
    String bookUrl,
    int chapterIndex,
  ) async {
    return await _repository.getChapterAnnotations(bookUrl, chapterIndex);
  }

  /// 获取书籍的所有标注
  ///
  /// [bookUrl] 书籍URL
  /// Returns: 标注列表
  Future<List<TextAnnotation>> getBookAnnotations(String bookUrl) async {
    return await _repository.getBookAnnotations(bookUrl);
  }

  /// 获取所有标注
  ///
  /// Returns: 标注列表
  Future<List<TextAnnotation>> getAllAnnotations() async {
    return await _repository.getAnnotations();
  }

  /// 搜索标注
  ///
  /// [query] 搜索关键词
  /// [bookUrl] 书籍URL（可选）
  /// Returns: 匹配的标注列表
  Future<List<TextAnnotation>> searchAnnotations(
    String query, {
    String? bookUrl,
  }) async {
    return await _repository.searchAnnotations(query, bookUrl: bookUrl);
  }

  /// 获取最近的标注
  ///
  /// [limit] 数量限制
  /// Returns: 最近的标注列表
  Future<List<TextAnnotation>> getRecentAnnotations({int limit = 20}) async {
    return await _repository.getRecentAnnotations(limit: limit);
  }

  /// 检查选择范围是否与现有标注重叠
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// [startOffset] 起始位置
  /// [endOffset] 结束位置
  /// Returns: 重叠的标注列表
  Future<List<TextAnnotation>> findOverlappingAnnotations(
    String bookUrl,
    int chapterIndex,
    int startOffset,
    int endOffset,
  ) async {
    return await _repository.findOverlappingAnnotations(
      bookUrl,
      chapterIndex,
      startOffset,
      endOffset,
    );
  }

  /// 获取按章节分组的标注统计
  ///
  /// [bookUrl] 书籍URL
  /// Returns: Map<章节索引, 标注数量>
  Future<Map<int, int>> getAnnotationCountByChapter(String bookUrl) async {
    return await _repository.getAnnotationCountByChapter(bookUrl);
  }

  /// 获取按类型分组的标注统计
  ///
  /// [bookUrl] 书籍URL（可选）
  /// Returns: Map<标注类型, 数量>
  Future<Map<AnnotationType, int>> getAnnotationCountByType({
    String? bookUrl,
  }) async {
    return await _repository.getAnnotationCountByType(bookUrl: bookUrl);
  }

  /// 导出标注为文本格式
  ///
  /// [bookUrl] 书籍URL（可选）
  /// [format] 导出格式：'txt', 'md', 'json'
  /// Returns: 导出的文本内容
  Future<String> exportAnnotationsAsText(
    String bookUrl, {
    String format = 'txt',
  }) async {
    final annotations = await _repository.getBookAnnotations(bookUrl);

    if (annotations.isEmpty) {
      return '暂无标注';
    }

    switch (format.toLowerCase()) {
      case 'txt':
        return _exportAsTxt(annotations);
      case 'md':
      case 'markdown':
        return _exportAsMarkdown(annotations);
      case 'json':
        return _exportAsJson(annotations);
      default:
        return _exportAsTxt(annotations);
    }
  }

  /// 导出为纯文本格式
  String _exportAsTxt(List<TextAnnotation> annotations) {
    final buffer = StringBuffer();

    // 按书籍分组
    final groupedByBook = <String, List<TextAnnotation>>{};
    for (final annotation in annotations) {
      final key = '${annotation.bookName} - ${annotation.bookAuthor}';
      groupedByBook.putIfAbsent(key, () => []).add(annotation);
    }

    for (final entry in groupedByBook.entries) {
      buffer.writeln('【${entry.key}】');
      buffer.writeln('=' * 50);
      buffer.writeln();

      // 按章节分组
      final groupedByChapter = <String, List<TextAnnotation>>{};
      for (final annotation in entry.value) {
        groupedByChapter
            .putIfAbsent(annotation.chapterInfo, () => [])
            .add(annotation);
      }

      for (final chapterEntry in groupedByChapter.entries) {
        buffer.writeln(chapterEntry.key);
        buffer.writeln('-' * 40);

        for (final annotation in chapterEntry.value) {
          buffer.writeln();
          buffer.writeln('【${annotation.annotationTypeName}】');
          buffer.writeln(annotation.selectedText);

          if (annotation.hasNote) {
            buffer.writeln();
            buffer.writeln('笔记：${annotation.note}');
          }

          buffer.writeln();
          buffer.writeln('标注时间：${annotation.formattedCreateTime}');
          buffer.writeln();
        }

        buffer.writeln();
      }
    }

    return buffer.toString();
  }

  /// 导出为Markdown格式
  String _exportAsMarkdown(List<TextAnnotation> annotations) {
    final buffer = StringBuffer();

    // 按书籍分组
    final groupedByBook = <String, List<TextAnnotation>>{};
    for (final annotation in annotations) {
      final key = '${annotation.bookName} - ${annotation.bookAuthor}';
      groupedByBook.putIfAbsent(key, () => []).add(annotation);
    }

    buffer.writeln('# 我的标注\n');
    buffer.writeln('---\n');

    for (final entry in groupedByBook.entries) {
      buffer.writeln('## ${entry.key}\n');

      // 按章节分组
      final groupedByChapter = <String, List<TextAnnotation>>{};
      for (final annotation in entry.value) {
        groupedByChapter
            .putIfAbsent(annotation.chapterInfo, () => [])
            .add(annotation);
      }

      for (final chapterEntry in groupedByChapter.entries) {
        buffer.writeln('### ${chapterEntry.key}\n');

        for (final annotation in chapterEntry.value) {
          buffer.writeln('**【${annotation.annotationTypeName}】**\n');
          buffer.writeln('> ${annotation.selectedText}\n');

          if (annotation.hasNote) {
            buffer.writeln('**笔记：** ${annotation.note}\n');
          }

          buffer.writeln('*${annotation.formattedCreateTime}*\n');
          buffer.writeln('---\n');
        }
      }
    }

    return buffer.toString();
  }

  /// 导出为JSON格式
  String _exportAsJson(List<TextAnnotation> annotations) {
    final data = {
      'exportTime': DateTime.now().toIso8601String(),
      'total': annotations.length,
      'annotations': annotations.map((a) => a.toJson()).toList(),
    };

    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// 导入标注
  ///
  /// [jsonString] JSON字符串
  /// [replaceExisting] 是否替换已存在的标注
  /// Returns: 成功导入的数量
  Future<int> importAnnotations(
    String jsonString, {
    bool replaceExisting = false,
  }) async {
    try {
      final data = jsonDecode(jsonString) as Map<String, dynamic>;
      final annotationsJson =
          data['annotations'] as List<dynamic>? ?? data as List<dynamic>;

      final annotations = annotationsJson
          .cast<Map<String, dynamic>>()
          .map((json) => json)
          .toList();

      return await _repository.importAnnotations(
        annotations,
        replaceExisting: replaceExisting,
      );
    } catch (e) {
      throw Exception('导入失败：$e');
    }
  }

  /// 合并重叠的标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// Returns: 合并的数量
  Future<int> mergeOverlappingAnnotations(
    String bookUrl,
    int chapterIndex,
  ) async {
    final annotations = await _repository.getChapterAnnotations(
      bookUrl,
      chapterIndex,
    );

    if (annotations.length < 2) {
      return 0;
    }

    // 按起始位置排序
    annotations.sort((a, b) => a.startOffset.compareTo(b.startOffset));

    int mergedCount = 0;
    final toDelete = <int>[];

    for (int i = 0; i < annotations.length - 1; i++) {
      final current = annotations[i];
      final next = annotations[i + 1];

      // 检查是否重叠
      if (current.overlapsWith(next)) {
        // 合并两个标注
        final mergedStart = current.startOffset < next.startOffset
            ? current.startOffset
            : next.startOffset;
        final mergedEnd = current.endOffset > next.endOffset
            ? current.endOffset
            : next.endOffset;

        final mergedText = '${current.selectedText}\n${next.selectedText}';
        final mergedNote = current.hasNote && next.hasNote
            ? '${current.note}\n---\n${next.note}'
            : current.hasNote
            ? current.note
            : next.note;

        // 更新第一个标注
        final merged = current.copyWith(
          startOffset: mergedStart,
          endOffset: mergedEnd,
          selectedText: mergedText,
          note: mergedNote,
        );

        await _repository.updateAnnotation(merged);

        // 标记第二个标注为待删除
        toDelete.add(next.id);
        mergedCount++;
      }
    }

    // 删除被合并的标注
    if (toDelete.isNotEmpty) {
      await _repository.deleteAnnotations(toDelete);
    }

    return mergedCount;
  }

  /// 清理空标注
  ///
  /// Returns: 清理的数量
  Future<int> cleanEmptyAnnotations() async {
    final allAnnotations = await _repository.getAnnotations();
    final toDelete = <int>[];

    for (final annotation in allAnnotations) {
      if (annotation.selectedText.trim().isEmpty) {
        toDelete.add(annotation.id);
      }
    }

    if (toDelete.isNotEmpty) {
      return await _repository.deleteAnnotations(toDelete);
    }

    return 0;
  }
}
