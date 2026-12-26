import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 文章搜索 Provider
///
/// 支持按指定源、分组或全局搜索 RSS 文章
class RssSearchProvider extends ChangeNotifier {
  final RssRepository _repository;

  RssSearchProvider({required RssRepository repository})
    : _repository = repository;

  // 搜索状态
  List<RssArticle> _searchResults = [];
  bool _isSearching = false;
  int _generation = 0;
  String? _error;
  String _currentKeyword = '';
  RssSearchOptions _currentSearchOptions = const RssSearchOptions.all();

  // 搜索历史
  List<String> _searchHistory = [];
  static const int _maxHistoryCount = 20;

  // Getters
  List<RssArticle> get searchResults => List.unmodifiable(_searchResults);
  bool get isSearching => _isSearching;
  String? get error => _error;
  String get currentKeyword => _currentKeyword;
  RssSearchOptions get currentSearchOptions => _currentSearchOptions;
  bool get hasResults => _searchResults.isNotEmpty;
  bool get hasError => _error != null;
  List<String> get searchHistory => List.unmodifiable(_searchHistory);

  /// 搜索所有 RSS 源中的文章
  Future<void> searchArticles(String keyword) async {
    return searchArticlesWithOptions(
      keyword,
      options: const RssSearchOptions.all(),
    );
  }

  /// 搜索指定 RSS 源中的文章
  Future<void> searchBySource(String keyword, String sourceUrl) async {
    return searchArticlesWithOptions(
      keyword,
      options: RssSearchOptions.singleSource(sourceUrl),
    );
  }

  /// 搜索指定分组中的文章
  Future<void> searchByGroup(String keyword, String groupName) async {
    return searchArticlesWithOptions(
      keyword,
      options: RssSearchOptions.group(groupName),
    );
  }

  /// 搜索文章（带选项）
  ///
  /// [keyword] 搜索关键词（至少 2 个字符）
  /// [options] 搜索选项，支持指定单个源、分组或自定义列表
  Future<void> searchArticlesWithOptions(
    String keyword, {
    required RssSearchOptions options,
  }) async {
    final generation = ++_generation;
    final trimmedKeyword = keyword.trim();

    // 关键词至少 2 个字符
    if (trimmedKeyword.length < 2) {
      _searchResults = [];
      _error = null;
      _isSearching = false;
      _currentKeyword = '';
      _currentSearchOptions = options;
      notifyListeners();
      return;
    }

    _isSearching = true;
    _searchResults = [];
    _error = null;
    _currentKeyword = trimmedKeyword;
    _currentSearchOptions = options;
    notifyListeners();

    try {
      List<RssArticle> results;

      switch (options.scope) {
        case SearchScope.all:
          results = await _repository.searchAllArticles(
            keyword: trimmedKeyword,
            limit: 100,
          );
          break;

        case SearchScope.singleSource:
          if (options.sourceUrl == null || options.sourceUrl!.isEmpty) {
            results = [];
          } else {
            results = await _repository.searchArticlesBySource(
              keyword: trimmedKeyword,
              sourceUrl: options.sourceUrl!,
              limit: 100,
            );
          }
          break;

        case SearchScope.group:
          if (options.groupName == null || options.groupName!.isEmpty) {
            results = [];
          } else {
            results = await _repository.searchArticlesByGroup(
              keyword: trimmedKeyword,
              groupName: options.groupName!,
              limit: 100,
            );
          }
          break;

        case SearchScope.customList:
          if (options.sourceUrls == null || options.sourceUrls!.isEmpty) {
            results = [];
          } else {
            results = await _repository.searchArticlesBySources(
              keyword: trimmedKeyword,
              sourceUrls: options.sourceUrls!,
              limit: 100,
            );
          }
          break;
      }

      if (generation != _generation) return;
      _searchResults = results;

      // 添加到搜索历史
      _addToHistory(trimmedKeyword);

      AppLogger.instance.debug(
        '[RssSearch] 搜索完成: "$trimmedKeyword", '
        '范围: ${options.scopeDescription}, '
        '结果: ${results.length} 篇文章',
      );
    } catch (e, stackTrace) {
      if (generation != _generation) return;
      AppLogger.instance.error('[RssSearch] 搜索失败', e, stackTrace);
      _error = '搜索失败: $e';
    } finally {
      if (generation == _generation) {
        _isSearching = false;
        notifyListeners();
      }
    }
  }

  /// 清除搜索结果
  void clearSearchResults() {
    _generation++;
    _isSearching = false;
    _searchResults = [];
    _currentKeyword = '';
    _error = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _generation++;
    super.dispose();
  }

  /// 清除错误
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 添加到搜索历史
  void _addToHistory(String keyword) {
    // 移除已存在的相同关键词
    _searchHistory.remove(keyword);
    // 添加到开头
    _searchHistory.insert(0, keyword);
    // 限制历史数量
    if (_searchHistory.length > _maxHistoryCount) {
      _searchHistory = _searchHistory.sublist(0, _maxHistoryCount);
    }
  }

  /// 从历史中移除
  void removeFromHistory(String keyword) {
    _searchHistory.remove(keyword);
    notifyListeners();
  }

  /// 清除搜索历史
  void clearHistory() {
    _searchHistory.clear();
    notifyListeners();
  }

  /// 获取可用的 RSS 源分组列表
  Future<List<String>> getAvailableGroups() async {
    final sources = await _repository.getEnabledSources();
    final groups = <String>{};
    for (final source in sources) {
      if (source.sourceGroup != null && source.sourceGroup!.isNotEmpty) {
        // 分组可能是逗号分隔的多个分组
        final groupList = source.sourceGroup!.split(',');
        for (final group in groupList) {
          final trimmed = group.trim();
          if (trimmed.isNotEmpty) {
            groups.add(trimmed);
          }
        }
      }
    }
    return groups.toList()..sort();
  }

  /// 获取可用的 RSS 源列表
  Future<List<RssSource>> getAvailableSources() async {
    return _repository.getEnabledSources();
  }
}
