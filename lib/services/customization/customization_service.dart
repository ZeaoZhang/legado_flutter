import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/customization_config.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CustomizationService extends ChangeNotifier {
  static CustomizationService? _instance;
  static CustomizationService get instance =>
      _instance ??= CustomizationService._();

  CustomizationService._();

  // SharedPreferences 存储键
  static const String _keyCssConfigs = 'customization_css_configs';
  static const String _keyJsPlugins = 'customization_js_plugins';
  static const String _keyExtensions = 'customization_extensions';

  List<CustomCssConfig> _cssConfigs = [];
  List<JavaScriptPluginConfig> _jsPlugins = [];
  List<ExtensionConfig> _extensions = [];
  bool _isInitialized = false;

  List<CustomCssConfig> get cssConfigs => List.unmodifiable(_cssConfigs);
  List<JavaScriptPluginConfig> get jsPlugins => List.unmodifiable(_jsPlugins);
  List<ExtensionConfig> get extensions => List.unmodifiable(_extensions);
  bool get isInitialized => _isInitialized;

  Future<void> initialize() async {
    if (_isInitialized) return;

    await _loadCssConfigs();
    await _loadJsPlugins();
    await _loadExtensions();

    _isInitialized = true;
    notifyListeners();
  }

  Future<void> _loadCssConfigs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_keyCssConfigs);
      if (jsonString != null && jsonString.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonString);
        _cssConfigs = list
            .map((e) => CustomCssConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      AppLogger.instance.debug('加载CSS配置完成: ${_cssConfigs.length}个');
    } catch (e) {
      AppLogger.instance.debug('加载CSS配置失败: $e');
      _cssConfigs = [];
    }
  }

  Future<void> _loadJsPlugins() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_keyJsPlugins);
      if (jsonString != null && jsonString.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonString);
        _jsPlugins = list
            .map(
              (e) => JavaScriptPluginConfig.fromJson(e as Map<String, dynamic>),
            )
            .toList();
      }
      AppLogger.instance.debug('加载JS插件完成: ${_jsPlugins.length}个');
    } catch (e) {
      AppLogger.instance.debug('加载JS插件失败: $e');
      _jsPlugins = [];
    }
  }

  Future<void> _loadExtensions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = prefs.getString(_keyExtensions);
      if (jsonString != null && jsonString.isNotEmpty) {
        final List<dynamic> list = jsonDecode(jsonString);
        _extensions = list
            .map((e) => ExtensionConfig.fromJson(e as Map<String, dynamic>))
            .toList();
      }
      AppLogger.instance.debug('加载扩展配置完成: ${_extensions.length}个');
    } catch (e) {
      AppLogger.instance.debug('加载扩展配置失败: $e');
      _extensions = [];
    }
  }

  Future<void> addCssConfig(CustomCssConfig config) async {
    final existingIndex = _cssConfigs.indexWhere(
      (c) => c.name == config.name && c.scope == config.scope,
    );
    if (existingIndex != -1) {
      _cssConfigs[existingIndex] = config;
    } else {
      _cssConfigs.add(config);
    }

    await _saveCssConfigs();
    notifyListeners();
  }

  Future<void> removeCssConfig(String name, String scope) async {
    _cssConfigs.removeWhere(
      (config) => config.name == name && config.scope == scope,
    );
    await _saveCssConfigs();
    notifyListeners();
  }

  Future<void> updateCssConfig(
    String oldName,
    String oldScope,
    CustomCssConfig newConfig,
  ) async {
    final index = _cssConfigs.indexWhere(
      (config) => config.name == oldName && config.scope == oldScope,
    );
    if (index != -1) {
      _cssConfigs[index] = newConfig;
      await _saveCssConfigs();
      notifyListeners();
    }
  }

  Future<void> _saveCssConfigs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = jsonEncode(
        _cssConfigs.map((c) => c.toJson()).toList(),
      );
      await prefs.setString(_keyCssConfigs, jsonString);
      AppLogger.instance.debug('保存CSS配置: ${_cssConfigs.length}个');
    } catch (e) {
      AppLogger.instance.debug('保存CSS配置失败: $e');
    }
  }

  Future<void> addJsPlugin(JavaScriptPluginConfig plugin) async {
    final existingIndex = _jsPlugins.indexWhere((p) => p.name == plugin.name);
    if (existingIndex != -1) {
      _jsPlugins[existingIndex] = plugin;
    } else {
      _jsPlugins.add(plugin);
    }

    await _saveJsPlugins();
    notifyListeners();
  }

  Future<void> removeJsPlugin(String name) async {
    _jsPlugins.removeWhere((plugin) => plugin.name == name);
    await _saveJsPlugins();
    notifyListeners();
  }

  Future<void> updateJsPlugin(
    String oldName,
    JavaScriptPluginConfig newPlugin,
  ) async {
    final index = _jsPlugins.indexWhere((plugin) => plugin.name == oldName);
    if (index != -1) {
      _jsPlugins[index] = newPlugin;
      await _saveJsPlugins();
      notifyListeners();
    }
  }

  Future<void> _saveJsPlugins() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = jsonEncode(_jsPlugins.map((p) => p.toJson()).toList());
      await prefs.setString(_keyJsPlugins, jsonString);
      AppLogger.instance.debug('保存JS插件: ${_jsPlugins.length}个');
    } catch (e) {
      AppLogger.instance.debug('保存JS插件失败: $e');
    }
  }

  Future<void> addExtension(ExtensionConfig extension) async {
    final existingIndex = _extensions.indexWhere((e) => e.id == extension.id);
    if (existingIndex != -1) {
      _extensions[existingIndex] = extension;
    } else {
      _extensions.add(extension);
    }

    await _saveExtensions();
    notifyListeners();
  }

  Future<void> removeExtension(String id) async {
    _extensions.removeWhere((extension) => extension.id == id);
    await _saveExtensions();
    notifyListeners();
  }

  Future<void> updateExtension(String id, ExtensionConfig newExtension) async {
    final index = _extensions.indexWhere((extension) => extension.id == id);
    if (index != -1) {
      _extensions[index] = newExtension;
      await _saveExtensions();
      notifyListeners();
    }
  }

  Future<void> _saveExtensions() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonString = jsonEncode(
        _extensions.map((e) => e.toJson()).toList(),
      );
      await prefs.setString(_keyExtensions, jsonString);
      AppLogger.instance.debug('保存扩展配置: ${_extensions.length}个');
    } catch (e) {
      AppLogger.instance.debug('保存扩展配置失败: $e');
    }
  }

  List<CustomCssConfig> getCssConfigsByScope(String scope) {
    return _cssConfigs
        .where((config) => config.scope == scope && config.enabled)
        .toList()
      ..sort((a, b) => b.priority.compareTo(a.priority));
  }

  String getCompiledCss(String scope) {
    final configs = getCssConfigsByScope(scope);
    final buffer = StringBuffer();

    for (final config in configs) {
      buffer.writeln('/* ${config.name} - ${config.description} */');
      buffer.writeln(config.content);
      buffer.writeln();
    }

    return buffer.toString();
  }

  List<JavaScriptPluginConfig> getEnabledJsPlugins() {
    return _jsPlugins.where((plugin) => plugin.enabled).toList();
  }

  List<ExtensionConfig> getEnabledExtensions() {
    return _extensions.where((extension) => extension.enabled).toList();
  }

  List<ExtensionConfig> getExtensionsByType(String type) {
    return _extensions
        .where((extension) => extension.type == type && extension.enabled)
        .toList();
  }

  Future<bool> installExtensionFromUrl(String url) async {
    try {
      AppLogger.instance.debug('从URL安装扩展: $url');
      final dio = Dio();
      final response = await dio.get<String>(
        url,
        options: Options(responseType: ResponseType.plain),
      );

      final jsonString = response.data;
      if (jsonString == null || jsonString.isEmpty) {
        throw const FormatException('扩展配置内容为空');
      }

      final extensionData = _parseExtensionJson(jsonString);
      final extension = ExtensionConfig.fromJson(
        extensionData,
      ).copyWith(sourceUrl: url);
      await addExtension(extension);
      AppLogger.instance.debug('扩展安装成功: ${extension.name} (${extension.id})');
      return true;
    } catch (e) {
      AppLogger.instance.debug('安装扩展失败: $e');
      return false;
    }
  }

  Future<bool> installExtensionFromFile(String filePath) async {
    try {
      AppLogger.instance.debug('从文件安装扩展: $filePath');
      final file = File(filePath);
      if (!await file.exists()) {
        throw FileSystemException('扩展文件不存在', filePath);
      }

      final jsonString = await file.readAsString();
      if (jsonString.isEmpty) {
        throw const FormatException('扩展配置内容为空');
      }

      final extensionData = _parseExtensionJson(jsonString);
      final extension = ExtensionConfig.fromJson(extensionData);
      await addExtension(extension);
      AppLogger.instance.debug('扩展安装成功: ${extension.name} (${extension.id})');
      return true;
    } catch (e) {
      AppLogger.instance.debug('安装扩展失败: $e');
      return false;
    }
  }

  Map<String, dynamic> _parseExtensionJson(String jsonString) {
    final dynamic decoded = jsonDecode(jsonString);
    if (decoded is Map<String, dynamic>) {
      return decoded;
    }
    if (decoded is Map) {
      return Map<String, dynamic>.from(decoded);
    }
    throw const FormatException('扩展配置必须是JSON对象');
  }

  Future<String> exportCssConfig(CustomCssConfig config) async {
    return config.toJson().toString();
  }

  Future<String> exportJsPlugin(JavaScriptPluginConfig plugin) async {
    return plugin.toJson().toString();
  }

  Future<String> exportExtension(ExtensionConfig extension) async {
    return extension.toJson().toString();
  }

  Future<String> exportAllConfigs() async {
    final data = {
      'cssConfigs': _cssConfigs.map((c) => c.toJson()).toList(),
      'jsPlugins': _jsPlugins.map((p) => p.toJson()).toList(),
      'extensions': _extensions.map((e) => e.toJson()).toList(),
      'exportDate': DateTime.now().toIso8601String(),
      'version': '1.0.0',
    };

    return jsonEncode(data);
  }

  Future<bool> importFromJson(String jsonString) async {
    try {
      final data = jsonDecode(jsonString) as Map<String, dynamic>;

      // 导入CSS配置
      if (data['cssConfigs'] != null) {
        final cssConfigsList = data['cssConfigs'] as List<dynamic>;
        for (final item in cssConfigsList) {
          final config = CustomCssConfig.fromJson(item as Map<String, dynamic>);
          await addCssConfig(config);
        }
      }

      // 导入JS插件
      if (data['jsPlugins'] != null) {
        final jsPluginsList = data['jsPlugins'] as List<dynamic>;
        for (final item in jsPluginsList) {
          final plugin = JavaScriptPluginConfig.fromJson(
            item as Map<String, dynamic>,
          );
          await addJsPlugin(plugin);
        }
      }

      // 导入扩展
      if (data['extensions'] != null) {
        final extensionsList = data['extensions'] as List<dynamic>;
        for (final item in extensionsList) {
          final extension = ExtensionConfig.fromJson(
            item as Map<String, dynamic>,
          );
          await addExtension(extension);
        }
      }

      AppLogger.instance.debug('导入配置成功');
      return true;
    } catch (e) {
      AppLogger.instance.debug('导入配置失败: $e');
      return false;
    }
  }

  Future<void> resetAllConfigs() async {
    _cssConfigs.clear();
    _jsPlugins.clear();
    _extensions.clear();

    await _saveCssConfigs();
    await _saveJsPlugins();
    await _saveExtensions();

    notifyListeners();
  }

  bool validateCssConfig(CustomCssConfig config) {
    if (config.name.trim().isEmpty) return false;
    if (config.content.trim().isEmpty) return false;
    if (![
      'global',
      'reading',
      'bookshelf',
      'search',
      'settings',
    ].contains(config.scope)) {
      return false;
    }
    return true;
  }

  bool validateJsPlugin(JavaScriptPluginConfig plugin) {
    if (plugin.name.trim().isEmpty) return false;
    if (plugin.code.trim().isEmpty) return false;
    if (plugin.version.trim().isEmpty) return false;
    if (plugin.author.trim().isEmpty) return false;
    return true;
  }

  bool validateExtension(ExtensionConfig extension) {
    if (extension.id.trim().isEmpty) return false;
    if (extension.name.trim().isEmpty) return false;
    if (!['theme', 'plugin', 'css', 'layout'].contains(extension.type)) {
      return false;
    }
    return true;
  }

  @override
  void dispose() {
    _cssConfigs.clear();
    _jsPlugins.clear();
    _extensions.clear();
    super.dispose();
  }
}
