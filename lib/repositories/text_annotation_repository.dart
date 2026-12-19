import 'package:sqflite/sqflite.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';

/// 文本标注数据访问层
/// 负责标注的增删改查操作
class TextAnnotationRepository extends BaseRepository {
  static const String _tableName = 'text_annotations';
  final BookRepository _bookRepository;

  /// Constructor
  TextAnnotationRepository({
    super.databaseService,
    BookRepository? bookRepository,
  }) : _bookRepository =
           bookRepository ?? BookRepository(databaseService: databaseService);

  /// 获取所有标注
  ///
  /// [bookUrl] 书籍URL（可选）
  /// [bookName] 书名（可选）
  /// [bookAuthor] 作者（可选）
  /// [chapterIndex] 章节索引（可选）
  /// [annotationType] 标注类型（可选）
  /// [orderBy] 排序字段
  Future<List<TextAnnotation>> getAnnotations({
    String? bookUrl,
    String? bookName,
    String? bookAuthor,
    int? chapterIndex,
    AnnotationType? annotationType,
    String orderBy = 'create_time DESC',
  }) async {
    final db = await database;

    String? where;
    List<dynamic>? whereArgs = [];

    // 构建WHERE子句
    List<String> conditions = [];
    if (bookUrl != null) {
      conditions.add('book_url = ?');
      whereArgs.add(bookUrl);
    }
    if (bookName != null && bookAuthor != null) {
      conditions.add('book_name = ? AND book_author = ?');
      whereArgs.addAll([bookName, bookAuthor]);
    } else if (bookName != null) {
      conditions.add('book_name = ?');
      whereArgs.add(bookName);
    }
    if (chapterIndex != null) {
      conditions.add('chapter_index = ?');
      whereArgs.add(chapterIndex);
    }
    if (annotationType != null) {
      conditions.add('annotation_type = ?');
      whereArgs.add(annotationType.index);
    }

    if (conditions.isNotEmpty) {
      where = conditions.join(' AND ');
    }

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: where,
      whereArgs: whereArgs.isEmpty ? null : whereArgs,
      orderBy: orderBy,
    );

