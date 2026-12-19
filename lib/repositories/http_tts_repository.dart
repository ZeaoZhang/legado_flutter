import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/repositories/base_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';

/// HTTP TTS 仓储
/// 管理 HTTP TTS 配置的数据持久化
class HttpTTSRepository extends BaseRepository {
  static HttpTTSRepository? _instance;

  static HttpTTSRepository get instance {
    _instance ??= HttpTTSRepository._();
    return _instance!;
  }

  HttpTTSRepository._({DatabaseService? databaseService})
    : super(databaseService: databaseService ?? DatabaseService.instance);

  static const String tableName = 'http_tts';

  /// 获取所有 HTTP TTS 配置
  Future<List<HttpTTS>> getAllConfigs({String? orderBy}) async {
    final maps = await query(tableName, orderBy: orderBy ?? 'id ASC');
    return maps.map((map) => HttpTTS.fromJson(_convertFromDb(map))).toList();
  }

  /// 获取启用的 HTTP TTS 配置
  /// 注意：数据库表中没有 enabled 字段，默认返回所有配置
  Future<List<HttpTTS>> getEnabledConfigs({String? orderBy}) async {
    return getAllConfigs(orderBy: orderBy);
  }

  /// 根据 ID 获取 HTTP TTS 配置
  Future<HttpTTS?> getConfigById(int id) async {
    final maps = await query(
      tableName,
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );

    if (maps.isEmpty) return null;
    return HttpTTS.fromJson(_convertFromDb(maps.first));
  }

  /// 搜索 HTTP TTS 配置
  Future<List<HttpTTS>> searchConfigs(String keyword, {String? orderBy}) async {
    final maps = await query(
      tableName,
      where: 'name LIKE ? OR url LIKE ?',
      whereArgs: ['%$keyword%', '%$keyword%'],
      orderBy: orderBy ?? 'id ASC',
    );
    return maps.map((map) => HttpTTS.fromJson(_convertFromDb(map))).toList();
  }

  /// 插入或更新 HTTP TTS 配置
  Future<void> insertOrUpdate(HttpTTS config) async {
    await insert(tableName, _convertToDb(config.toJson()));
  }

  /// 批量插入或更新 HTTP TTS 配置
  Future<void> insertOrUpdateBatch(List<HttpTTS> configs) async {
    await insertBatch(
      tableName,
      configs.map((config) => _convertToDb(config.toJson())).toList(),
    );
  }

  /// 更新 HTTP TTS 配置
  Future<int> updateConfig(HttpTTS config) async {
    return await update(
      tableName,
      _convertToDb(config.toJson()),
      where: 'id = ?',
      whereArgs: [config.id],
    );
  }

  /// 删除 HTTP TTS 配置
  Future<int> deleteConfig(int id) async {
    return await delete(tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// 批量删除 HTTP TTS 配置
  Future<int> deleteConfigs(List<int> ids) async {
    if (ids.isEmpty) return 0;

    final placeholders = List.filled(ids.length, '?').join(',');
    return await delete(
      tableName,
      where: 'id IN ($placeholders)',
      whereArgs: ids,
    );
  }

  /// 清空所有 HTTP TTS 配置
  Future<int> deleteAllConfigs() async {
    return await truncate(tableName);
  }

  /// 检查 HTTP TTS 配置是否存在
  Future<bool> configExists(int id) async {
    return await exists(tableName, where: 'id = ?', whereArgs: [id]);
  }

  /// 获取 HTTP TTS 配置数量
  Future<int> getConfigCount() async {
    return await count(tableName);
  }

  /// 获取启用的 HTTP TTS 配置数量
  /// 注意：数据库表中没有 enabled 字段，返回总数
  Future<int> getEnabledConfigCount() async {
    return await getConfigCount();
  }

  /// 获取 HTTP TTS 配置统计信息
  Future<Map<String, int>> getConfigStatistics() async {
    final total = await getConfigCount();

    final hasLoginCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE login_url IS NOT NULL AND login_url != ''
    ''');

    final hasCookieJarCountResult = await rawQuery('''
      SELECT COUNT(*) as count
      FROM $tableName
      WHERE enabled_cookie_jar = 1
    ''');

    return {
      'total': total,
      'has_login': (hasLoginCountResult.first['count'] as int?) ?? 0,
      'has_cookie_jar': (hasCookieJarCountResult.first['count'] as int?) ?? 0,
    };
  }

  /// 从数据库格式转换
  Map<String, dynamic> _convertFromDb(Map<String, dynamic> dbMap) {
    return {
      'id': dbMap['id'],
      'name': dbMap['name'] ?? '',
      'url': dbMap['url'] ?? '',
      'content_type': dbMap['content_type'],
      'concurrent_rate': dbMap['concurrent_rate'] ?? '0',
      'login_url': dbMap['login_url'],
      'login_ui': dbMap['login_ui'],
      'header': dbMap['header'],
      'js_lib': dbMap['js_lib'],
      'enabled_cookie_jar': (dbMap['enabled_cookie_jar'] ?? 0) == 1,
      'login_check_js': dbMap['login_check_js'],
      // 注意：数据库表中没有 enabled 字段，默认为 true
      'enabled': true,
      'last_update_time': dbMap['last_update_time'] ?? 0,
    };
  }

  /// 转换为数据库格式
  Map<String, dynamic> _convertToDb(Map<String, dynamic> configMap) {
    // 如果没有 id，生成新的时间戳 id
    final id = configMap['id'] ?? DateTime.now().millisecondsSinceEpoch;

    return {
      'id': id,
      'name': configMap['name'] ?? '',
      'url': configMap['url'] ?? '',
      'content_type': configMap['content_type'] ?? configMap['contentType'],
      'concurrent_rate':
          configMap['concurrent_rate'] ?? configMap['concurrentRate'] ?? '0',
      'login_url': configMap['login_url'] ?? configMap['loginUrl'],
      'login_ui': configMap['login_ui'] ?? configMap['loginUi'],
      'header': configMap['header'],
      'js_lib': configMap['js_lib'] ?? configMap['jsLib'],
      'enabled_cookie_jar':
          (configMap['enabled_cookie_jar'] == true ||
              configMap['enabledCookieJar'] == true)
          ? 1
          : 0,
      'login_check_js':
          configMap['login_check_js'] ?? configMap['loginCheckJs'],
      // 注意：数据库表中没有 enabled 字段，不保存
      'last_update_time':
          configMap['last_update_time'] ??
          configMap['lastUpdateTime'] ??
          DateTime.now().millisecondsSinceEpoch,
    };
  }
}
