import 'package:legado_ios/models/content_edit_record.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

/// 内容编辑记录仓库
///
/// 负责内容编辑记录的数据库CRUD操作
class ContentEditRepository {
  final DatabaseService _databaseService = DatabaseService();

  /// 保存编辑记录
  Future<void> saveRecord(ContentEditRecord record) async {
    final Database db = await _databaseService.database;
    final Map<String, dynamic> values = <String, dynamic>{
      'id': record.id,
      'book_url': record.bookUrl,
      'book_name': record.bookName,
      'chapter_index': record.chapterIndex,
      'chapter_name': record.chapterName,
      'original_content': record.originalContent,
      'edited_content': record.editedContent,
      'edit_type': record.editType.name,
      'reason': record.reason,
      'create_time': record.createTime.millisecondsSinceEpoch,
      'is_applied': record.isApplied ? 1 : 0,
      'start_offset': record.startOffset,
      'end_offset': record.endOffset,
    };

    await db.insert(
      'content_edit_records',
      values,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  /// 批量保存编辑记录
  Future<void> saveRecords(List<ContentEditRecord> records) async {
    final Database db = await _databaseService.database;
    final Batch batch = db.batch();

    for (final ContentEditRecord record in records) {
      final Map<String, dynamic> values = <String, dynamic>{
        'id': record.id,
        'book_url': record.bookUrl,
        'book_name': record.bookName,
        'chapter_index': record.chapterIndex,
        'chapter_name': record.chapterName,
        'original_content': record.originalContent,
        'edited_content': record.editedContent,
        'edit_type': record.editType.name,
        'reason': record.reason,
        'create_time': record.createTime.millisecondsSinceEpoch,
        'is_applied': record.isApplied ? 1 : 0,
        'start_offset': record.startOffset,
        'end_offset': record.endOffset,
      };

      batch.insert(
        'content_edit_records',
        values,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    await batch.commit(noResult: true);
  }

  /// 根据ID获取编辑记录
  Future<ContentEditRecord?> getRecordById(String id) async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> results = await db.query(
      'content_edit_records',
      where: 'id = ?',
      whereArgs: <String>[id],
    );

    if (results.isEmpty) {
      return null;
    }

    return _mapToRecord(results.first);
  }

  /// 获取指定书籍的所有编辑记录
  Future<List<ContentEditRecord>> getRecordsByBookUrl(String bookUrl) async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> results = await db.query(
      'content_edit_records',
      where: 'book_url = ?',
      whereArgs: <String>[bookUrl],
      orderBy: 'create_time DESC',
    );

    return results.map(_mapToRecord).toList();
  }

  /// 获取指定章节的所有编辑记录
  Future<List<ContentEditRecord>> getRecordsByChapter(
    String bookUrl,
    int chapterIndex,
  ) async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> results = await db.query(
      'content_edit_records',
      where: 'book_url = ? AND chapter_index = ?',
      whereArgs: <dynamic>[bookUrl, chapterIndex],
      orderBy: 'create_time DESC',
    );

    return results.map(_mapToRecord).toList();
  }

  /// 获取已应用的编辑记录
  Future<List<ContentEditRecord>> getAppliedRecordsByChapter(
    String bookUrl,
    int chapterIndex,
  ) async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> results = await db.query(
      'content_edit_records',
      where: 'book_url = ? AND chapter_index = ? AND is_applied = 1',
      whereArgs: <dynamic>[bookUrl, chapterIndex],
      orderBy: 'create_time ASC',
    );

    return results.map(_mapToRecord).toList();
  }

  /// 获取所有编辑记录
  Future<List<ContentEditRecord>> getAllRecords() async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> results = await db.query(
      'content_edit_records',
      orderBy: 'create_time DESC',
    );

