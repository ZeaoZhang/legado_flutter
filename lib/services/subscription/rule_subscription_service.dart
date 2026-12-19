import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:synchronized/synchronized.dart';

class SubscriptionUpdatePreview {
  SubscriptionUpdatePreview._(
    this.subscription,
    this.version,
    this.ruleCount,
    this.sections,
    this._writes,
    this._before, {
    Set<String> keepVariables = const {},
    this.error,
  }) : _keepVariables = keepVariables;

  final RuleSubscription subscription;
  final String? version;
  final int ruleCount;
  final Map<String, List<String>> sections;
  final List<Object> _writes;
  final Map<String, String?> _before;
  final Set<String> _keepVariables;
  final String? error;

  String get summary => sections.entries
      .map((section) => '${section.key} ${section.value.length}')
      .join(' · ');
}

class RuleSubscriptionService {
  RuleSubscriptionService({
    required Dio dio,
    required RuleSubscriptionRepository subscriptionRepository,
    required BookSourceRepository bookSourceRepository,
    RssSourceRepository? rssSourceRepository,
  }) : _dio = dio,
       _subscriptions = subscriptionRepository,
       _books = bookSourceRepository,
       _rss = rssSourceRepository ?? RssSourceRepository.instance;

  final Dio _dio;
  final RuleSubscriptionRepository _subscriptions;
  final BookSourceRepository _books;
  final RssSourceRepository _rss;
  // Keep the preferences summary ordered with database commits across service instances.
  static final _refreshCommitLock = Lock();
  static final _scriptMarker = RegExp(
    r'@js:|<js>|\{\{|\bjava\.',
    caseSensitive: false,
  );
  static String _summaryKey(RuleSubscription subscription) =>
      'rule_subscription_change_${subscription.id}';

  Future<Object?> _fetch(String url, {CancelToken? cancelToken}) async {
    final response = await _dio.get<String>(
      url,
      cancelToken: cancelToken,
      options: Options(responseType: ResponseType.plain),
    );
    if (response.statusCode != 200) {
      throw StateError('HTTP ${response.statusCode}');
    }
    return jsonDecode(response.data!);
  }

  static List<Object?> _rules(Object? payload) {
    final data = switch (payload) {
      {'sources': final sources} => sources,
      {'rss_sources': final sources} => sources,
      _ => payload,
    };
    return switch (data) {
      List<Object?> list => list,
      Map<String, dynamic> map => [map],
      _ => throw const FormatException('订阅须包含规则对象或规则数组'),
    };
  }

  Future<bool> validateSubscriptionUrl(String url) async {
    try {
      return _rules(await _fetch(url)).isNotEmpty;
    } catch (e) {
      AppLogger.instance.error('Invalid subscription URL', e);
      return false;
    }
  }

  Future<List<SubscriptionUpdatePreview>> previewUpdates(
    List<RuleSubscription> subscriptions, {
    required CancelToken cancelToken,
  }) async {
    final previews = <SubscriptionUpdatePreview>[];
    final claimed = <(RuleSubscriptionType, String)>{};
    for (final subscription in subscriptions) {
      if (cancelToken.isCancelled) throw cancelToken.cancelError!;
      try {
        previews.add(
          await _preview(
            subscription,
            claimed: claimed,
            cancelToken: cancelToken,
          ),
        );
      } catch (error) {
        if (cancelToken.isCancelled) rethrow;
        previews.add(
          SubscriptionUpdatePreview._(
            subscription,
            null,
            0,
            const {},
            const [],
            const {},
            error: _errorMessage(error),
          ),
        );
      }
    }
    if (cancelToken.isCancelled) throw cancelToken.cancelError!;
    return previews;
  }

