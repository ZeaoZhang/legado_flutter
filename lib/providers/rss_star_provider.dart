import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/repositories/rss_star_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 收藏状态管理
class RssStarProvider extends ChangeNotifier {
  RssStarProvider({RssStarRepository? repository})
    : _repository =
          repository ?? RssStarRepository(databaseService: DatabaseService()) {
    reloadStars();
  }

  final RssStarRepository _repository;

  List<RssStar> _stars = [];
  List<String> _groups = [];
  String? _selectedGroup; // null 表示全部
  bool _isLoading = false;
  String? _error;

  List<RssStar> get stars {
    if (_selectedGroup == null) return List.unmodifiable(_stars);
    return _stars.where((s) => s.group == _selectedGroup).toList();
  }

  List<String> get groups => List.unmodifiable(_groups);
  String? get selectedGroup => _selectedGroup;
  bool get isLoading => _isLoading;
  String? get error => _error;
  Set<String> get starredKeys => _stars.map((star) => star.key).toSet();

  bool isStarredSync(String origin, String link) {
    return starredKeys.contains('$origin@$link');
  }
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _safeNotify() {
    if (!_disposed) notifyListeners();
  }

  /// 加载收藏列表
  Future<void> reloadStars() async {
    _isLoading = true;
    _error = null;
    _safeNotify();

    try {
      _stars = await _repository.getAllRssStars();
      _groups = await _repository.getAllGroups();
      AppLogger.instance.debug(
        '[RssStarProvider] Loaded ${_stars.length} stars, ${_groups.length} groups',
      );
    } catch (e, stackTrace) {
      _error = e.toString();
      AppLogger.instance.error(
        '[RssStarProvider] loadStars failed',
        e,
        stackTrace,
      );
    } finally {
      _isLoading = false;
      _safeNotify();
    }
  }

  /// 切换收藏状态
  Future<bool> toggleStar(RssArticle article) async {
    try {
      final isStarred = await _repository.isStarred(
        article.origin,
        article.link,
      );
      if (isStarred) {
        await _repository.deleteRssStar(article.origin, article.link);
      } else {
        final star = article.toStar();
        await _repository.insertRssStar(star);
      }
      await reloadStars();
      return !isStarred;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssStarProvider] toggleStar failed',
        e,
        stackTrace,
      );
      rethrow;
    }
  }

  /// 检查是否已收藏
  Future<bool> isStarred(String origin, String link) async {
    try {
      return await _repository.isStarred(origin, link);
    } catch (e) {
      AppLogger.instance.error('[RssStarProvider] isStarred failed', e);
      return false;
    }
  }

  /// 选择分组
  void selectGroup(String? group) {
    _selectedGroup = group;
    _safeNotify();
  }

  /// 删除收藏
  Future<void> deleteStar(String origin, String link) async {
    try {
      await _repository.deleteRssStar(origin, link);
      await reloadStars();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[RssStarProvider] deleteStar failed',
        e,
        stackTrace,
      );
      rethrow;
    }
  }
}
