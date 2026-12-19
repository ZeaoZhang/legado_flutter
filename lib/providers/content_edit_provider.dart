import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/content_edit_record.dart';
import 'package:legado_ios/services/edit/content_edit_service.dart';

/// 内容编辑Provider
///
/// 管理内容编辑的状态，包括编辑记录、撤销/重做栈等
class ContentEditProvider extends ChangeNotifier {
  /// 构造函数，支持依赖注入（主要用于测试）
  ContentEditProvider({ContentEditService? editService})
    : _editService = editService ?? ContentEditService();

  final ContentEditService _editService;

  /// 当前章节的编辑记录列表
  List<ContentEditRecord> _editRecords = <ContentEditRecord>[];

  /// 撤销栈
  final List<ContentEditRecord> _undoStack = <ContentEditRecord>[];

  /// 重做栈
  final List<ContentEditRecord> _redoStack = <ContentEditRecord>[];

  /// 当前显示的内容
  String _currentContent = '';

  /// 原始内容
  String _originalContent = '';

  /// 是否正在加载
  bool _isLoading = false;

  /// 是否有未保存的更改
  bool _hasUnsavedChanges = false;

  // Getters
  List<ContentEditRecord> get editRecords => _editRecords;
  List<ContentEditRecord> get undoStack => _undoStack;
  List<ContentEditRecord> get redoStack => _redoStack;
  String get currentContent => _currentContent;
  String get originalContent => _originalContent;
  bool get isLoading => _isLoading;
  bool get hasUnsavedChanges => _hasUnsavedChanges;
  bool get canUndo => _undoStack.isNotEmpty;
  bool get canRedo => _redoStack.isNotEmpty;

