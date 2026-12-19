import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:legado_ios/services/database/database_service.dart';

import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

/// RSS 模板引擎
///
/// 负责解析和求值 RSS 订阅源中的动态模板表达式，支持以下模板变量：
/// - {{baseUrl}} - 完整的基础 URL
/// - {{bhost()}} - 基础主机 URL（scheme + host + port）
/// - {{page}} - 当前页码（从 1 开始）
/// - {{source.getVariable()}} - 用户设置的变量值
/// - {{任意 JS 表达式}} - 通过 JS 引擎求值（增强功能）
///
/// 变量迁移结果。
enum RssVariableMigration {
  none,
  migrated,

  /// The URL change committed and the new variable is visible, but the old
  /// key or journal marker could not be cleaned up yet. Old URL reads stay
  /// suppressed and cleanup is retried on startup/reconciliation.
  migratedWithCleanupPending,
  conflict,
  failed,
}

/// 改址时模板变量无法迁移；调用方必须中止改址，不能静默使用缺失/冲突值。
class RssVariableMigrationException implements Exception {
  const RssVariableMigrationException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// 示例：
/// ```dart
/// final engine = RssTemplateEngine();
/// engine.setVariable('https://example.com', 'keyword');
/// final url = engine.resolveTemplate(
///   '/search?q={{source.getVariable()}}&page={{page}}',
///   'https://example.com',
///   'https://example.com',
///   page: 2,
/// );
/// // 结果: '/search?q=keyword&page=2'
/// ```
class RssTemplateEngine {
  /// 全局单例实例
  ///
  /// 用于在应用程序的不同组件之间共享变量状态
  static final RssTemplateEngine instance = RssTemplateEngine._internal();

  /// 私有构造函数（用于单例）
  RssTemplateEngine._internal();

  /// 工厂构造函数
  ///
  /// 返回全局单例实例，确保变量状态在整个应用中共享
  factory RssTemplateEngine() => instance;

  /// 变量持久化前缀
  static const String _variablePrefix = 'rss_source_variable_';

  /// 改址日志前缀：保证失败/部分提交后的目标/旧地址读值可恢复且不泄漏。
  static const String _journalPrefix = 'rss_source_variable_journal_';

  /// SharedPreferences 实例
  SharedPreferences? _prefs;

  /// 内存缓存（避免频繁读取磁盘）
  ///
  /// 键为 sourceUrl，值为该源对应的变量值
  final Map<String, String> _variableCache = {};

  /// Each migration retains its own cleanup journal, even when the same URL
  /// participates in subsequent migrations.
  final Map<String, _VariableMigrationJournal> _journalCache = {};
  final Set<String> _unpublishedCommits = {};
  final Set<String> _inFlight = {};
  int _lastSequence = 0;

  /// 是否已初始化
  bool _initialized = false;

  /// 初始化（加载 SharedPreferences）
  Future<void> initialize() async {
    if (_initialized) return;
    _prefs = await SharedPreferences.getInstance();
    _initialized = true;
    _loadJournalsFromPrefs();
    await _reconcileJournals();
    AppLogger.instance.debug(
      '[RssTemplateEngine] Initialized with persistence',
    );
  }

  /// 独立实例，供测试模拟进程重启后从同一持久化存储恢复。
  RssTemplateEngine.forTesting();

  /// 仅测试使用：清空单例的内存状态，使下一次 initialize 重新绑定当前
  /// SharedPreferences 实例（测试会替换 mock 存储）。
  void resetForTesting() {
    _prefs = null;
    _initialized = false;
    _variableCache.clear();
    _journalCache.clear();
    _unpublishedCommits.clear();
    _inFlight.clear();
    _lastSequence = 0;
  }