    return maps.map((map) => TextAnnotation.fromJson(map)).toList();
  }

  /// 获取章节内的标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  Future<List<TextAnnotation>> getChapterAnnotations(
    String bookUrl,
    int chapterIndex,
  ) async {
    return getAnnotations(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      orderBy: 'start_offset ASC',
    );
  }

  /// 获取书籍的所有标注
  ///
  /// [bookUrl] 书籍URL
  Future<List<TextAnnotation>> getBookAnnotations(String bookUrl) async {
    return getAnnotations(
      bookUrl: bookUrl,
      orderBy: 'chapter_index ASC, start_offset ASC',
    );
  }

  /// 根据ID获取标注
  ///
  /// [id] 标注ID（时间戳）
  Future<TextAnnotation?> getAnnotationById(int id) async {
    final db = await database;

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return TextAnnotation.fromJson(maps.first);
  }

  /// 查找与指定范围重叠的标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// [startOffset] 起始位置
  /// [endOffset] 结束位置
  Future<List<TextAnnotation>> findOverlappingAnnotations(
    String bookUrl,
    int chapterIndex,
    int startOffset,
    int endOffset,
  ) async {
    final db = await database;

    // 查找重叠的标注：
    // 条件：NOT (end_offset <= startOffset OR start_offset >= endOffset)
    // 简化为：end_offset > startOffset AND start_offset < endOffset
    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where:
          'book_url = ? AND chapter_index = ? AND end_offset > ? AND start_offset < ?',
      whereArgs: [bookUrl, chapterIndex, startOffset, endOffset],
      orderBy: 'start_offset ASC',
    );

    return maps.map((map) => TextAnnotation.fromJson(maps.first)).toList();
  }

  /// 添加标注
  ///
  /// [annotation] 标注对象
  /// Returns: 插入的行数
  Future<int> insertAnnotation(TextAnnotation annotation) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    await _bookRepository.updateBookProgress(
      bookUrl: annotation.bookUrl,
      chapterIndex: annotation.chapterIndex,
      chapterPos: annotation.startOffset,
      chapterTitle: annotation.chapterName,
    );

    return await db.insert(
      _tableName,
      annotation.toJson(),
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 批量添加标注
  ///
  /// [annotations] 标注列表
  Future<void> insertAnnotations(List<TextAnnotation> annotations) async {
    final db = await database;
    final batch = db.batch();

    for (final annotation in annotations) {
      batch.insert(
        _tableName,
        annotation.toJson(),
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
      // Update book's dur_chapter_time to mark it as modified
      await _bookRepository.updateBookProgress(
        bookUrl: annotation.bookUrl,
        chapterIndex: annotation.chapterIndex,
        chapterPos: annotation.startOffset,
        chapterTitle: annotation.chapterName,
      );
    }

    await batch.commit(noResult: true);
  }

  /// 更新标注
  ///
  /// [annotation] 标注对象
  /// Returns: 更新的行数
  Future<int> updateAnnotation(TextAnnotation annotation) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    await _bookRepository.updateBookProgress(
      bookUrl: annotation.bookUrl,
      chapterIndex: annotation.chapterIndex,
      chapterPos: annotation.startOffset,
      chapterTitle: annotation.chapterName,
    );

    // 更新时重新设置更新时间
    final updatedAnnotation = annotation.copyWith(
      updateTime: DateTime.now().millisecondsSinceEpoch,
    );

    return await db.update(
      _tableName,
      updatedAnnotation.toJson(),
      where: 'id = ?',
      whereArgs: [annotation.id],
    );
  }

  /// 更新标注的笔记
  ///
  /// [id] 标注ID
  /// [note] 新笔记内容
  /// Returns: 更新的行数
  Future<int> updateAnnotationNote(int id, String note) async {
    final db = await database;

    // Get the annotation to find the associated book
    final annotation = await getAnnotationById(id);
    if (annotation != null) {
      // Update book's dur_chapter_time to mark it as modified
      await _bookRepository.updateBookProgress(
        bookUrl: annotation.bookUrl,
        chapterIndex: annotation.chapterIndex,
        chapterPos: annotation.startOffset,
        chapterTitle: annotation.chapterName,
      );
    }

    return await db.update(
      _tableName,
      {'note': note, 'update_time': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 更新标注颜色
  ///
  /// [id] 标注ID
  /// [color] 新颜色
  /// Returns: 更新的行数
  Future<int> updateAnnotationColor(int id, String color) async {
    final db = await database;

    // Get the annotation to find the associated book
    final annotation = await getAnnotationById(id);
    if (annotation != null) {
      // Update book's dur_chapter_time to mark it as modified
      await _bookRepository.updateBookProgress(
        bookUrl: annotation.bookUrl,
        chapterIndex: annotation.chapterIndex,
        chapterPos: annotation.startOffset,
        chapterTitle: annotation.chapterName,
      );
    }

    return await db.update(
      _tableName,
      {'color': color, 'update_time': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 更新标注类型
  ///
  /// [id] 标注ID
  /// [type] 新标注类型
  /// Returns: 更新的行数
  Future<int> updateAnnotationType(int id, AnnotationType type) async {
    final db = await database;

    // Get the annotation to find the associated book
    final annotation = await getAnnotationById(id);
    if (annotation != null) {
      // Update book's dur_chapter_time to mark it as modified
      await _bookRepository.updateBookProgress(
        bookUrl: annotation.bookUrl,
        chapterIndex: annotation.chapterIndex,
        chapterPos: annotation.startOffset,
        chapterTitle: annotation.chapterName,
      );
    }

    return await db.update(
      _tableName,
      {
        'annotation_type': type.index,
        'update_time': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 删除标注
  ///
  /// [id] 标注ID
  /// Returns: 删除的行数
  Future<int> deleteAnnotation(int id) async {
    final db = await database;

    // Get the annotation to find the associated book
    final annotation = await getAnnotationById(id);
    if (annotation != null) {
      // Update book's dur_chapter_time to mark it as modified
      await _bookRepository.updateBookProgress(
        bookUrl: annotation.bookUrl,
        chapterIndex: annotation.chapterIndex,
        chapterPos: annotation.startOffset,
        chapterTitle: annotation.chapterName,
      );
    }

    return await db.delete(_tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// 删除书籍的所有标注
  ///
  /// [bookUrl] 书籍URL
  /// Returns: 删除的行数
  Future<int> deleteBookAnnotations(String bookUrl) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    await _bookRepository.updateBookProgress(
      bookUrl: bookUrl,
      chapterIndex: 0,
      chapterPos: 0,
    );

    return await db.delete(
      _tableName,
      where: 'book_url = ?',
      whereArgs: [bookUrl],
    );
  }

  /// 删除章节的所有标注
  ///
  /// [bookUrl] 书籍URL
  /// [chapterIndex] 章节索引
  /// Returns: 删除的行数
  Future<int> deleteChapterAnnotations(String bookUrl, int chapterIndex) async {
    final db = await database;

    // Update book's dur_chapter_time to mark it as modified
    await _bookRepository.updateBookProgress(
      bookUrl: bookUrl,
      chapterIndex: chapterIndex,
      chapterPos: 0,
    );

    return await db.delete(
      _tableName,
      where: 'book_url = ? AND chapter_index = ?',
      whereArgs: [bookUrl, chapterIndex],
    );
  }

  /// 批量删除标注
  ///
  /// [ids] 标注ID列表
  /// Returns: 删除的行数
  Future<int> deleteAnnotations(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final db = await database;
    final placeholders = List.filled(ids.length, '?').join(',');

    return await db.delete(
      _tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 删除所有标注
  ///
  /// Returns: 删除的行数
  Future<int> deleteAllAnnotations() async {
    final db = await database;
    return await db.delete(_tableName);
  }

  /// 获取标注数量
  ///
  /// [bookUrl] 书籍URL（可选）
  /// [chapterIndex] 章节索引（可选）
  Future<int> getAnnotationCount({String? bookUrl, int? chapterIndex}) async {
    final db = await database;

    String? where;
    List<dynamic>? whereArgs;

    if (bookUrl != null && chapterIndex != null) {
      where = 'book_url = ? AND chapter_index = ?';
      whereArgs = [bookUrl, chapterIndex];
    } else if (bookUrl != null) {
      where = 'book_url = ?';
      whereArgs = [bookUrl];
    }

    final result = await db.query(
      _tableName,
      columns: ['COUNT(*) as count'],
      where: where,
      whereArgs: whereArgs,
    );

    return result.first['count'] as int;
  }

  /// 搜索标注
  ///
  /// [query] 搜索关键词
  /// [bookUrl] 书籍URL（可选）
  Future<List<TextAnnotation>> searchAnnotations(
    String query, {
    String? bookUrl,
  }) async {
    final db = await database;

    String where = 'selected_text LIKE ? OR note LIKE ?';
    List<dynamic> whereArgs = ['%$query%', '%$query%'];

    if (bookUrl != null) {
      where = 'book_url = ? AND ($where)';
      whereArgs = [bookUrl, ...whereArgs];
    }

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      where: where,
      whereArgs: whereArgs,
      orderBy: 'create_time DESC',
    );

    return maps.map((map) => TextAnnotation.fromJson(map)).toList();
  }

  /// 获取最近创建的标注
  ///
  /// [limit] 数量限制
  Future<List<TextAnnotation>> getRecentAnnotations({int limit = 20}) async {
    final db = await database;

    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      orderBy: 'create_time DESC',
      limit: limit,
    );

    return maps.map((map) => TextAnnotation.fromJson(map)).toList();
  }

  /// 获取所有包含标注的书籍URL
  Future<List<String>> getAllBookUrlsWithAnnotations() async {
    final db = await database;
    final List<Map<String, dynamic>> maps = await db.query(
      _tableName,
      columns: ['DISTINCT book_url'],
    );
    return maps.map((map) => map['book_url'] as String).toList();
  }

  /// 获取按章节分组的标注统计
  ///
  /// [bookUrl] 书籍URL
  /// Returns: Map<章节索引, 标注数量>
  Future<Map<int, int>> getAnnotationCountByChapter(String bookUrl) async {
    final db = await database;

    final result = await db.rawQuery(
      '''
      SELECT chapter_index, COUNT(*) as count
      FROM $_tableName
      WHERE book_url = ?
      GROUP BY chapter_index
      ORDER BY chapter_index ASC
    ''',
      [bookUrl],
    );

    return Map.fromEntries(
      result.map(
        (row) => MapEntry(row['chapter_index'] as int, row['count'] as int),
      ),
    );
  }

  /// 获取按类型分组的标注统计
  ///
  /// [bookUrl] 书籍URL（可选）
  /// Returns: Map<标注类型, 数量>
  Future<Map<AnnotationType, int>> getAnnotationCountByType({
    String? bookUrl,
  }) async {
    final db = await database;

    String? where;
    List<dynamic>? whereArgs;
    if (bookUrl != null) {
      where = 'book_url = ?';
      whereArgs = [bookUrl];
    }

    final List<Map<String, dynamic>> result = await db.query(
      _tableName,
      columns: ['annotation_type', 'COUNT(*) as count'],
      where: where,
      whereArgs: whereArgs,
      groupBy: 'annotation_type',
    );

    return Map.fromEntries(
      result.map((row) {
        final type = AnnotationType.values[row['annotation_type'] as int];
        final count = row['count'] as int;
        return MapEntry(type, count);
      }),
    );
  }

  /// 导出标注为JSON
  ///
  /// [bookUrl] 书籍URL（可选）
  Future<List<Map<String, dynamic>>> exportAnnotations({
    String? bookUrl,
  }) async {
    final annotations = await getAnnotations(
      bookUrl: bookUrl,
      orderBy: 'chapter_index ASC, start_offset ASC',
    );

    return annotations.map((a) => a.toJson()).toList();
  }

  /// 导入标注
  ///
  /// [annotationsJson] 标注JSON列表
  /// [replaceExisting] 是否替换已存在的标注
  /// Returns: 成功导入的数量
  Future<int> importAnnotations(
    List<Map<String, dynamic>> annotationsJson, {
    bool replaceExisting = false,
  }) async {
    if (annotationsJson.isEmpty) return 0;

    final db = await database;
    final batch = db.batch();
    int count = 0;

    for (final json in annotationsJson) {
      try {
        final annotation = TextAnnotation.fromJson(json);

        if (replaceExisting) {
          batch.insert(
            _tableName,
            annotation.toJson(),
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        } else {
          // 检查是否已存在
          final existing = await getAnnotationById(annotation.id);
          if (existing == null) {
            batch.insert(
              _tableName,
              annotation.toJson(),
              conflictAlgorithm: ConflictAlgorithm.ignore,
            );
          }
        }
        count++;
      } catch (e) {
        // 忽略无效的标注数据
        continue;
      }
    }

    await batch.commit(noResult: true);
    return count;
  }
}
