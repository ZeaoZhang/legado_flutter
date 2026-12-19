import 'package:flutter/foundation.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/repositories/book_group_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// 书籍分组状态管理类
///
/// 负责管理分组列表状态和提供分组操作，包括：
/// - 分组列表加载和刷新
/// - 分组的增删改查
/// - 分组排序
/// - 书籍数量统计
class BookGroupProvider extends ChangeNotifier {
  final BookGroupRepository _repository;

  BookGroupProvider({required DatabaseService databaseService})
    : _repository = BookGroupRepository(databaseService: databaseService);

  // 状态数据
  List<BookGroup> _groups = [];
  Map<int, int> _bookCounts = {}; // 分组ID -> 书籍数量
  bool _isLoading = false;
  String? _error;

  // Getters
  List<BookGroup> get groups => _groups;
  Map<int, int> get bookCounts => _bookCounts;
  bool get isLoading => _isLoading;
  String? get error => _error;

  /// 加载所有分组
  ///
  /// 包括自定义分组和智能分组
  Future<void> loadGroups() async {
    _setLoading(true);
    try {
      // 获取自定义分组
      _groups = await _repository.getAllGroups();

      // 加载每个分组的书籍数量
      await loadBookCounts();

      _error = null;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('加载分组失败: $e');
    } finally {
      _setLoading(false);
    }
  }

  /// 加载分组书籍数量
  Future<void> loadBookCounts() async {
    try {
      // 加载自定义分组的书籍数量
      _bookCounts = await _repository.getAllGroupsWithBookCount();

      // 加载智能分组的书籍数量
      _bookCounts[BookGroup.idAll] = await _repository.getGroupBookCount(
        BookGroup.idAll,
      );
      _bookCounts[BookGroup.idLocal] = await _repository.getGroupBookCount(
        BookGroup.idLocal,
      );
      _bookCounts[BookGroup.idAudio] = await _repository.getGroupBookCount(
        BookGroup.idAudio,
      );
      _bookCounts[BookGroup.idNetNone] = await _repository.getGroupBookCount(
        BookGroup.idNetNone,
      );
      _bookCounts[BookGroup.idLocalNone] = await _repository.getGroupBookCount(
        BookGroup.idLocalNone,
      );

      notifyListeners();
    } catch (e) {
      AppLogger.instance.debug('加载分组书籍数量失败: $e');
    }
  }

  /// 获取显示的分组（包括智能分组）
  List<BookGroup> getVisibleGroups() {
    return _groups.where((group) => group.show).toList();
  }

  /// 获取智能分组列表
  ///
  /// 返回固定的智能分组（全部、本地、音频等）
  List<BookGroup> getSmartGroups() {
    return [
      const BookGroup(groupId: BookGroup.idAll, groupName: '全部'),
      const BookGroup(groupId: BookGroup.idLocal, groupName: '本地'),
      const BookGroup(groupId: BookGroup.idAudio, groupName: '音频'),
      const BookGroup(groupId: BookGroup.idNetNone, groupName: '网络未分组'),
      const BookGroup(groupId: BookGroup.idLocalNone, groupName: '本地未分组'),
    ];
  }

  /// 获取所有分组（包括智能分组和自定义分组）
  List<BookGroup> getAllGroupsWithSmart() {
    return [...getSmartGroups(), ..._groups];
  }

  /// 根据ID获取分组
  ///
  /// [groupId] 分组ID
  Future<BookGroup?> getGroupById(int groupId) async {
    // 先检查是否是智能分组
    final smartGroups = getSmartGroups();
    final smartGroup = smartGroups.firstWhere(
      (g) => g.groupId == groupId,
      orElse: () {
        // 如果不是智能分组，从自定义分组中查找
        return _groups.firstWhere(
          (g) => g.groupId == groupId,
          orElse: () => const BookGroup(groupId: 0, groupName: ''),
        );
      },
    );

    if (smartGroup.groupId != 0) {
      return smartGroup;
    }

    // 从数据库查询
    return await _repository.getGroupById(groupId);
  }