  Future<SubscriptionUpdatePreview> _preview(
    RuleSubscription subscription, {
    bool replaceExisting = true,
    Set<(RuleSubscriptionType, String)>? claimed,
    CancelToken? cancelToken,
  }) async {
    final type = subscription.typeEnum;
    if (!RuleSubscription.isTypeImplemented(type)) {
      throw UnsupportedError('该订阅类型暂未开放');
    }
    final payload = await _fetch(subscription.url, cancelToken: cancelToken);
    final version = payload is Map ? payload['version']?.toString() : null;
    final isBook = type == RuleSubscriptionType.bookSource;
    final sections = <String, List<String>>{
      '新增': [],
      '修改': [],
      '未变化': [],
      '跳过': [],
      '冲突': [],
      '风险提示': [],
    };
    final raw = isBook
        ? _rules(payload)
        : RssSourceCompat.prepareSources(
            switch (payload) {
              {'rss_sources': _} => payload,
              {'sources': final sources} => sources,
              _ => payload,
            },
            onSkipped: (index) =>
                sections['跳过']!.add('第 ${index + 1} 条（非规则条目）'),
          );
    final incoming = <String, Object>{};
    for (final rule in raw) {
      if (rule is! Map<String, dynamic>) {
        throw const FormatException('订阅包含非规则条目');
      }
      final Object source = isBook
          ? BookSource.fromJson(rule)
          : RssSource.fromJson(rule);
      final (url, name) = _identity(source);
      if (url.trim().isEmpty) throw const FormatException('规则缺少来源地址');
      final risks = _risks(_fields(source));
      if (risks.isNotEmpty) {
        sections['风险提示']!.add('$name · $url（${risks.join('、')}）');
      }
      if (incoming.containsKey(url)) {
        sections['冲突']!.add(
          '$name · $url（订阅内重复，采用${replaceExisting ? '最后' : '第一'}一条）',
        );
        sections['跳过']!.add('$name · $url（重复条目）');
        if (!replaceExisting) continue;
      }
      incoming[url] = source;
    }
    if (cancelToken?.isCancelled ?? false) throw cancelToken!.cancelError!;
    final current = await _localSources(isBook, incoming.keys);
    final before = <String, String?>{};
    final writes = <Object>[];
    final keepVariables = <String>{};
    for (final entry in incoming.entries) {
      final (url, name) = _identity(entry.value);
      final label = '$name · $url';
      final fields = _fields(entry.value);
      if (claimed?.contains((type, url)) ?? false) {
        sections['冲突']!.add('$label（本次较早列出的订阅将写入此规则）');
        sections['跳过']!.add(label);
        continue;
      }
      final existing = current[url];
      final oldFields = existing == null ? null : _fields(existing);
      final changed = oldFields == null
          ? null
          : fields.keys
                .where(
                  (key) =>
                      jsonEncode(fields[key]) != jsonEncode(oldFields[key]),
                )
                .toList();
      if (changed == null) {
        sections['新增']!.add(label);
      } else if (changed.isEmpty) {
        sections['未变化']!.add(label);
        continue;
      } else {
        final (_, oldName) = _identity(existing!);
        final detail = '$label（原名称：$oldName；变更字段：${changed.join('、')}）';
        sections['冲突']!.add(
          '$detail${replaceExisting ? '，将覆盖本机规则' : '，保留本机规则'}',
        );
        if (!replaceExisting) {
          sections['跳过']!.add(label);
          continue;
        }
        final keepState = isBook && changed.every(_metadataFields.contains);
        if (keepState) keepVariables.add(url);
        sections['修改']!.add(
          isBook && !keepState ? '$detail · 规则变化，将重置本机运行变量' : detail,
        );
      }
      claimed?.add((type, url));
      before[url] = oldFields == null ? null : jsonEncode(oldFields);
      writes.add(entry.value);
    }
    return SubscriptionUpdatePreview._(
      subscription,
      version,
      raw.length,
      Map.unmodifiable(
        sections.map(
          (key, value) => MapEntry(key, List<String>.unmodifiable(value)),
        ),
      ),
      writes,
      before,
      keepVariables: keepVariables,
    );
  }

  Future<Map<String, Object>> _localSources(
    bool isBook,
    Iterable<String> urls, {
    Transaction? txn,
  }) async {
    final sources = <String, Object>{};
    final list = urls.toList();
    for (var offset = 0; offset < list.length; offset += 500) {
      final end = offset + 500;
      final keys = list.sublist(offset, end < list.length ? end : list.length);
      if (isBook) {
        final batch = txn == null
            ? await _books.getSourcesByUrls(keys)
            : await _books.querySourcesByUrls(txn, keys);
        for (final source in batch) {
          sources[source.bookSourceUrl] = source;
        }
      } else {
        final batch = await _rss.getSourcesByUrls(keys, executor: txn);
        for (final source in batch) {
          sources[source.sourceUrl] = source;
        }
      }
    }
    return sources;
  }

  Future<int> applyPreview(
    SubscriptionUpdatePreview preview, {
    bool automatic = false,
  }) => _refreshCommitLock.synchronized(() async {
    if (preview.error != null) throw StateError(preview.error!);
    final subscription = preview.subscription;
    final isBook = subscription.typeEnum == RuleSubscriptionType.bookSource;
    final writtenBooks = <BookSource>[];
    final committed = await _subscriptions.commitRefresh(
      subscription,
      automatic: automatic,
      version: preview.version,
      ruleCount: preview.ruleCount,
      writeSources: (txn) async {
        final existing = await _localSources(
          isBook,
          preview._before.keys,
          txn: txn,
        );
        for (final entry in preview._before.entries) {
          final source = existing[entry.key];
          if ((source == null ? null : jsonEncode(_fields(source))) !=
              entry.value) {
            throw StateError('本机规则已变更，请重新预览');
          }
        }
        if (preview._writes.isEmpty) return;
        final batch = txn.batch();
        if (isBook) {
          for (final source in preview._writes.cast<BookSource>()) {
            final url = source.bookSourceUrl;
            if (!preview._keepVariables.contains(url)) {
              // New or executable rules start with the publisher's own seed,
              // never the previous script's session or credentials.
              writtenBooks.add(source);
              continue;
            }
            // A request may have finished while the user reviewed the diff.
            // Merge the current state under the same transaction as the write.
            final current = existing[url] as BookSource;
            writtenBooks.add(
              BookSource.fromStorage(
                source.toRuleJson()..['variable'] = current.variableStore,
              ),
            );
          }
          _books.queueBackupSources(batch, writtenBooks);
        } else {
          _rss.queueUpserts(batch, preview._writes.cast<RssSource>());
        }
        await batch.commit(noResult: true);
      },
    );
    if (!committed) throw StateError('订阅已变更，请重新预览');
    if (writtenBooks.isNotEmpty) {
      await SourceEvidence.instance.sourcesChanged(writtenBooks);
      BookSourceChangeNotifier.instance.notifyChanged(
        reason: 'insertOrUpdateBookSources',
      );
    }
    await _saveSummary(subscription, preview.summary, automatic: automatic);
    return preview._writes.length;
  });

