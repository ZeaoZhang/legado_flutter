import 'dart:convert';

import 'package:legado_ios/models/api/api_error.dart';
import 'package:legado_ios/models/api/api_response.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Web API controller for replace rule operations
class ReplaceRuleWebController {
  final ReplaceRuleRepository _ruleRepository;

  ReplaceRuleWebController({required DatabaseService databaseService})
    : _ruleRepository = ReplaceRuleRepository.instance;

  /// 获取所有替换规则
  Future<ApiResponse<List<Map<String, dynamic>>>> getReplaceRules({
    Map<String, String>? params,
  }) async {
    try {
      final group = params?['group'];
      final keyword = params?['keyword'];
      final enabledOnly = params?['enabled'] == 'true';

      List<ReplaceRule> rules;

      if (group != null && group.isNotEmpty) {
        rules = await _ruleRepository.getRulesByGroup(group);
      } else if (keyword != null && keyword.isNotEmpty) {
        rules = await _ruleRepository.searchRules(keyword);
      } else if (enabledOnly) {
        rules = await _ruleRepository.getEnabledRules();
      } else {
        rules = await _ruleRepository.getAllRules();
      }

      final results = rules.map((rule) => rule.toJson()).toList();

      return ApiResponse.success(
        results,
        meta: {
          'count': results.length,
          'group': ?group,
          'keyword': ?keyword,
          if (enabledOnly) 'enabled': true,
        },
      );
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error getting replace rules: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取替换规则失败: ${e.toString()}');
    }
  }

  /// 保存替换规则（单个或批量）
  Future<ApiResponse<Map<String, dynamic>>> saveReplaceRule(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final decoded = jsonDecode(postData);

      // 支持单个规则或规则数组
      if (decoded is List) {
        final rules = decoded
            .map((item) => ReplaceRule.fromJson(item as Map<String, dynamic>))
            .toList();
        await _ruleRepository.insertOrUpdateRules(rules);

        return ApiResponse.success({'message': '规则已保存', 'count': rules.length});
      } else if (decoded is Map<String, dynamic>) {
        final rule = ReplaceRule.fromJson(decoded);
        await _ruleRepository.insertOrUpdateRule(rule);

        return ApiResponse.success({'message': '规则已保存', 'id': rule.id});
      } else {
        throw ApiError.badRequest('无效的数据格式');
      }
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error saving replace rule: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('保存替换规则失败: ${e.toString()}');
    }
  }

  /// 删除替换规则
  Future<ApiResponse<Map<String, dynamic>>> deleteReplaceRule(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final id = _asInt(data['id']);
      final ids = data['ids'] as List?;

      if (id != null) {
        // 删除单个
        final deleted = await _ruleRepository.deleteRule(id);
        if (deleted == 0) {
          throw ApiError.notFound('规则不存在: $id');
        }
        return ApiResponse.success({'message': '规则已删除', 'id': id});
      } else if (ids != null && ids.isNotEmpty) {
        // 批量删除 - 安全转换类型
        final intIds = ids.map((e) => _asInt(e)).whereType<int>().toList();
        if (intIds.isEmpty) {
          throw ApiError.badRequest('ids 参数格式无效');
        }
        final deleted = await _ruleRepository.deleteRules(intIds);
        return ApiResponse.success({'message': '规则已删除', 'count': deleted});
      } else {
        throw ApiError.badRequest('缺少必要字段：id 或 ids');
      }
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error deleting replace rule: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('删除替换规则失败: ${e.toString()}');
    }
  }

  /// 测试替换规则
  Future<ApiResponse<Map<String, dynamic>>> testReplaceRule(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final text = _asString(data['text']);
      final pattern = _asString(data['pattern']);
      final replacement = _asString(data['replacement']) ?? '';
      final isRegex = data['isRegex'] == true || data['is_regex'] == true;

      if (text == null || text.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：text');
      }
      if (pattern == null || pattern.isEmpty) {
        throw ApiError.badRequest('缺少必要字段：pattern');
      }

      // 执行替换测试
      String result;
      int matchCount;

      if (isRegex) {
        try {
          final regex = RegExp(pattern, multiLine: true);
          matchCount = regex.allMatches(text).length;
          result = text.replaceAll(regex, replacement);
        } catch (e) {
          throw ApiError.badRequest('正则表达式语法错误: $e');
        }
      } else {
        matchCount = pattern.allMatches(text).length;
        result = text.replaceAll(pattern, replacement);
      }

      return ApiResponse.success({
        'original': text,
        'result': result,
        'matchCount': matchCount,
        'changed': text != result,
      });
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error testing replace rule: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('测试替换规则失败: ${e.toString()}');
    }
  }

  /// 获取规则分组列表
  Future<ApiResponse<List<String>>> getReplaceRuleGroups() async {
    try {
      final groups = await _ruleRepository.getAllGroups();
      return ApiResponse.success(groups);
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error getting groups: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('获取分组列表失败: ${e.toString()}');
    }
  }

  /// 启用/禁用规则
  Future<ApiResponse<Map<String, dynamic>>> setRuleEnabled(
    String? postData,
  ) async {
    try {
      if (postData == null || postData.isEmpty) {
        throw ApiError.badRequest('请求数据为空');
      }

      final data = jsonDecode(postData) as Map<String, dynamic>;
      final id = _asInt(data['id']);
      final ids = data['ids'] as List?;
      final enabled = data['enabled'] == true || data['is_enabled'] == true;

      if (id != null) {
        await _ruleRepository.setRuleEnabled(id, enabled);
        return ApiResponse.success({
          'message': enabled ? '规则已启用' : '规则已禁用',
          'id': id,
        });
      } else if (ids != null && ids.isNotEmpty) {
        // 安全转换类型
        final intIds = ids.map((e) => _asInt(e)).whereType<int>().toList();
        if (intIds.isEmpty) {
          throw ApiError.badRequest('ids 参数格式无效');
        }
        await _ruleRepository.setRulesEnabled(intIds, enabled);
        return ApiResponse.success({
          'message': enabled ? '规则已启用' : '规则已禁用',
          'count': intIds.length,
        });
      } else {
        throw ApiError.badRequest('缺少必要字段：id 或 ids');
      }
    } catch (e) {
      AppLogger.instance.error(
        '[ReplaceRuleWebController] Error setting rule enabled: $e',
      );
      if (e is ApiError) rethrow;
      throw ApiError.internal('更新规则状态失败: ${e.toString()}');
    }
  }

  String? _asString(dynamic value) {
    if (value == null) return null;
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  int? _asInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is double) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }
}