  void _loadJournalsFromPrefs() {
    _journalCache.clear();
    _lastSequence = 0;
    final prefs = _prefs;
    if (prefs == null) return;
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(_journalPrefix)) continue;
      final raw = prefs.getString(key);
      if (raw == null) continue;
      final id = key.substring(_journalPrefix.length);
      final parsed = _VariableMigrationJournal.tryParse(raw, id);
      if (parsed == null) continue;
      _journalCache[id] = parsed;
      if (parsed.sequence > _lastSequence) _lastSequence = parsed.sequence;
    }
  }

  String _journalKey(String id) => _journalPrefix + id;

  Future<bool> _persistJournal(
    String id,
    _VariableMigrationJournal journal,
  ) async {
    final prefs = _prefs;
    if (prefs != null) {
      try {
        if (!await prefs.setString(_journalKey(id), jsonEncode(journal.toJson()))) {
          await _discardUnpersistedCache(prefs);
          return false;
        }
      } catch (e) {
        AppLogger.instance.error('[RssTemplateEngine] 写入改址日志失败: $e');
        await _discardUnpersistedCache(prefs);
        return false;
      }
    }
    _journalCache[id] = journal;
    return true;
  }

  Future<bool> _removeJournal(String id) async {
    final prefs = _prefs;
    if (prefs != null) {
      try {
        if (!await prefs.remove(_journalKey(id))) {
          await _discardUnpersistedCache(prefs);
          return false;
        }
      } catch (e) {
        AppLogger.instance.error('[RssTemplateEngine] 清理改址日志失败: $e');
        await _discardUnpersistedCache(prefs);
        return false;
      }
    }
    _journalCache.remove(id);
    return true;
  }

  Future<bool> _setVariableKey(String sourceUrl, String value) async {
    final prefs = _prefs;
    if (prefs == null) return true;
    try {
      final saved = await prefs.setString(
        _variablePrefix + _encodeKey(sourceUrl),
        value,
      );
      if (!saved) await _discardUnpersistedCache(prefs);
      return saved;
    } catch (e) {
      AppLogger.instance.error('[RssTemplateEngine] 保存变量失败: $e');
      await _discardUnpersistedCache(prefs);
      return false;
    }
  }

  Future<bool> _removeVariableKey(String sourceUrl) async {
    final prefs = _prefs;
    if (prefs == null) return true;
    try {
      final removed = await prefs.remove(
        _variablePrefix + _encodeKey(sourceUrl),
      );
      if (!removed) await _discardUnpersistedCache(prefs);
      return removed;
    } catch (e) {
      AppLogger.instance.error('[RssTemplateEngine] 删除变量失败: $e');
      await _discardUnpersistedCache(prefs);
      return false;
    }
  }

  List<MapEntry<String, _VariableMigrationJournal>> _orderedJournals() =>
      _journalCache.entries.toList()
        ..sort((a, b) => a.value.sequence.compareTo(b.value.sequence));

  _VariableMigrationJournal? _latestEffect(String url) {
    _VariableMigrationJournal? latest;
    for (final journal in _journalCache.values) {
      if (journal.affects(url) &&
          (latest == null || journal.sequence > latest.sequence)) {
        latest = journal;
      }
    }
    return latest;
  }

  /// Resolve exact SQLite commit evidence before any cleanup. A pending
  /// prewrite can belong to an existing, unrelated destination subscription.
  Future<void> _reconcileJournals() async {
    if (_journalCache.isEmpty) return;
    for (final entry in _orderedJournals()) {
      final id = entry.key;
      final journal = entry.value;
      if (_inFlight.contains(id) || journal.committed || !journal.databaseBacked) {
        continue;
      }
      if (await DatabaseService.instance.hasRssVariableMigrationReceipt(id)) {
        _journalCache[id] = journal.asCommitted();
        _unpublishedCommits.add(id);
      }
    }

    final cleaned = <String, bool>{};
    for (final entry in _orderedJournals()) {
      final id = entry.key;
      final journal = entry.value;
      if (_inFlight.contains(id)) continue;
      if (_unpublishedCommits.contains(id)) {
        // Keep the durable pending record and receipt together on failure.
        // Reads already see the committed in-memory state.
        if (!await _persistJournal(id, journal)) continue;
        _unpublishedCommits.remove(id);
      }
      if (journal.databaseBacked && journal.committed) {
        try {
          // The committed preference record is now independently sufficient.
          // Remove the receipt before retiring the journal to avoid orphans.
          await DatabaseService.instance.removeRssVariableMigrationReceipt(id);
        } catch (e) {
          AppLogger.instance.error('[RssTemplateEngine] 清理数据库改址凭证失败: $e');
          continue;
        }
      }
      final maskedUrl = journal.maskedUrl;
      if (maskedUrl != null) {
        final latest = _latestEffect(maskedUrl);
        if (latest != null && !latest.committed &&
            _inFlight.any((id) => identical(_journalCache[id], latest))) {
          // A prewrite is not yet an activation and could still roll back.
          continue;
        }
        if (latest?.maskedUrl == maskedUrl) {
          // Independent masks remain until deletion succeeds. A later
          // committed activation is the only reason to skip physical deletion.
          _variableCache.remove(maskedUrl);
          final removed = cleaned[maskedUrl] ?? await _removeVariableKey(maskedUrl);
          cleaned[maskedUrl] = removed;
          if (!removed) continue;
        }
      }
      // If an older mask on this destination could not be retired, the newer
      // activation must stay durable too; otherwise it could become masked
      // again (and even be physically deleted) at the next startup.
      if (journal.committed && _journalCache.values.any((older) =>
          older.sequence < journal.sequence && older.maskedUrl == journal.newUrl)) {
        continue;
      }
      await _removeJournal(id);
    }
  }

  /// 基础 URL 表达式的正则模式
  static final RegExp _baseUrlPattern = RegExp(r'\{\{baseUrl\}\}');

  /// 基础主机表达式的正则模式
  static final RegExp _bhostPattern = RegExp(r'\{\{bhost\(\)\}\}');

  /// 页码表达式的正则模式
  static final RegExp _pagePattern = RegExp(r'\{\{page\}\}');

  /// 变量获取表达式的正则模式
  /// 支持多种写法：
  /// - {{source.getVariable()}}
  /// - {{ source.getVariable() }}（带空格）
  /// - {{(source.getVariable())}}（带括号）
  /// - {{ ( source.getVariable() ) }}（带空格和括号）
  static final RegExp _getVariablePattern = RegExp(
    r'\{\{\s*\(?\s*source\.getVariable\(\)\s*\)?\s*\}\}',
  );

  /// 解析模板字符串，替换所有支持的表达式（同步版本）
  ///
  /// 按照以下优先级顺序进行替换：
  /// 1. {{baseUrl}} - 最高优先级，避免被部分匹配
  /// 2. {{bhost()}} - 函数调用
  /// 3. {{page}} - 页码变量
  /// 4. {{source.getVariable()}} - 变量引用
  ///
  /// 注意：此同步方法不支持任意 JS 表达式。如需 JS 求值，请使用 [resolveTemplateAsync]。
  ///
  /// [template] 要解析的模板字符串
  /// [baseUrl] 完整的基础 URL
  /// [sourceUrl] RSS 源的 URL（用于查找变量）
  /// [page] 当前页码（可选，用于分页场景）
  ///
  /// 返回解析后的字符串，如果存在未识别的表达式则返回 null
  String? resolveTemplate(
    String template,
    String baseUrl,
    String sourceUrl, {
    int? page,
  }) {
    String result = template;

    // 1. 先替换 {{baseUrl}}，避免被部分匹配
    result = result.replaceAll(_baseUrlPattern, baseUrl);

    // 2. 替换 {{bhost()}}
    final uri = Uri.parse(baseUrl);
    final bhost =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    result = result.replaceAll(_bhostPattern, bhost);

    // 3. 替换 {{page}}
    if (page != null) {
      result = result.replaceAll(_pagePattern, page.toString());
    } else if (result.contains(_pagePattern)) {
      // page 参数缺失但模板包含 {{page}}，返回 null
      return null;
    }

    // 4. 替换 {{source.getVariable()}}
    if (result.contains(_getVariablePattern)) {
      final variable = getVariable(sourceUrl);
      if (variable != null) {
        result = result.replaceAll(_getVariablePattern, variable);
      } else {
        // 变量未设置，返回 null
        return null;
      }
    }

    // 5. 检查是否还有未解析的表达式
    if (result.contains('{{')) {
      // 存在未识别的表达式，返回 null
      // 如需支持任意 JS 表达式，请使用 resolveTemplateAsync
      return null;
    }

    return result;
  }

  /// 解析模板字符串，替换所有支持的表达式（异步版本，支持 JS 求值）
  ///
  /// 增强功能：
  /// - 对于无法识别的 `{{...}}` 表达式，会尝试作为 JS 代码求值
  /// - 支持如 `{{ Math.ceil(page / 10) }}` 这类动态计算
  ///
  /// [template] 要解析的模板字符串
  /// [baseUrl] 完整的基础 URL
  /// [source] RSS 源（用于 JS 上下文）
  /// [page] 当前页码（可选，用于分页场景）
  ///
  /// 返回解析后的字符串
  /// 抛出异常：如果 JS 执行失败
  Future<String> resolveTemplateAsync(
    String template,
    String baseUrl,
    RssSource source, {
    int? page,
  }) async {
    String result = template;

    // 1. 先替换 {{baseUrl}}，避免被部分匹配
    result = result.replaceAll(_baseUrlPattern, baseUrl);

    // 2. 替换 {{bhost()}}
    final uri = Uri.parse(baseUrl);
    final bhost =
        '${uri.scheme}://${uri.host}${uri.hasPort ? ':${uri.port}' : ''}';
    result = result.replaceAll(_bhostPattern, bhost);

    // 3. 替换 {{page}}
    if (page != null) {
      result = result.replaceAll(_pagePattern, page.toString());
    }

    // 4. 替换 {{source.getVariable()}}
    if (result.contains(_getVariablePattern)) {
      final variable = getVariable(source.sourceUrl);
      if (variable != null) {
        result = result.replaceAll(_getVariablePattern, variable);
      }
    }

    // 5. 处理剩余的 {{...}} 表达式（JS 求值）
    if (result.contains('{{')) {
      result = await _evaluateJsExpressions(result, source, page);
    }

    return result;
  }

  /// 通用 {{...}} 表达式匹配模式
  static final RegExp _jsExpressionPattern = RegExp(r'\{\{(.+?)\}\}');

  /// 求值所有剩余的 {{...}} 表达式
  Future<String> _evaluateJsExpressions(
    String template,
    RssSource source,
    int? page,
  ) async {
    final matches = _jsExpressionPattern.allMatches(template).toList();
    if (matches.isEmpty) return template;

    String result = template;

    for (final match in matches.reversed) {
      final expression = match.group(1)!.trim();
      try {
        final jsResult = await _evaluateJsExpression(expression, source, page);
        result = result.replaceRange(match.start, match.end, jsResult);
      } catch (e) {
        AppLogger.instance.error(
          '[RssTemplateEngine] Failed to evaluate JS expression "$expression": $e',
        );
        // 保留原表达式，让调用者决定如何处理
        // 或者可以抛出异常
        rethrow;
      }
    }

    return result;
  }

  /// 求值单个 JS 表达式
  Future<String> _evaluateJsExpression(
    String expression,
    RssSource source,
    int? page,
  ) async {
    final context = RuleContext(
      baseUrl: source.sourceUrl,
      rssSource: source,
      page: page,
      customVariables: {
        // 注入常用变量到 JS 上下文
        'page': page ?? 1,
        'baseUrl': source.sourceUrl,
      },
    );

    final result = await RuleJsExecutor.instance.execute(expression, context);

    // 格式化结果
    if (result == null) return '';
    if (result is double && result % 1.0 == 0.0) {
      // 整数显示为无小数点形式
      return result.toInt().toString();
    }
    return result.toString();
  }

  /// 为指定 RSS 源设置变量值（持久化）
  ///
  /// [sourceUrl] RSS 源的 URL
  /// [value] 变量值
  Future<void> setVariable(String sourceUrl, String value) async {
    await initialize();

    if (_latestEffect(sourceUrl)?.maskedUrl == sourceUrl) {
      await _reconcileJournals();
      if (_latestEffect(sourceUrl)?.maskedUrl == sourceUrl) {
        if (_inFlight.any((id) => _journalCache[id]?.maskedUrl == sourceUrl)) {
          return;
        }
        // An explicitly supplied value is not a residual prewrite. Publish a
        // durable activation if a failed cleanup marker still masks this URL.
        if (!await _setVariableKey(sourceUrl, value)) return;
        final id = const Uuid().v4();
        final activation = _VariableMigrationJournal(
          oldUrl: sourceUrl,
          newUrl: sourceUrl,
          sequence: ++_lastSequence,
          databaseBacked: false,
          committed: true,
        );
        if (!await _persistJournal(id, activation)) return;
        _variableCache[sourceUrl] = value;
        await _reconcileJournals();
        return;
      }
    }

    // 更新内存缓存
    _variableCache[sourceUrl] = value;

    // 持久化到 SharedPreferences
    if (_prefs != null) {
      final saved = await _setVariableKey(sourceUrl, value);
      if (saved) {
        AppLogger.instance.debug(
          '[RssTemplateEngine] Saved variable for $sourceUrl',
        );
      }
    }
  }

  /// 改址事务第一步：写入 pending 日志并把变量预写到新地址，同时保留旧键。
  ///
  /// - 旧值不存在时不做任何改动；空串是有效变量值；
  /// - 新地址已有可见变量或待清理的预写时保留两边，不覆盖；
  /// - 写入失败/中止后目标键被 pending 日志隐藏，即使删除失败也不会污染目标源。
  Future<RssVariableMigration> prepareVariableMigration(
    String oldSourceUrl,
    String newSourceUrl, {
    String? databaseToken,
  }) async {
    await initialize();
    if (oldSourceUrl == newSourceUrl ||
        oldSourceUrl.isEmpty ||
        newSourceUrl.isEmpty) {
      return RssVariableMigration.none;
    }
    final oldValue = getVariable(oldSourceUrl);
    if (oldValue == null) return RssVariableMigration.none;
    final latest = _latestEffect(newSourceUrl);
    if (getVariable(newSourceUrl) != null || latest?.committed == false) {
      AppLogger.instance.debug(
        '[RssTemplateEngine] 变量迁移目标已存在或待清理，保留双方: $newSourceUrl',
      );
      return RssVariableMigration.conflict;
    }

    final id = databaseToken ?? const Uuid().v4();
    final journal = _VariableMigrationJournal(
      oldUrl: oldSourceUrl,
      newUrl: newSourceUrl,
      sequence: ++_lastSequence,
      databaseBacked: databaseToken != null,
      committed: false,
    );
    if (!await _persistJournal(id, journal)) {
      return RssVariableMigration.failed;
    }
    _inFlight.add(id);
    final saved = await _setVariableKey(newSourceUrl, oldValue);
    if (!saved) {
      AppLogger.instance.error('[RssTemplateEngine] 新变量写入失败');
      await abortVariableMigration(oldSourceUrl, newSourceUrl,
          databaseToken: databaseToken);
      return RssVariableMigration.failed;
    }
    AppLogger.instance.debug('[RssTemplateEngine] 变量已写入新地址，待提交');
    return RssVariableMigration.migrated;
  }

  /// SharedPreferences updates its cache before the platform write completes;
  /// reload so a failed write is not visible as an in-memory value.
  Future<void> _discardUnpersistedCache(SharedPreferences prefs) async {
    try {
      await prefs.reload();
    } catch (e) {
      AppLogger.instance.error('[RssTemplateEngine] 重新载入变量失败: $e');
    }
  }

  /// 改址事务提交：源地址数据库已更新成功后启用新值并清理旧键。
  ///
  /// 旧键/日志清理失败时新地址立即可读、旧地址读值继续被隐藏，并返回
  /// [RssVariableMigration.migratedWithCleanupPending] 供调用方提示恢复。
  Future<RssVariableMigration> completeVariableMigration(
    String oldSourceUrl,
    String newSourceUrl, {
    String? databaseToken,
  }) async {
    await initialize();
    final id = databaseToken ?? _findInFlight(oldSourceUrl, newSourceUrl);
    final pending = _journalCache[id];
    if (id == null || pending == null) return RssVariableMigration.none;

    final committed = pending.asCommitted();
    if (!pending.databaseBacked) {
      // Direct migrations have no SQLite receipt; do not commit on failure.
      if (!await _persistJournal(id, committed)) {
        await abortVariableMigration(oldSourceUrl, newSourceUrl);
        return RssVariableMigration.failed;
      }
    } else {
      // The caller has already committed SQLite. Publish to readers even if
      // SharedPreferences cannot persist the committed phase yet.
      _journalCache[id] = committed;
      _unpublishedCommits.add(id);
    }
    _inFlight.remove(id);
    _variableCache.remove(oldSourceUrl);
    _variableCache.remove(newSourceUrl);
    await _reconcileJournals();
    return _journalCache.containsKey(id)
        ? RssVariableMigration.migratedWithCleanupPending
        : RssVariableMigration.migrated;
  }

  String? _findInFlight(String oldUrl, String newUrl) {
    for (final id in _inFlight) {
      final journal = _journalCache[id]!;
      if (journal.oldUrl == oldUrl && journal.newUrl == newUrl) return id;
    }
    return null;
  }

  /// 改址事务中止：移除预写的新键与 pending 日志；旧键保持不变。
  ///
  /// 返回 false 表示新键或日志删除未完成，但 pending 日志会继续隐藏目标键，
  /// 目标地址源绝不会读到另一个源的变量。
  Future<bool> abortVariableMigration(
    String oldSourceUrl,
    String newSourceUrl, {
    String? databaseToken,
  }) async {
    await initialize();
    final id = databaseToken ?? _findInFlight(oldSourceUrl, newSourceUrl);
    if (id == null) return true;
    _inFlight.remove(id);
    final newRemoved = await _removeVariableKey(newSourceUrl);
    _variableCache.remove(newSourceUrl);
    if (!newRemoved) return false;
    return await _removeJournal(id);
  }

  /// 直接迁移（供无数据库事务的调用方与测试使用）。
  Future<RssVariableMigration> migrateVariable(
    String oldSourceUrl,
    String newSourceUrl,
  ) async {
    final prepared = await prepareVariableMigration(
      oldSourceUrl,
      newSourceUrl,
    );
    if (prepared != RssVariableMigration.migrated) return prepared;
    return await completeVariableMigration(oldSourceUrl, newSourceUrl);
  }

  /// 获取指定 RSS 源的变量值（优先从缓存读取，否则从持久化存储）
  ///
  /// [sourceUrl] RSS 源的 URL
  ///
  /// 返回变量值，如果未设置则返回 null
  String? getVariable(String sourceUrl) {
    if (_latestEffect(sourceUrl)?.maskedUrl == sourceUrl) return null;
    // 先检查内存缓存
    if (_variableCache.containsKey(sourceUrl)) {
      return _variableCache[sourceUrl];
    }

    // 从持久化存储读取
    if (_prefs != null) {
      final key = _variablePrefix + _encodeKey(sourceUrl);
      final value = _prefs!.getString(key);
      if (value != null) {
        // 加载到内存缓存
        _variableCache[sourceUrl] = value;
        return value;
      }
    }

    return null;
  }

  /// 异步获取指定 RSS 源的变量值（确保已初始化）
  ///
  /// [sourceUrl] RSS 源的 URL
  ///
  /// 返回变量值，如果未设置则返回 null
  Future<String?> getVariableAsync(String sourceUrl) async {
    await initialize();
    return getVariable(sourceUrl);
  }

  /// 清除指定 RSS 源的变量（持久化）
  ///
  /// [sourceUrl] RSS 源的 URL
  Future<void> clearVariable(String sourceUrl) async {
    await initialize();

    // 从内存缓存移除
    _variableCache.remove(sourceUrl);

    // 从持久化存储移除
    final removed = await _removeVariableKey(sourceUrl);
    if (removed) {
      if (_latestEffect(sourceUrl)?.maskedUrl == sourceUrl) {
        await _reconcileJournals();
      }
      AppLogger.instance.debug(
        '[RssTemplateEngine] Cleared variable for $sourceUrl',
      );
    }
  }

  /// 清除所有变量（持久化）
  Future<void> clearAllVariables() async {
    await initialize();

    _variableCache.clear();
    _inFlight.clear();
    final prefs = _prefs;
    if (prefs != null) {
      final keys = prefs.getKeys().where((key) =>
          key.startsWith(_variablePrefix) && !key.startsWith(_journalPrefix));
      for (final key in keys.toList()) {
        await _removeVariableKey(Uri.decodeComponent(
            key.substring(_variablePrefix.length)));
      }
    }
    // Retire journals and receipts in their usual safe order. A failed
    // physical removal must not expose a residual variable after clearing.
    await _reconcileJournals();
  }

  /// 编码 sourceUrl 为安全的键名
  String _encodeKey(String sourceUrl) {
    // 使用 base64 编码避免特殊字符问题
    return Uri.encodeComponent(sourceUrl);
  }

  /// 检查模板字符串是否需要变量输入
  ///
  /// [template] 要检查的模板字符串
  ///
  /// 返回 true 表示包含 {{source.getVariable()}} 表达式
  bool requiresVariable(String template) {
    return template.contains(_getVariablePattern);
  }

  /// 检查 RSS 源是否需要变量输入
  ///
  /// [sortUrl] RSS 源的 sortUrl 字段
  ///
  /// 返回 true 表示 sortUrl 中包含需要用户输入的变量
  bool sourceRequiresVariable(String? sortUrl) {
    if (sortUrl == null || sortUrl.trim().isEmpty) {
      return false;
    }
    return requiresVariable(sortUrl);
  }

  /// 检查变量是否已设置
  ///
  /// [sourceUrl] RSS 源的 URL
  ///
  /// 返回 true 表示变量已设置
  bool hasVariable(String sourceUrl) {
    return getVariable(sourceUrl) != null;
  }
}