  /// 添加分组
  ///
  /// [groupName] 分组名称
  /// [cover] 封面URL（可选）
  /// [enableRefresh] 是否启用刷新
  /// [bookSort] 书籍排序方式
  Future<bool> addGroup({
    required String groupName,
    String? cover,
    bool enableRefresh = true,
    int bookSort = -1,
  }) async {
    try {
      // 检查分组名称是否已存在
      final exists = await _repository.groupNameExists(groupName);
      if (exists) {
        _error = '分组名称已存在';
        notifyListeners();
        return false;
      }

      // 生成新的分组ID
      final maxGroupId = await _repository.getMaxGroupId();
      final newGroupId = maxGroupId + 1;

      // 获取最大排序值
      final maxOrder = await _repository.getMaxOrder();

      // 创建新分组
      final newGroup = BookGroup(
        groupId: newGroupId,
        groupName: groupName,
        cover: cover,
        order: maxOrder + 1,
        enableRefresh: enableRefresh,
        show: true,
        bookSort: bookSort,
      );

      await _repository.insertGroup(newGroup);
      _groups.add(newGroup);
      _bookCounts[newGroupId] = 0;

      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('添加分组失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 更新分组
  ///
  /// [group] 分组对象
  Future<bool> updateGroup(BookGroup group) async {
    try {
      // 检查分组名称是否与其他分组重复
      final exists = await _repository.groupNameExists(
        group.groupName,
        excludeGroupId: group.groupId,
      );
      if (exists) {
        _error = '分组名称已存在';
        notifyListeners();
        return false;
      }

      await _repository.updateGroup(group);

      // 更新本地列表
      final index = _groups.indexWhere((g) => g.groupId == group.groupId);
      if (index != -1) {
        _groups[index] = group;
      }

      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新分组失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 删除分组
  ///
  /// [groupId] 分组ID
  Future<bool> deleteGroup(int groupId) async {
    try {
      await _repository.deleteGroup(groupId);

      // 更新本地列表
      _groups.removeWhere((g) => g.groupId == groupId);
      _bookCounts.remove(groupId);

      _error = null;
      notifyListeners();
      return true;
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('删除分组失败: $e');
      notifyListeners();
      return false;
    }
  }

  /// 切换分组显示状态
  ///
  /// [groupId] 分组ID
  /// [show] 是否显示
  Future<void> toggleGroupShow(int groupId, bool show) async {
    try {
      final group = _groups.firstWhere((g) => g.groupId == groupId);
      final updatedGroup = group.copyWith(show: show);
      await updateGroup(updatedGroup);
    } catch (e) {
      AppLogger.instance.debug('切换分组显示状态失败: $e');
    }
  }

  /// 更新分组排序
  ///
  /// [groups] 排序后的分组列表
  Future<void> updateGroupsOrder(List<BookGroup> groups) async {
    try {
      // 更新order值
      for (int i = 0; i < groups.length; i++) {
        groups[i] = groups[i].copyWith(order: i + 1);
      }

      await _repository.updateGroups(groups);
      _groups = groups;

      notifyListeners();
    } catch (e) {
      _error = e.toString();
      AppLogger.instance.debug('更新分组排序失败: $e');
      notifyListeners();
    }
  }

  /// 获取分组书籍数量
  ///
  /// [groupId] 分组ID
  int getGroupBookCount(int groupId) {
    return _bookCounts[groupId] ?? 0;
  }

  /// 获取分组数量
  int get groupCount => _groups.length;

  /// 检查是否可以添加分组（最多64个）
  bool get canAddGroup => _groups.length < 64;

  /// 清除错误
  void clearError() {
    _error = null;
    notifyListeners();
  }

  /// 设置加载状态
  void _setLoading(bool loading) {
    _isLoading = loading;
    notifyListeners();
  }
}
