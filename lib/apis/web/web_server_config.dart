import 'package:shared_preferences/shared_preferences.dart';

/// HTTP and WebSocket share a local-only default. LAN access requires opt-in.
class WebServerConfig {
  static const String _keyEnabled = 'web_server_enabled';
  static const String _keyPort = 'web_server_port';
  static const String _keyAllowRemoteAccess = 'web_server_allow_remote_access';
  static const String _keyAutoStart = 'web_server_auto_start';
  static const String _keyUploadEnabled = 'web_server_upload_enabled';
  static const String _keyMaxUploadSize = 'web_server_max_upload_size';

  // 默认值
  static const int defaultPort = 1122;
  static const bool defaultEnabled = false;
  static const bool defaultAllowRemoteAccess = false;
  static const bool defaultAutoStart = false;
  static const bool defaultUploadEnabled = false;
  static const int defaultMaxUploadSize = 100; // MB

  late SharedPreferences _prefs;
  bool _initialized = false;

  /// 初始化配置
  Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    _initialized = true;
  }

  /// 确保已初始化
  void _ensureInitialized() {
    if (!_initialized) {
      throw StateError(
        'WebServerConfig not initialized. Call initialize() first.',
      );
    }
  }

  /// Web 服务启用状态
  bool get enabled {
    _ensureInitialized();
    return _prefs.getBool(_keyEnabled) ?? defaultEnabled;
  }

  set enabled(bool value) {
    _ensureInitialized();
    _prefs.setBool(_keyEnabled, value);
  }

  /// Web 服务端口
  int get port {
    _ensureInitialized();
    final savedPort = _prefs.getInt(_keyPort) ?? defaultPort;
    // 验证端口范围
    if (savedPort < 1024 || savedPort > 65535) {
      return defaultPort;
    }
    return savedPort;
  }

  set port(int value) {
    _ensureInitialized();
    if (value < 1024 || value > 65535) {
      throw ArgumentError('端口必须在 1024-65535 范围内');
    }
    _prefs.setInt(_keyPort, value);
  }

  /// 允许远程访问（绑定到所有网络接口）
  bool get allowRemoteAccess {
    _ensureInitialized();
    return _prefs.getBool(_keyAllowRemoteAccess) ?? defaultAllowRemoteAccess;
  }

  Future<void> setAllowRemoteAccess(bool value) async {
    _ensureInitialized();
    if (!await _prefs.setBool(_keyAllowRemoteAccess, value)) {
      throw StateError('Could not save LAN access preference');
    }
  }

  Future<void> reload() async {
    _ensureInitialized();
    await _prefs.reload();
  }

  /// 应用启动时自动启动服务
  bool get autoStart {
    _ensureInitialized();
    return _prefs.getBool(_keyAutoStart) ?? defaultAutoStart;
  }

  set autoStart(bool value) {
    _ensureInitialized();
    _prefs.setBool(_keyAutoStart, value);
  }

  /// 启用文件上传功能
  bool get uploadEnabled {
    _ensureInitialized();
    return _prefs.getBool(_keyUploadEnabled) ?? defaultUploadEnabled;
  }

  set uploadEnabled(bool value) {
    _ensureInitialized();
    _prefs.setBool(_keyUploadEnabled, value);
  }

  /// 最大上传文件大小（MB）
  int get maxUploadSize {
    _ensureInitialized();
    return _prefs.getInt(_keyMaxUploadSize) ?? defaultMaxUploadSize;
  }

  set maxUploadSize(int value) {
    _ensureInitialized();
    if (value < 1 || value > 1000) {
      throw ArgumentError('最大上传大小必须在 1-1000 MB 范围内');
    }
    _prefs.setInt(_keyMaxUploadSize, value);
  }

  /// 获取所有配置
  Map<String, dynamic> toJson() {
    _ensureInitialized();
    return {
      'enabled': enabled,
      'port': port,
      'allowRemoteAccess': allowRemoteAccess,
      'autoStart': autoStart,
      'uploadEnabled': uploadEnabled,
      'maxUploadSize': maxUploadSize,
    };
  }

  /// 从 Map 更新配置
  Future<void> fromJson(Map<String, dynamic> json) async {
    _ensureInitialized();

    if (json.containsKey('enabled')) {
      enabled = json['enabled'] as bool;
    }

    if (json.containsKey('port')) {
      port = json['port'] as int;
    }

    if (json.containsKey('allowRemoteAccess')) {
      await setAllowRemoteAccess(json['allowRemoteAccess'] as bool);
    }

    if (json.containsKey('autoStart')) {
      autoStart = json['autoStart'] as bool;
    }

    if (json.containsKey('uploadEnabled')) {
      uploadEnabled = json['uploadEnabled'] as bool;
    }

    if (json.containsKey('maxUploadSize')) {
      maxUploadSize = json['maxUploadSize'] as int;
    }
  }

  /// 重置为默认值
  Future<void> resetToDefaults() async {
    _ensureInitialized();

    await _prefs.remove(_keyEnabled);
    await _prefs.remove(_keyPort);
    await _prefs.remove(_keyAllowRemoteAccess);
    await _prefs.remove(_keyAutoStart);
    await _prefs.remove(_keyUploadEnabled);
    await _prefs.remove(_keyMaxUploadSize);
  }

  /// 验证配置
  List<String> validate() {
    _ensureInitialized();
    final errors = <String>[];

    if (port < 1024 || port > 65535) {
      errors.add('端口必须在 1024-65535 范围内');
    }

    if (maxUploadSize < 1 || maxUploadSize > 1000) {
      errors.add('最大上传文件大小必须在 1-1000 MB 范围内');
    }

    return errors;
  }

  /// 导出配置用于备份
  Map<String, dynamic> exportConfig() {
    _ensureInitialized();
    final config = toJson();
    config['exported_at'] = DateTime.now().toIso8601String();
    config['version'] = '1.0';
    return config;
  }

  /// 从备份导入配置
  Future<void> importConfig(Map<String, dynamic> config) async {
    _ensureInitialized();

    // 验证版本（如果存在）
    final version = config['version'] as String?;
    if (version != null && version != '1.0') {
      throw ArgumentError('不支持的配置版本: $version');
    }

    // 导入设置（排除元数据）
    final importData = Map<String, dynamic>.from(config);
    importData.remove('exported_at');
    importData.remove('allowRemoteAccess');
    importData.remove('uploadEnabled');
    importData.remove('version');

    await fromJson(importData);
  }
}
