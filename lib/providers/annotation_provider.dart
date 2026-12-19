import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/text_annotation.dart';
import 'package:legado_ios/services/annotation/annotation_service.dart';
import 'package:legado_ios/services/annotation/text_selection_service.dart';

/// 排序类型
enum AnnotationSortType {
  /// 按创建时间倒序（最新的在前）
  timeDesc,

  /// 按创建时间升序（最早的在前）
  timeAsc,

  /// 按章节升序
  chapterAsc,

  /// 按章节倒序
  chapterDesc,
}

/// 标注状态管理
/// 使用Provider模式管理标注的状态
class AnnotationProvider extends ChangeNotifier {
  final AnnotationService _service;

  AnnotationProvider({required AnnotationService annotationService})
    : _service = annotationService;

  // 标注列表
  List<TextAnnotation> _annotations = [];

  // 当前选中的标注
  TextAnnotation? _selectedAnnotation;

  // 加载状态
  bool _isLoading = false;

  // 错误信息
  String? _errorMessage;

  // 排序类型
  AnnotationSortType _sortType = AnnotationSortType.timeDesc;

  // 过滤条件
  AnnotationType? _filterType;
  String? _filterBookUrl;
  int? _filterChapterIndex;

  // 搜索关键词
  String _searchQuery = '';

  // 选择模式
  bool _isSelectionMode = false;

  // 选中的标注ID集合
  final Set<int> _selectedIds = {};

  // Getters
  List<TextAnnotation> get annotations => _annotations;
  TextAnnotation? get selectedAnnotation => _selectedAnnotation;
  bool get isLoading => _isLoading;
  String? get errorMessage => _errorMessage;
  AnnotationSortType get sortType => _sortType;
  AnnotationType? get filterType => _filterType;
  bool get isSelectionMode => _isSelectionMode;
  int get selectedCount => _selectedIds.length;
  int get annotationCount => _annotations.length;
  bool get isAllSelected =>
      _selectedIds.length == _annotations.length && _annotations.isNotEmpty;

