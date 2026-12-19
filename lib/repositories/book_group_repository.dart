import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 书籍分组仓储类
///
/// 提供书籍分组的数据访问和操作功能，包括：
/// - 分组的增删改查
/// - 分组书籍数量统计
/// - 智能分组支持（本地、网络、音频等）
class BookGroupRepository extends BaseRepository {
  static const String tableName = 'book_groups';
  static const String bookTableName = 'books';

  /// Constructor
  BookGroupRepository({super.databaseService});

  /// 获取所有分组
  ///
  /// [orderBy] 排序方式，默认按order_num升序
  Future<List<BookGroup>> getAllGroups({String? orderBy}) async {
    final maps = await query(tableName, orderBy: orderBy ?? 'order_num ASC');
    return maps
        .map((map) => BookGroup.fromJson(_convertGroupFromDb(map)))
        .toList();
  }

  /// 获取显示的分组（show=true）
  ///
  /// [orderBy] 排序方式，默认按order_num升序
  Future<List<BookGroup>> getVisibleGroups({String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'show = ?',
      whereArgs: [1],
      orderBy: orderBy ?? 'order_num ASC',
    );
    return maps
        .map((map) => BookGroup.fromJson(_convertGroupFromDb(map)))
        .toList();
  }

  /// 根据ID获取分组
  ///
  /// [groupId] 分组ID
  /// 返回分组对象，如果不存在则返回null
  Future<BookGroup?> getGroupById(int groupId) async {
    final maps = await query(
      tableName,
      where: 'group_id = ?',
      whereArgs: [groupId],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return BookGroup.fromJson(_convertGroupFromDb(maps.first));
  }

  /// 插入分组
  ///
  /// [group] 分组对象
  Future<int> insertGroup(BookGroup group) async {
    return await insert(tableName, _convertGroupToDb(group.toJson()));
  }

  /// 更新分组
  ///
  /// [group] 分组对象
  Future<int> updateGroup(BookGroup group) async {
    return await update(
      tableName,
      _convertGroupToDb(group.toJson()),
      where: 'group_id = ?',
      whereArgs: [group.groupId],
    );
  }

  /// 批量更新分组（用于拖拽排序）
  ///
  /// [groups] 分组列表
  Future<void> updateGroups(List<BookGroup> groups) async {
    await updateBatch(
      tableName,
      groups.map((group) => _convertGroupToDb(group.toJson())).toList(),
      'group_id',
    );
  }

  /// 删除分组
  ///
  /// [groupId] 分组ID
  /// 删除分组时会将该分组下的书籍设置为未分组状态（group_id=0）
  Future<int> deleteGroup(int groupId) async {
    // 同时更新该分组下的书籍为未分组状态
    await update(
      bookTableName,
      {'group_id': 0},
      where: 'group_id = ?',
      whereArgs: [groupId],
    );

    return await delete(tableName, where: 'group_id = ?', whereArgs: [groupId]);
  }

  /// 获取分组数量
  Future<int> getGroupCount() async {
    return await count(tableName);
  }

  /// 获取最大的group_id
  ///
  /// 用于生成新分组ID
  Future<int> getMaxGroupId() async {
    final result = await rawQuery(
      'SELECT MAX(group_id) as max_id FROM $tableName',
    );

    if (result.isEmpty || result.first['max_id'] == null) {
      return 0;
    }
    return result.first['max_id'] as int;
  }

  /// 获取最大的order值
  ///
  /// 用于新分组的排序
  Future<int> getMaxOrder() async {
    final result = await rawQuery(
      'SELECT MAX(order_num) as max_order FROM $tableName',
    );

    if (result.isEmpty || result.first['max_order'] == null) {
      return 0;
    }
    return result.first['max_order'] as int;
  }

  /// 获取分组中的书籍数量
  ///
  /// [groupId] 分组ID
  /// 如果是智能分组，则根据条件查询
  Future<int> getGroupBookCount(int groupId) async {
    switch (groupId) {
      case BookGroup.idAll:
        // 全部书籍
        return await count(bookTableName);

      case BookGroup.idLocal:
        // 本地书籍
        return await count(
          bookTableName,
          where: 'origin = ?',
          whereArgs: ['local'],
        );

      case BookGroup.idAudio:
        // 音频书籍
        return await count(
          bookTableName,
          where: 'type = ?',
          whereArgs: [1], // type=1表示音频书籍
        );

      case BookGroup.idNetNone:
        // 未分组的网络书籍
        return await count(
          bookTableName,
          where: 'group_id = 0 AND origin != ?',
          whereArgs: ['local'],
        );

      case BookGroup.idLocalNone:
        // 未分组的本地书籍
        return await count(
          bookTableName,
          where: 'group_id = 0 AND origin = ?',
          whereArgs: ['local'],
        );

      case BookGroup.idError:
        // 更新失败的书籍（这里简化处理，可以后续扩展）
        return 0;

      default:
        // 自定义分组
        return await count(
          bookTableName,
          where: 'group_id = ?',
          whereArgs: [groupId],
        );
    }
  }

  /// 获取所有分组及其书籍数量
  ///
  /// 返回Map，key为分组ID，value为书籍数量
  Future<Map<int, int>> getAllGroupsWithBookCount() async {
    final groups = await getAllGroups();
    final Map<int, int> result = {};

    for (var group in groups) {
      result[group.groupId] = await getGroupBookCount(group.groupId);
    }

    return result;
  }

  /// 检查分组名称是否已存在
  ///
  /// [groupName] 分组名称
  /// [excludeGroupId] 要排除的分组ID（用于编辑时检查）
  Future<bool> groupNameExists(String groupName, {int? excludeGroupId}) async {
    String whereClause = 'group_name = ?';
    List<dynamic> whereArgs = [groupName];

    if (excludeGroupId != null) {
      whereClause += ' AND group_id != ?';
      whereArgs.add(excludeGroupId);
    }

    final count = await this.count(
      tableName,
      where: whereClause,
      whereArgs: whereArgs,
    );

    return count > 0;
  }

  // ===== 数据转换方法 =====

  /// 从数据库格式转换为模型格式
  Map<String, dynamic> _convertGroupFromDb(Map<String, dynamic> dbMap) {
    return {
      'group_id': dbMap['group_id'],
      'group_name': dbMap['group_name'],
      'cover': dbMap['cover'],
      'order': dbMap['order_num'],
      'enable_refresh': dbMap['enable_refresh'] == 1,
      'show': dbMap['show'] == 1,
      'book_sort': dbMap['book_sort'],
    };
  }

  /// 从模型格式转换为数据库格式
  Map<String, dynamic> _convertGroupToDb(Map<String, dynamic> groupMap) {
    return {
      'group_id': groupMap['group_id'],
      'group_name': groupMap['group_name'] ?? '',
      'cover': groupMap['cover'],
      'order_num': groupMap['order'] ?? 0,
      'enable_refresh': (groupMap['enable_refresh'] == true) ? 1 : 0,
      'show': (groupMap['show'] == true) ? 1 : 0,
      'book_sort': groupMap['book_sort'] ?? -1,
    };
  }
}
