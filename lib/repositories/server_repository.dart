import 'package:legado_ios/models/server.dart';
import 'package:legado_ios/repositories/base_repository.dart';

/// 服务器仓储类
/// 管理服务器配置数据
class ServerRepository extends BaseRepository {
  static const String tableName = 'servers';

  /// Constructor
  ServerRepository({super.databaseService});

  // ===== 基础CRUD操作 =====

  /// 根据ID获取服务器
  Future<Server?> getServerById(int id) async {
    final maps = await query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Server.fromJson(_convertFromDb(maps.first));
  }

  /// 插入服务器
  Future<void> insertServer(Server server) async {
    await insert(tableName, _convertToDb(server.toJson()));
  }

  /// 更新服务器
  Future<int> updateServer(Server server) async {
    return await update(
      tableName,
      _convertToDb(server.toJson()),
      where: 'id = ?',
      whereArgs: [server.id],
    );
  }

  /// 插入或更新服务器
  Future<void> insertOrUpdateServer(Server server) async {
    final exists = await getServerById(server.id);
    if (exists != null) {
      await updateServer(server);
    } else {
      await insertServer(server);
    }
  }

  /// 删除服务器
  Future<int> deleteServer(int id) async {
    return await delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  // ===== 查询操作 =====

  /// 获取所有服务器
  Future<List<Server>> getAllServers() async {
    final maps = await query(tableName, orderBy: 'name ASC');
    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取启用的服务器
  Future<List<Server>> getEnabledServers() async {
    final maps = await query(
      tableName,
      where: 'enabled = ?',
      whereArgs: [1],
      orderBy: 'name ASC',
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  /// 按名称搜索服务器
  Future<List<Server>> searchServers(String query) async {
    final maps = await this.query(
      tableName,
      where: 'name LIKE ? OR host LIKE ?',
      whereArgs: ['%$query%', '%$query%'],
      orderBy: 'name ASC',
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  /// 按名称获取服务器
  Future<Server?> getServerByName(String name) async {
    final maps = await query(
      tableName,
      where: 'name = ?',
      whereArgs: [name],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return Server.fromJson(_convertFromDb(maps.first));
  }

  /// 按主机地址获取服务器
  Future<List<Server>> getServersByHost(String host) async {
    final maps = await query(
      tableName,
      where: 'host = ?',
      whereArgs: [host],
      orderBy: 'port ASC',
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  // ===== 启用/禁用操作 =====

  /// 启用服务器
  Future<int> enableServer(int id) async {
    return await update(
      tableName,
      {'enabled': 1},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 禁用服务器
  Future<int> disableServer(int id) async {
    return await update(
      tableName,
      {'enabled': 0},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 切换启用状态
  Future<bool> toggleServerEnabled(int id) async {
    final server = await getServerById(id);
    if (server == null) return false;

    final newEnabled = !server.enabled;
    await update(
      tableName,
      {'enabled': newEnabled ? 1 : 0},
      where: 'id = ?',
      whereArgs: [id],
    );

    return newEnabled;
  }

  // ===== 连接时间操作 =====

  /// 更新最后连接时间
  Future<int> updateLastConnectTime(int id) async {
    return await update(
      tableName,
      {'last_connect_time': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  /// 获取最近连接的服务器
  Future<List<Server>> getRecentlyConnectedServers({int limit = 10}) async {
    final maps = await query(
      tableName,
      where: 'last_connect_time > ?',
      whereArgs: [0],
      orderBy: 'last_connect_time DESC',
      limit: limit,
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  // ===== 统计操作 =====

  /// 获取服务器总数
  Future<int> getServerCount() async {
    return await count(tableName);
  }

  /// 获取启用的服务器数量
  Future<int> getEnabledServerCount() async {
    return await count(tableName, where: 'enabled = ?', whereArgs: [1]);
  }

  /// 获取使用HTTPS的服务器数量
  Future<int> getHttpsServerCount() async {
    return await count(tableName, where: 'enable_https = ?', whereArgs: [1]);
  }

  /// 获取服务器统计信息
  Future<Map<String, dynamic>> getServerStatistics() async {
    final totalCount = await getServerCount();
    final enabledCount = await getEnabledServerCount();
    final httpsCount = await getHttpsServerCount();

    return {
      'total_count': totalCount,
      'enabled_count': enabledCount,
      'disabled_count': totalCount - enabledCount,
      'https_count': httpsCount,
      'http_count': totalCount - httpsCount,
    };
  }

  // ===== 批量操作 =====

  /// 批量插入服务器
  Future<void> insertServers(List<Server> servers) async {
    await insertBatch(
      tableName,
      servers.map((server) => _convertToDb(server.toJson())).toList(),
    );
  }

  /// 批量删除服务器
  Future<int> deleteServers(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final placeholders = List.filled(ids.length, '?').join(',');
    return await delete(
      tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 批量启用服务器
  Future<void> enableServers(List<int> ids) async {
    for (final id in ids) {
      await enableServer(id);
    }
  }

  /// 批量禁用服务器
  Future<void> disableServers(List<int> ids) async {
    for (final id in ids) {
      await disableServer(id);
    }
  }

  /// 清空所有服务器
  Future<int> clearAllServers() async {
    return await truncate(tableName);
  }

  // ===== 排序操作 =====

  /// 按名称排序获取服务器
  Future<List<Server>> getServersSortedByName({bool ascending = true}) async {
    final maps = await query(
      tableName,
      orderBy: 'name ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  /// 按最后连接时间排序获取服务器
  Future<List<Server>> getServersSortedByConnectTime({
    bool ascending = false,
  }) async {
    final maps = await query(
      tableName,
      orderBy: 'last_connect_time ${ascending ? 'ASC' : 'DESC'}',
    );

    return maps.map((map) => Server.fromJson(_convertFromDb(map))).toList();
  }

  // ===== 验证操作 =====

  /// 检查名称是否已存在
  Future<bool> isNameExists(String name, {int? excludeId}) async {
    final where = excludeId != null ? 'name = ? AND id != ?' : 'name = ?';
    final whereArgs = excludeId != null ? [name, excludeId] : [name];

    return await exists(tableName, where: where, whereArgs: whereArgs);
  }

  /// 检查主机和端口组合是否已存在
  Future<bool> isHostPortExists(String host, int port, {int? excludeId}) async {
    final where = excludeId != null
        ? 'host = ? AND port = ? AND id != ?'
        : 'host = ? AND port = ?';
    final whereArgs = excludeId != null
        ? [host, port, excludeId]
        : [host, port];

    return await exists(tableName, where: where, whereArgs: whereArgs);
  }

  // ===== 导出导入 =====

  /// 导出服务器为JSON
  Future<List<Map<String, dynamic>>> exportServers() async {
    final servers = await getAllServers();
    return servers.map((server) => server.toJson()).toList();
  }

  /// 从JSON导入服务器
  Future<void> importServers(
    List<Map<String, dynamic>> serversJson, {
    bool replace = false,
  }) async {
    if (replace) {
      await clearAllServers();
    }

    final servers = serversJson.map((json) => Server.fromJson(json)).toList();
    await insertServers(servers);
  }

  // ===== 数据转换方法 =====

  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'name': dbMap['name'] ?? '',
      'host': dbMap['host'] ?? '',
      'port': dbMap['port'] ?? 8080,
      'enable_https': (dbMap['enable_https'] ?? 0) == 1,
      'username': dbMap['username'],
      'password': dbMap['password'],
      'enabled': (dbMap['enabled'] ?? 1) == 1,
      'last_connect_time': dbMap['last_connect_time'] ?? 0,
    };
  }

  Map<String, dynamic> _convertToDb(Map<String, dynamic> serverMap) {
    return {
      'id': serverMap['id'],
      'name': serverMap['name'] ?? '',
      'host': serverMap['host'] ?? '',
      'port': serverMap['port'] ?? 8080,
      'enable_https': (serverMap['enable_https'] ?? false) ? 1 : 0,
      'username': serverMap['username'],
      'password': serverMap['password'],
      'enabled': (serverMap['enabled'] ?? true) ? 1 : 0,
      'last_connect_time': serverMap['last_connect_time'] ?? 0,
    };
  }
}