  /// 加载章节的编辑记录
  Future<void> loadEditRecords(String bookUrl, int chapterIndex) async {
    _isLoading = true;
    notifyListeners();

    try {
      _editRecords = await _editService.getChapterEdits(bookUrl, chapterIndex);
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 初始化编辑器
  Future<void> initEditor({
    required String bookUrl,
    required int chapterIndex,
    required String originalContent,
  }) async {
    _originalContent = originalContent;
    await loadEditRecords(bookUrl, chapterIndex);

    // 应用所有已启用的编辑
    _currentContent = await _editService.getEditedContent(
      bookUrl,
      chapterIndex,
      originalContent,
    );

    _undoStack.clear();
    _redoStack.clear();
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  /// 应用编辑
  Future<void> applyEdit(ContentEditRecord record) async {
    _currentContent = _editService.applyEdit(_currentContent, record);
    await _editService.applyAndMarkEdit(_currentContent, record);

    // 更新编辑记录列表
    final int index = _editRecords.indexWhere(
      (ContentEditRecord r) => r.id == record.id,
    );
    if (index >= 0) {
      _editRecords[index] = record.copyWith(isApplied: true);
    }

    // 添加到撤销栈
    _undoStack.add(record);
    _redoStack.clear();
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  /// 撤销最后一次编辑
  Future<void> undo() async {
    if (_undoStack.isEmpty) {
      return;
    }

    final ContentEditRecord lastEdit = _undoStack.removeLast();
    await _editService.unapplyEdit(lastEdit.id);

    // 重新计算内容
    _currentContent = await _editService.getEditedContent(
      lastEdit.bookUrl,
      lastEdit.chapterIndex,
      _originalContent,
    );

    // 更新编辑记录列表
    final int index = _editRecords.indexWhere(
      (ContentEditRecord r) => r.id == lastEdit.id,
    );
    if (index >= 0) {
      _editRecords[index] = lastEdit.copyWith(isApplied: false);
    }

    _redoStack.add(lastEdit);
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  /// 重做编辑
  Future<void> redo() async {
    if (_redoStack.isEmpty) {
      return;
    }

    final ContentEditRecord edit = _redoStack.removeLast();

    // 直接应用编辑，不调用 applyEdit 以避免清空重做栈
    _currentContent = _editService.applyEdit(_currentContent, edit);
    await _editService.applyAndMarkEdit(_currentContent, edit);

    // 更新编辑记录列表
    final int index = _editRecords.indexWhere(
      (ContentEditRecord r) => r.id == edit.id,
    );
    if (index >= 0) {
      _editRecords[index] = edit.copyWith(isApplied: true);
    }

    // 添加到撤销栈（注意：这里不清空重做栈）
    _undoStack.add(edit);
    _hasUnsavedChanges = true;
    notifyListeners();
  }

  /// 撤销指定的编辑记录
  ///
  /// 与 undo() 不同，此方法撤销指定 ID 的编辑，而不是撤销栈顶的编辑
  /// 用于编辑历史页面中撤销特定记录
  Future<void> unapplySpecificEdit(String recordId) async {
    // 查找记录
    final int index = _editRecords.indexWhere(
      (ContentEditRecord r) => r.id == recordId,
    );

    if (index < 0) {
      return; // 记录不存在
    }

    final ContentEditRecord record = _editRecords[index];

    if (!record.isApplied) {
      return; // 记录未应用，无需撤销
    }

    // 标记为未应用
    await _editService.unapplyEdit(recordId);

    // 重新计算内容（重放所有已应用编辑）
    _currentContent = await _editService.getEditedContent(
      record.bookUrl,
      record.chapterIndex,
      _originalContent,
    );

    // 更新编辑记录列表
    _editRecords[index] = record.copyWith(isApplied: false);

    // 从 Undo/Redo 栈中移除该记录
    _undoStack.removeWhere((ContentEditRecord r) => r.id == recordId);
    _redoStack.removeWhere((ContentEditRecord r) => r.id == recordId);

    _hasUnsavedChanges = true;
    notifyListeners();
  }

  /// 保存新编辑
  Future<ContentEditRecord> saveEdit({
    required String bookUrl,
    required String bookName,
    required int chapterIndex,
    required String chapterName,
    required String originalText,
    required String editedText,
    required ContentEditType editType,
    String reason = '',
    int startOffset = 0,
    int endOffset = 0,
  }) async {
    final ContentEditRecord record = await _editService.createEditRecord(
      bookUrl: bookUrl,
      bookName: bookName,
      chapterIndex: chapterIndex,
      chapterName: chapterName,
      originalContent: originalText,
      editedContent: editedText,
      editType: editType,
      reason: reason,
      startOffset: startOffset,
      endOffset: endOffset,
    );

    _editRecords.insert(0, record);
    _hasUnsavedChanges = true;
    notifyListeners();

    return record;
  }

  /// 删除编辑
  Future<void> deleteEdit(String recordId) async {
    await _editService.deleteEdit(recordId);
    _editRecords.removeWhere((ContentEditRecord r) => r.id == recordId);
    _undoStack.removeWhere((ContentEditRecord r) => r.id == recordId);
    _redoStack.removeWhere((ContentEditRecord r) => r.id == recordId);
    notifyListeners();
  }

  /// 清除章节的所有编辑
  ///
  /// 删除指定章节的所有编辑记录（包括数据库），并将内容恢复到原始状态。
  /// 与 reset() 的区别：
  /// - clearChapterEdits: 删除特定章节的编辑，恢复到该章节的原始内容
  /// - reset: 清空所有内存状态，用于 Provider 生命周期结束
  Future<void> clearChapterEdits(String bookUrl, int chapterIndex) async {
    await _editService.clearChapterEdits(bookUrl, chapterIndex);
    _editRecords.clear();
    _undoStack.clear();
    _redoStack.clear();
    _currentContent = _originalContent;
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  /// 获取应用所有编辑后的内容
  String getEditedContent(String originalContent) {
    String content = originalContent;
    for (final ContentEditRecord record in _editRecords.where(
      (ContentEditRecord r) => r.isApplied,
    )) {
      content = _editService.applyEdit(content, record);
    }
    return content;
  }

  /// 检查编辑冲突
  Future<List<ContentEditRecord>> checkConflicts(
    ContentEditRecord record,
  ) async {
    return await _editService.checkConflicts(record);
  }

  /// 标记为已保存
  void markAsSaved() {
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  /// 重置状态
  ///
  /// 用于 Provider 生命周期结束时的完全清空，清除所有内存状态。
  /// 注意：此方法不会操作数据库，仅清空内存中的状态。
  void reset() {
    _editRecords.clear();
    _undoStack.clear();
    _redoStack.clear();
    _currentContent = '';
    _originalContent = '';
    _hasUnsavedChanges = false;
    notifyListeners();
  }

  // ========== 测试辅助方法 ==========
  // 以下方法仅用于单元测试，不应在生产代码中使用

  /// 设置原始内容（仅用于测试）
  @visibleForTesting
  void setOriginalContentForTest(String content) {
    _originalContent = content;
  }

  /// 设置当前内容（仅用于测试）
  @visibleForTesting
  void setCurrentContentForTest(String content) {
    _currentContent = content;
  }

  /// 直接访问 undoStack（仅用于测试）
  @visibleForTesting
  List<ContentEditRecord> get undoStackForTest => _undoStack;

  /// 直接访问 redoStack（仅用于测试）
  @visibleForTesting
  List<ContentEditRecord> get redoStackForTest => _redoStack;

  /// 直接访问 editRecords（仅用于测试）
  @visibleForTesting
  List<ContentEditRecord> get editRecordsForTest => _editRecords;
}