class _VariableMigrationJournal {
  const _VariableMigrationJournal({
    required this.oldUrl,
    required this.newUrl,
    required this.sequence,
    required this.databaseBacked,
    required this.committed,
  });

  final String oldUrl;
  final String newUrl;
  final int sequence;
  final bool databaseBacked;
  final bool committed;

  // An explicit activation has no old address to delete.
  String? get maskedUrl => committed
      ? (oldUrl == newUrl ? null : oldUrl)
      : newUrl;
  bool affects(String url) => url == newUrl || (committed && url == oldUrl);

  _VariableMigrationJournal asCommitted() => _VariableMigrationJournal(
    oldUrl: oldUrl,
    newUrl: newUrl,
    sequence: sequence,
    databaseBacked: databaseBacked,
    committed: true,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'oldUrl': oldUrl,
    'newUrl': newUrl,
    'sequence': sequence,
    'databaseBacked': databaseBacked,
    'committed': committed,
  };

  static _VariableMigrationJournal? tryParse(String raw, String id) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;
      final oldUrl = decoded['oldUrl'];
      final newUrl = decoded['newUrl'] ?? Uri.decodeComponent(id);
      final sequence = decoded['sequence'] ?? 0;
      final databaseBacked = decoded['databaseBacked'] ?? false;
      final committed = decoded['committed'];
      if (oldUrl is! String || oldUrl.isEmpty || newUrl is! String ||
          sequence is! int || databaseBacked is! bool || committed is! bool) {
        return null;
      }
      return _VariableMigrationJournal(
        oldUrl: oldUrl,
        newUrl: newUrl,
        sequence: sequence,
        databaseBacked: databaseBacked,
        committed: committed,
      );
    } catch (_) {
      return null;
    }
  }
}
