import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/repositories/dict_rule_repository.dart';
import 'package:legado_ios/repositories/dict_query_history_repository.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

/// Dictionary lookup service
/// Executes dictionary queries using configured rules
class DictService {
  final DictRuleRepository _dictRuleRepository;
  final DictQueryHistoryRepository _queryHistoryRepository;
  final HttpClient _httpClient = HttpClient();
  final RuleAnalyzer _ruleAnalyzer = RuleAnalyzer();

  DictService(this._dictRuleRepository, this._queryHistoryRepository);

  /// Get all enabled dictionary rules
  Future<List<DictRule>> getEnabledDictRules() async {
    return await _dictRuleRepository.getEnabledDictRules();
  }

  /// Lookup word in specified dictionary
  ///
  /// [dictRule] The dictionary rule to use
  /// [word] The word to lookup
  /// [timeout] Request timeout duration
  ///
  /// Returns formatted dictionary result as HTML/text
  Future<String> lookup(
    DictRule dictRule,
    String word, {
    Duration timeout = const Duration(seconds: 30),
  }) async {
    try {
      AppLogger.instance.debug('[DICT] Looking up "$word" in ${dictRule.name}');

      // Build URL with word placeholder replacement
      String url = dictRule.urlRule;
      url = url.replaceAll(r'${key}', Uri.encodeComponent(word));
      url = url.replaceAll('{{key}}', Uri.encodeComponent(word));
      url = url.replaceAll('\${key}', Uri.encodeComponent(word));

      AppLogger.instance.debug('[DICT] Request URL: $url');

      // Send HTTP request
      final response = await _httpClient
          .request(url: url)
          .timeout(
            timeout,
            onTimeout: () {
              throw Exception('查询超时');
            },
          );

      final networkResponse = NetworkStrResponse.fromResponse(response);

      if (!networkResponse.isSuccess) {
        throw Exception('查询失败: ${networkResponse.error}');
      }

      String result = networkResponse.body ?? '';

      // Apply show rule if specified
      if (dictRule.showRule.isNotEmpty && result.isNotEmpty) {
        AppLogger.instance.debug(
          '[DICT] Applying show rule: ${dictRule.showRule}',
        );

        try {
          final parsed = await _ruleAnalyzer.analyze(
            dictRule.showRule,
            result,
            baseUrl: url,
          );

          if (parsed != null) {
            result = parsed.toString();
          }
        } catch (e) {
          AppLogger.instance.debug('[DICT] Show rule parse error: $e');
          // If parsing fails, return original result
        }
      }

      // Clean up result
      result = result.trim();

      if (result.isEmpty) {
        throw Exception('未找到查询结果');
      }

      AppLogger.instance.debug(
        '[DICT] Successfully looked up "$word" (${result.length} chars)',
      );

      // Save to query history
      await _saveQueryHistory(word, dictRule.name);

      return result;
    } catch (e) {
      AppLogger.instance.debug('[DICT ERROR] ${dictRule.name}: $e');
      rethrow;
    }
  }

  /// Lookup word in multiple dictionaries
  ///
  /// [word] The word to lookup
  /// [dictRules] Optional list of dictionary rules, uses all enabled if null
  /// [timeout] Request timeout duration per dictionary
  ///
  /// Returns map of dictionary name to result
  Future<Map<String, String>> lookupMultiple(
    String word, {
    List<DictRule>? dictRules,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final rules = dictRules ?? await getEnabledDictRules();
    final results = <String, String>{};

    if (rules.isEmpty) {
      throw Exception('没有可用的词典');
    }

    // Execute lookups sequentially to avoid overwhelming the network
    for (final rule in rules) {
      try {
        final result = await lookup(rule, word, timeout: timeout);
        results[rule.name] = result;
      } catch (e) {
        AppLogger.instance.debug('[DICT] Failed to lookup in ${rule.name}: $e');
        results[rule.name] = '查询失败: $e';
      }
    }

    return results;
  }

  /// Lookup word in multiple dictionaries in parallel
  ///
  /// [word] The word to lookup
  /// [dictRules] Optional list of dictionary rules, uses all enabled if null
  /// [timeout] Request timeout duration per dictionary
  ///
  /// Returns map of dictionary name to result
  Future<Map<String, String>> lookupParallel(
    String word, {
    List<DictRule>? dictRules,
    Duration timeout = const Duration(seconds: 30),
  }) async {
    final rules = dictRules ?? await getEnabledDictRules();

    if (rules.isEmpty) {
      throw Exception('没有可用的词典');
    }

    // Execute all lookups in parallel
    final futures = rules.map((rule) async {
      try {
        final result = await lookup(rule, word, timeout: timeout);
        return MapEntry(rule.name, result);
      } catch (e) {
        AppLogger.instance.debug('[DICT] Failed to lookup in ${rule.name}: $e');
        return MapEntry(rule.name, '查询失败: $e');
      }
    });

    final entries = await Future.wait(futures);
    return Map.fromEntries(entries);
  }

  /// Test if dictionary rule is working
  ///
  /// [dictRule] The dictionary rule to test
  /// [testWord] Test word, defaults to "test"
  ///
  /// Returns tuple of (success, response time in ms, error message)
  Future<(bool, int, String?)> testDictRule(
    DictRule dictRule, {
    String testWord = 'test',
  }) async {
    final startTime = DateTime.now();

    try {
      await lookup(dictRule, testWord, timeout: const Duration(seconds: 10));

      final responseTime = DateTime.now().difference(startTime).inMilliseconds;
      return (true, responseTime, null);
    } catch (e) {
      final responseTime = DateTime.now().difference(startTime).inMilliseconds;
      return (false, responseTime, e.toString());
    }
  }

  /// Save query to history
  Future<void> _saveQueryHistory(String word, String dictName) async {
    try {
      await _queryHistoryRepository.addQuery(word, dictName: dictName);
    } catch (e) {
      AppLogger.instance.debug('[DICT] Failed to save query history: $e');
      // Don't throw, history saving failure shouldn't affect lookup
    }
  }

  /// Get query history
  Future<List<DictQueryHistory>> getQueryHistory({int? limit}) async {
    return await _queryHistoryRepository.getAllQueryHistory(limit: limit);
  }

  /// Get recent queries
  Future<List<DictQueryHistory>> getRecentQueries({int limit = 20}) async {
    return await _queryHistoryRepository.getRecentQueries(limit: limit);
  }

  /// Search query history
  Future<List<DictQueryHistory>> searchQueryHistory(String keyword) async {
    return await _queryHistoryRepository.searchQueryHistory(keyword);
  }

  /// Clear query history
  Future<void> clearQueryHistory() async {
    await _queryHistoryRepository.deleteAllQueryHistory();
  }

  /// Delete old query history
  Future<int> deleteOldQueryHistory({int days = 30}) async {
    return await _queryHistoryRepository.deleteOldQueries(days: days);
  }
}