  Future<Map<int, int>> updateSubscriptions(
    List<RuleSubscription> subscriptions, {
    bool replaceExisting = true,
  }) async {
    final result = <int, int>{};
    for (final subscription in subscriptions) {
      final SubscriptionUpdatePreview preview;
      try {
        preview = await _preview(
          subscription,
          replaceExisting: replaceExisting,
        );
      } catch (error) {
        final message = _errorMessage(error);
        await _refreshCommitLock.synchronized(() async {
          if (await _subscriptions.recordAutomaticRefreshFailure(
            subscription,
            message,
          )) {
            await _saveSummary(
              subscription,
              '更新失败 · $message',
              automatic: true,
            );
          }
        });
        result[subscription.id] = -1;
        continue;
      }
      try {
        result[subscription.id] = await applyPreview(preview, automatic: true);
      } catch (error) {
        AppLogger.instance.error(
          'Failed to apply automatic subscription update',
          error,
        );
        result[subscription.id] = -1;
      }
    }
    return result;
  }

  static String _errorMessage(Object error) => switch (error) {
    DioException(response: final response?) =>
      '下载失败（HTTP ${response.statusCode}）',
    DioException() => '下载失败，请检查网络连接',
    FormatException() || TypeError() || ArgumentError() => '订阅格式无效，请检查规则内容',
    _ => error.toString(),
  };

  Future<void> _saveSummary(
    RuleSubscription subscription,
    String summary, {
    required bool automatic,
  }) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_summaryKey(subscription), [
        subscription.url,
        '${automatic ? '自动' : '手动'}更新 · $summary',
      ]);
    } catch (error) {
      AppLogger.instance.error(
        'Failed to save subscription update summary',
        error,
      );
    }
  }

  Future<Map<int, String>> getSummaries(
    List<RuleSubscription> subscriptions,
  ) async {
    if (subscriptions.isEmpty) return {};
    try {
      final prefs = await SharedPreferences.getInstance();
      return {
        for (final subscription in subscriptions)
          if (prefs.getStringList(_summaryKey(subscription)) case [
            final url,
            final summary,
          ] when url == subscription.url)
            subscription.id: summary,
      };
    } catch (error) {
      AppLogger.instance.error(
        'Failed to load subscription update summaries',
        error,
      );
      return {};
    }
  }

  Future<void> removeSummary(int id) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('rule_subscription_change_$id');
    } catch (error) {
      AppLogger.instance.error(
        'Failed to remove subscription update summary',
        error,
      );
    }
  }

  static (String, String) _identity(Object source) => switch (source) {
    final BookSource book => (book.bookSourceUrl, book.bookSourceName),
    final RssSource rss => (rss.sourceUrl, rss.sourceName),
    _ => throw StateError('无法识别规则类型'),
  };

  // Only descriptive/order fields can carry local state across a change.
  // New rule fields default to a reset until explicitly classified.
  static const _metadataFields = {
    'bookSourceName',
    'bookSourceGroup',
    'bookSourceComment',
    'variableComment',
    'customOrder',
    'weight',
    'respondTime',
    'lastUpdateTime',
    'enabled',
    'enabledExplore',
  };

  // Use the same projection for preview and stale-preview protection. JS
  // writes `variable` during normal use; it is not a rule revision.
  static Map<String, dynamic> _fields(Object source) => switch (source) {
    final BookSource book => book.toRuleJson()..remove('variable'),
    final RssSource rss => rss.toJson(),
    _ => throw StateError('无法识别规则类型'),
  };

  static Iterable<String> _risks(Map<String, dynamic> fields) sync* {
    bool hasText(Object? value) => value is String && value.trim().isNotEmpty;
    bool hasMarker(Object? value) => switch (value) {
      String() => _scriptMarker.hasMatch(value),
      Map() => value.values.any(hasMarker),
      _ => false,
    };
    if (fields.entries.any(
      (entry) =>
          (const {
                'jsLib',
                'js_lib',
                'loginCheckJs',
                'login_check_js',
                'coverDecodeJs',
                'cover_decode_js',
                'inject_js',
                'should_override_url_loading',
              }.contains(entry.key) &&
              hasText(entry.value)) ||
          hasMarker(entry.value),
    )) {
      yield '含脚本迹象';
    }
    if (const [
      'loginUrl',
      'loginUi',
      'login_url',
      'login_ui',
      'loginCheckJs',
      'login_check_js',
    ].any((key) => hasText(fields[key]))) {
      yield '有登录配置';
    }
  }
}
