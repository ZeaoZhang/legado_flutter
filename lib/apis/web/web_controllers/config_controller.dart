import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for configuration management
class ConfigWebController {
  ConfigWebController({required DatabaseService databaseService});

  /// Get all configuration
  Future<ApiResponse<Map<String, dynamic>>> getConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      final config = {
        'theme': prefs.getString('theme') ?? 'light',
        'fontSize': prefs.getInt('fontSize') ?? 16,
        'lineSpacing': prefs.getDouble('lineSpacing') ?? 1.5,
        'pageMode': prefs.getString('pageMode') ?? 'page',
        'brightness': prefs.getDouble('brightness') ?? 0.5,
        'autoNightMode': prefs.getBool('autoNightMode') ?? false,
      };

      return ApiResponse.success(config);
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error getting config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取配置失败: ${e.toString()}');
    }
  }

  /// Update configuration
  Future<ApiResponse<Map<String, dynamic>>> updateConfig(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final prefs = await SharedPreferences.getInstance();

      for (final entry in data.entries) {
        final key = entry.key;
        final value = entry.value;

        if (value is String) {
          await prefs.setString(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        }
      }

      return ApiResponse.success({
        'message': '配置已更新',
        'updatedKeys': data.keys.toList(),
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error updating config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('更新配置失败: ${e.toString()}');
    }
  }

  /// Get specific configuration value
  Future<ApiResponse<dynamic>> getConfigValue(
    Map<String, String> params,
  ) async {
    try {
      final key = params['key'];
      if (key == null || key.isEmpty) {
        throw ApiError.badRequest('参数 key 不能为空');
      }

      final prefs = await SharedPreferences.getInstance();
      final value = prefs.get(key);

      if (value == null) {
        throw ApiError.notFound('配置项不存在: $key');
      }

      return ApiResponse.success(value);
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error getting config value: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取配置值失败: ${e.toString()}');
    }
  }

  /// Export configuration
  Future<ApiResponse<Map<String, dynamic>>> exportConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();

      final config = <String, dynamic>{};
      for (final key in keys) {
        config[key] = prefs.get(key);
      }

      return ApiResponse.success({
        'config': config,
        'exportedAt': DateTime.now().toIso8601String(),
        'version': '1.0',
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error exporting config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('导出配置失败: ${e.toString()}');
    }
  }

  /// Import configuration
  Future<ApiResponse<Map<String, dynamic>>> importConfig(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final config = data['config'] as Map<String, dynamic>?;

      if (config == null) {
        throw ApiError.badRequest('配置数据为空');
      }

      final prefs = await SharedPreferences.getInstance();

      for (final entry in config.entries) {
        final key = entry.key;
        final value = entry.value;

        if (value is String) {
          await prefs.setString(key, value);
        } else if (value is int) {
          await prefs.setInt(key, value);
        } else if (value is double) {
          await prefs.setDouble(key, value);
        } else if (value is bool) {
          await prefs.setBool(key, value);
        }
      }

      return ApiResponse.success({
        'message': '配置已导入',
        'importedKeys': config.keys.toList(),
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error importing config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('导入配置失败: ${e.toString()}');
    }
  }

  /// Reset configuration to defaults
  Future<ApiResponse<Map<String, dynamic>>> resetConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.clear();

      return ApiResponse.success({'message': '配置已重置为默认值'});
    } catch (e) {
      AppLogger.instance.error(
        '[ConfigWebController] Error resetting config: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('重置配置失败: ${e.toString()}');
    }
  }
}