    return results.map(_mapToRecord).toList();
  }

  /// 更新编辑记录
  Future<void> updateRecord(ContentEditRecord record) async {
    final Database db = await _databaseService.database;
    final Map<String, dynamic> values = <String, dynamic>{
      'book_url': record.bookUrl,
      'book_name': record.bookName,
      'chapter_index': record.chapterIndex,
      'chapter_name': record.chapterName,
      'original_content': record.originalContent,
      'edited_content': record.editedContent,
      'edit_type': record.editType.name,
      'reason': record.reason,
      'create_time': record.createTime.millisecondsSinceEpoch,
      'is_applied': record.isApplied ? 1 : 0,
      'start_offset': record.startOffset,
      'end_offset': record.endOffset,
    };

    await db.update(
      'content_edit_records',
      values,
      where: 'id = ?',
      whereArgs: <String>[record.id],
    );
  }

  /// 标记编辑记录为已应用
  Future<void> markAsApplied(String id) async {
    final Database db = await _databaseService.database;
    await db.update(
      'content_edit_records',
      <String, dynamic>{'is_applied': 1},
      where: 'id = ?',
      whereArgs: <String>[id],
    );
  }

  /// 标记编辑记录为未应用
  Future<void> markAsUnapplied(String id) async {
    final Database db = await _databaseService.database;
    await db.update(
      'content_edit_records',
      <String, dynamic>{'is_applied': 0},
      where: 'id = ?',
      whereArgs: <String>[id],
    );
  }

  /// 删除编辑记录
  Future<void> deleteRecord(String id) async {
    final Database db = await _databaseService.database;
    await db.delete(
      'content_edit_records',
      where: 'id = ?',
      whereArgs: <String>[id],
    );
  }

  /// 删除指定书籍的所有编辑记录
  Future<void> deleteRecordsByBookUrl(String bookUrl) async {
    final Database db = await _databaseService.database;
    await db.delete(
      'content_edit_records',
      where: 'book_url = ?',
      whereArgs: <String>[bookUrl],
    );
  }

  /// 删除指定章节的所有编辑记录
  Future<void> deleteRecordsByChapter(String bookUrl, int chapterIndex) async {
    final Database db = await _databaseService.database;
    await db.delete(
      'content_edit_records',
      where: 'book_url = ? AND chapter_index = ?',
      whereArgs: <dynamic>[bookUrl, chapterIndex],
    );
  }

  /// 清空所有编辑记录
  Future<void> clearAllRecords() async {
    final Database db = await _databaseService.database;
    await db.delete('content_edit_records');
  }

  /// 获取编辑记录总数
  Future<int> getRecordCount() async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM content_edit_records',
    );
    return (result.first['count'] as int?) ?? 0;
  }

  /// 获取指定书籍的编辑记录数
  Future<int> getRecordCountByBookUrl(String bookUrl) async {
    final Database db = await _databaseService.database;
    final List<Map<String, dynamic>> result = await db.rawQuery(
      'SELECT COUNT(*) as count FROM content_edit_records WHERE book_url = ?',
      <String>[bookUrl],
    );
    return (result.first['count'] as int?) ?? 0;
  }

  /// 检查是否存在冲突的编辑
  Future<List<ContentEditRecord>> findConflictingEdits(
    ContentEditRecord record,
  ) async {
    final List<ContentEditRecord> chapterRecords = await getRecordsByChapter(
      record.bookUrl,
      record.chapterIndex,
    );

    return chapterRecords
        .where((ContentEditRecord r) => r.conflictsWith(record))
        .toList();
  }

  /// 将数据库映射转换为编辑记录对象
  ContentEditRecord _mapToRecord(Map<String, dynamic> map) {
    return ContentEditRecord(
      id: map['id'] as String,
      bookUrl: map['book_url'] as String,
      bookName: map['book_name'] as String,
      chapterIndex: map['chapter_index'] as int,
      chapterName: map['chapter_name'] as String,
      originalContent: map['original_content'] as String,
      editedContent: map['edited_content'] as String,
      editType: _parseEditType(map['edit_type'] as String),
      reason: map['reason'] as String? ?? '',
      createTime: DateTime.fromMillisecondsSinceEpoch(
        map['create_time'] as int,
      ),
      isApplied: (map['is_applied'] as int) == 1,
      startOffset: map['start_offset'] as int? ?? 0,
      endOffset: map['end_offset'] as int? ?? 0,
    );
  }

  /// 解析编辑类型字符串
  ContentEditType _parseEditType(String type) {
    switch (type) {
      case 'correction':
        return ContentEditType.correction;
      case 'addition':
        return ContentEditType.addition;
      case 'deletion':
        return ContentEditType.deletion;
      case 'replacement':
        return ContentEditType.replacement;
      default:
        return ContentEditType.correction;
    }
  }
}