  /// 加载标注列表
  ///
  /// [bookUrl] 书籍URL（可选）
  /// [chapterIndex] 章节索引（可选）
  Future<void> loadAnnotations({String? bookUrl, int? chapterIndex}) async {
    _isLoading = true;
    _errorMessage = null;
    _filterBookUrl = bookUrl;
    _filterChapterIndex = chapterIndex;
    notifyListeners();

    try {
      if (bookUrl != null && chapterIndex != null) {
        _annotations = await _service.getChapterAnnotations(
          bookUrl,
          chapterIndex,
        );
      } else if (bookUrl != null) {
        _annotations = await _service.getBookAnnotations(bookUrl);
      } else {
        _annotations = await _service.getAllAnnotations();
      }

      _sortAnnotations();
    } catch (e) {
      _errorMessage = '加载标注失败: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 刷新标注列表
  Future<void> refreshAnnotations() async {
    await loadAnnotations(
      bookUrl: _filterBookUrl,
      chapterIndex: _filterChapterIndex,
    );
  }

  /// 创建标注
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
  /// Returns: 创建的标注
  Future<TextAnnotation?> createAnnotation({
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
    try {
      final annotation = await _service.createAnnotation(
        bookUrl: bookUrl,
        bookName: bookName,
        bookAuthor: bookAuthor,
        chapterIndex: chapterIndex,
        chapterName: chapterName,
        selection: selection,
        note: note,
        annotationType: annotationType,
        color: color,
      );

      // 如果当前过滤条件匹配，则添加到列表
      if (_shouldIncludeAnnotation(annotation)) {
        _annotations.add(annotation);
        _sortAnnotations();
        notifyListeners();
      }

      return annotation;
    } catch (e) {
      _errorMessage = '创建标注失败: $e';
      notifyListeners();
      return null;
    }
  }

  /// 更新标注
  ///
  /// [annotation] 要更新的标注
  /// Returns: 是否成功
  Future<bool> updateAnnotation(TextAnnotation annotation) async {
    try {
      final success = await _service.updateAnnotation(annotation);

      if (success) {
        final index = _annotations.indexWhere((a) => a.id == annotation.id);
        if (index != -1) {
          _annotations[index] = annotation;
          if (_selectedAnnotation?.id == annotation.id) {
            _selectedAnnotation = annotation;
          }
          notifyListeners();
        }
      }

      return success;
    } catch (e) {
      _errorMessage = '更新标注失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// 更新标注笔记
  ///
  /// [annotationId] 标注ID
  /// [note] 新笔记内容
  /// Returns: 是否成功
  Future<bool> updateNote(int annotationId, String note) async {
    try {
      final success = await _service.updateAnnotationNote(annotationId, note);

      if (success) {
        final index = _annotations.indexWhere((a) => a.id == annotationId);
        if (index != -1) {
          _annotations[index] = _annotations[index].copyWith(note: note);
          notifyListeners();
        }
      }

      return success;
    } catch (e) {
      _errorMessage = '更新笔记失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// 更新标注颜色
  ///
  /// [annotationId] 标注ID
  /// [color] 新颜色
  /// Returns: 是否成功
  Future<bool> updateColor(int annotationId, String color) async {
    try {
      final success = await _service.updateAnnotationColor(annotationId, color);

      if (success) {
        final index = _annotations.indexWhere((a) => a.id == annotationId);
        if (index != -1) {
          _annotations[index] = _annotations[index].copyWith(color: color);
          notifyListeners();
        }
      }

      return success;
    } catch (e) {
      _errorMessage = '更新颜色失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// 更新标注类型
  ///
  /// [annotationId] 标注ID
  /// [type] 新类型
  /// Returns: 是否成功
  Future<bool> updateType(int annotationId, AnnotationType type) async {
    try {
      final success = await _service.updateAnnotationType(annotationId, type);

      if (success) {
        final index = _annotations.indexWhere((a) => a.id == annotationId);
        if (index != -1) {
          _annotations[index] = _annotations[index].copyWith(
            annotationType: type,
          );
          notifyListeners();
        }
      }

      return success;
    } catch (e) {
      _errorMessage = '更新类型失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// 删除标注
  ///
  /// [annotationId] 标注ID
  /// Returns: 是否成功
  Future<bool> deleteAnnotation(int annotationId) async {
    try {
      final success = await _service.deleteAnnotation(annotationId);

      if (success) {
        _annotations.removeWhere((a) => a.id == annotationId);
        _selectedIds.remove(annotationId);
        if (_selectedAnnotation?.id == annotationId) {
          _selectedAnnotation = null;
        }
        notifyListeners();
      }

      return success;
    } catch (e) {
      _errorMessage = '删除标注失败: $e';
      notifyListeners();
      return false;
    }
  }

  /// 批量删除标注
  ///
  /// [annotationIds] 标注ID列表
  /// Returns: 删除的数量
  Future<int> deleteAnnotations(List<int> annotationIds) async {
    try {
      final count = await _service.deleteAnnotations(annotationIds);

      if (count > 0) {
        _annotations.removeWhere((a) => annotationIds.contains(a.id));
        _selectedIds.removeAll(annotationIds);
        notifyListeners();
      }

      return count;
    } catch (e) {
      _errorMessage = '批量删除失败: $e';
      notifyListeners();
      return 0;
    }
  }

  /// 删除所有标注
  ///
  /// Returns: 删除的数量
  Future<int> deleteAllAnnotations() async {
    try {
      int count;
      if (_filterBookUrl != null) {
        count = await _service.deleteBookAnnotations(_filterBookUrl!);
      } else {
        count = _annotations.length;
        for (final annotation in _annotations) {
          await _service.deleteAnnotation(annotation.id);
        }
      }

      _annotations.clear();
      _selectedIds.clear();
      _selectedAnnotation = null;
      notifyListeners();

      return count;
    } catch (e) {
      _errorMessage = '删除全部失败: $e';
      notifyListeners();
      return 0;
    }
  }

  /// 删除选中的标注
  ///
  /// Returns: 删除的数量
  Future<int> deleteSelectedAnnotations() async {
    if (_selectedIds.isEmpty) return 0;

    final count = await deleteAnnotations(_selectedIds.toList());
    if (count > 0) {
      _isSelectionMode = false;
      _selectedIds.clear();
    }
    return count;
  }

  /// 搜索标注
  ///
  /// [query] 搜索关键词
  Future<void> searchAnnotations(String query) async {
    _searchQuery = query;

    if (query.isEmpty) {
      await refreshAnnotations();
      return;
    }

    _isLoading = true;
    _errorMessage = null;
    notifyListeners();

    try {
      _annotations = await _service.searchAnnotations(
        query,
        bookUrl: _filterBookUrl,
      );
      _sortAnnotations();
    } catch (e) {
      _errorMessage = '搜索失败: $e';
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 清除搜索
  Future<void> clearSearch() async {
    _searchQuery = '';
    await refreshAnnotations();
  }

  /// 设置排序类型
  void changeSortType(AnnotationSortType sortType) {
    _sortType = sortType;
    _sortAnnotations();
    notifyListeners();
  }

  /// 设置过滤类型
  void setFilterType(AnnotationType? type) {
    _filterType = type;
    _applyFilters();
    notifyListeners();
  }

  /// 选择标注
  void selectAnnotation(TextAnnotation? annotation) {
    _selectedAnnotation = annotation;
    notifyListeners();
  }

  /// 切换选择模式
  void toggleSelectionMode() {
    _isSelectionMode = !_isSelectionMode;
    if (!_isSelectionMode) {
      _selectedIds.clear();
    }
    notifyListeners();
  }

  /// 切换标注的选中状态
  void toggleAnnotationSelection(int annotationId) {
    if (_selectedIds.contains(annotationId)) {
      _selectedIds.remove(annotationId);
    } else {
      _selectedIds.add(annotationId);
    }
    notifyListeners();
  }

  /// 检查标注是否被选中
  bool isAnnotationSelected(int annotationId) {
    return _selectedIds.contains(annotationId);
  }

  /// 全选/取消全选
  void toggleSelectAll() {
    if (isAllSelected) {
      _selectedIds.clear();
    } else {
      _selectedIds.clear();
      _selectedIds.addAll(_annotations.map((a) => a.id));
    }
    notifyListeners();
  }

  /// 导出标注
  ///
  /// [format] 导出格式：'txt', 'md', 'json'
  /// Returns: 导出的文本内容
  Future<String> exportAnnotations(String format) async {
    if (_filterBookUrl == null) {
      throw Exception('请先选择要导出的书籍');
    }

    try {
      return await _service.exportAnnotationsAsText(
        _filterBookUrl!,
        format: format,
      );
    } catch (e) {
      _errorMessage = '导出失败: $e';
      notifyListeners();
      rethrow;
    }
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
      final count = await _service.importAnnotations(
        jsonString,
        replaceExisting: replaceExisting,
      );

      await refreshAnnotations();
      return count;
    } catch (e) {
      _errorMessage = '导入失败: $e';
      notifyListeners();
      return 0;
    }
  }

  /// 获取章节标注统计
  ///
  /// Returns: Map<章节索引, 标注数量>
  Future<Map<int, int>> getChapterStatistics() async {
    if (_filterBookUrl == null) return {};

    try {
      return await _service.getAnnotationCountByChapter(_filterBookUrl!);
    } catch (e) {
      _errorMessage = '获取统计失败: $e';
      notifyListeners();
      return {};
    }
  }

  /// 获取类型统计
  ///
  /// Returns: Map<标注类型, 数量>
  Future<Map<AnnotationType, int>> getTypeStatistics() async {
    try {
      return await _service.getAnnotationCountByType(bookUrl: _filterBookUrl);
    } catch (e) {
      _errorMessage = '获取统计失败: $e';
      notifyListeners();
      return {};
    }
  }

  /// 排序标注列表
  void _sortAnnotations() {
    switch (_sortType) {
      case AnnotationSortType.timeDesc:
        _annotations.sort((a, b) => b.createTime.compareTo(a.createTime));
        break;
      case AnnotationSortType.timeAsc:
        _annotations.sort((a, b) => a.createTime.compareTo(b.createTime));
        break;
      case AnnotationSortType.chapterAsc:
        _annotations.sort((a, b) {
          final chapterCompare = a.chapterIndex.compareTo(b.chapterIndex);
          if (chapterCompare != 0) return chapterCompare;
          return a.startOffset.compareTo(b.startOffset);
        });
        break;
      case AnnotationSortType.chapterDesc:
        _annotations.sort((a, b) {
          final chapterCompare = b.chapterIndex.compareTo(a.chapterIndex);
          if (chapterCompare != 0) return chapterCompare;
          return b.startOffset.compareTo(a.startOffset);
        });
        break;
    }
  }

  /// 应用过滤条件
  void _applyFilters() {
    // 重新加载以应用过滤器
    refreshAnnotations();
  }

  /// 检查标注是否应该包含在当前列表中
  bool _shouldIncludeAnnotation(TextAnnotation annotation) {
    if (_filterBookUrl != null && annotation.bookUrl != _filterBookUrl) {
      return false;
    }

    if (_filterChapterIndex != null &&
        annotation.chapterIndex != _filterChapterIndex) {
      return false;
    }

    if (_filterType != null && annotation.annotationType != _filterType) {
      return false;
    }

    if (_searchQuery.isNotEmpty) {
      final query = _searchQuery.toLowerCase();
      if (!annotation.selectedText.toLowerCase().contains(query) &&
          !annotation.note.toLowerCase().contains(query)) {
        return false;
      }
    }

    return true;
  }

  /// 清除错误信息
  void clearError() {
    _errorMessage = null;
    notifyListeners();
  }
}
