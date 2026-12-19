import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef SourceEvidenceSummary = ({
  String label,
  String details,
  int rank,
  String state,
});

enum _Stage {
  search('搜索', '搜到'),
  toc('目录', '目录可开'),
  content('正文', '最近读通');

  const _Stage(this.nameInUi, this.successLabel);
  final String nameInUi;
  final String successLabel;
}

class SourceEvidence {
  SourceEvidence({DateTime Function()? clock}) : _clock = clock ?? DateTime.now;

  static final instance = SourceEvidence();
  static const _storageKey = 'source_evidence_v1';
  static const _maxSources = 2048;
  static const _maxBooks = 16;
  static const _recent = Duration(days: 7);
  static const _reasons = {'需登录', '请求超时', '网络错误', '解析失败', '配置错误', '请求失败'};

  final DateTime Function() _clock;
  final _sources = <String, _SourceRecord>{};
  final _versionByInstance = Expando<String>();
  final _sourceKeyByInstance = Expando<String>();
  final _knownVersions = <String, String?>{};
  Future<void>? _loading;
  bool _loaded = false;
  SharedPreferences? _prefs;
  Timer? _timer;
  Future<void>? _writing;

  Future<void> load() => _loaded ? Future.value() : _loading ??= _restore();

  Future<void> _restore() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _prefs = prefs;
      final raw = prefs.getString(_storageKey);
      if (raw == null) return;
      final stored = jsonDecode(raw) as Map<String, dynamic>;
      for (final entry in stored.entries.skip(
        stored.length > _maxSources ? stored.length - _maxSources : 0,
      )) {
        _sources[entry.key] = _SourceRecord.restore(
          entry.value as Map<String, dynamic>,
        );
      }
    } on Exception {
      // Local evidence is optional and can be rebuilt through normal use.
    } on FlutterError {
      // The online engine can also run without a Flutter binding.
    } on TypeError {
      _sources.clear();
    } on RangeError {
      _sources.clear();
    } finally {
      _loaded = true;
    }
  }

  void recordSearch(
    BookSource source,
    Iterable<String> bookUrls, {
    String? failure,
  }) {
    final bookKeys = <String>{};
    if (failure == null) {
      for (final url in bookUrls) {
        if (url.trim().isEmpty) continue;
        bookKeys.add(_digest(url));
        if (bookKeys.length == _maxBooks) break;
      }
    }
    _record(
      source,
      _Stage.search,
      bookKeys,
      failure: failure,
      noMatch: bookKeys.isEmpty && failure == null,
    );
  }

  void recordToc(BookSource source, String bookUrl, {String? failure}) =>
      _recordBook(source, _Stage.toc, bookUrl, failure: failure);

  void recordContent(
    BookSource source,
    String bookUrl,
    String chapterUrl, {
    String? failure,
  }) => _recordBook(
    source,
    _Stage.content,
    bookUrl,
    chapterKey: _digest(chapterUrl),
    failure: failure,
  );

  void _recordBook(
    BookSource source,
    _Stage stage,
    String bookUrl, {
    String? chapterKey,
    String? failure,
  }) {
    if (bookUrl.trim().isEmpty) return;
    _record(
      source,
      stage,
      [_digest(bookUrl)],
      chapterKey: chapterKey,
      failure: failure,
    );
  }

  void _record(
    BookSource source,
    _Stage stage,
    Iterable<String> bookKeys, {
    String? failure,
    String? chapterKey,
    bool noMatch = false,
  }) {
    final at = _clock().millisecondsSinceEpoch;
    final key = _sourceKey(source);
    final version = _version(source);
    final reason = failure == null
        ? null
        : _reasons.contains(failure)
        ? failure
        : '请求失败';
    void apply() {
      if (_knownVersions.containsKey(key) && _knownVersions[key] != version) {
        return;
      }
      final old = _sources.remove(key);
      final record = old?.version == version ? old! : _SourceRecord(version);
      _sources[key] = record;
      if (_sources.length > _maxSources) _sources.remove(_sources.keys.first);
      record.stages[stage.index].record(at, reason, noMatch, chapterKey);
      for (final bookKey in bookKeys) {
        final book = record.books.remove(bookKey) ?? _newStages();
        record.books[bookKey] = book;
        book[stage.index].record(at, reason, noMatch, chapterKey);
        if (record.books.length > _maxBooks) {
          record.books.remove(record.books.keys.first);
        }
      }
      _scheduleWrite();
    }

    if (_loaded) {
      apply();
    } else {
      unawaited(load().then((_) => apply()));
    }
  }

  SourceEvidenceSummary summary(BookSource source, {String? bookUrl}) {
    const unknown = (state: '未验证', label: '未验证', details: '暂无对应的在线证据', rank: 0);
    final record = _sources[_sourceKey(source)];
    if (record == null || record.version != _version(source)) return unknown;
    final stages = bookUrl == null
        ? record.stages
        : record.books[_digest(bookUrl)];
    if (stages == null) return unknown;
    final cutoff = _clock().subtract(_recent).millisecondsSinceEpoch;
    final details = <String>[];
    int? latestFailure;
    String? problem;
    var rank = 0;
    for (final stage in _Stage.values) {
      final event = stages[stage.index];
      final success = event.success;
      final failureAt = event.failureAt;
      if (success != null) {
        details.add('${stage.nameInUi}上次成功 ${_formatTime(success)}');
        if (success >= cutoff) rank = stage.index + 1;
      }
      if (event.noMatchAt case final int noMatchAt) {
        if (success == null || noMatchAt >= success) {
          details.add('搜索无命中 ${_formatTime(noMatchAt)}');
        }
      }
      if (failureAt != null) {
        details.add(
          '${stage.nameInUi}${event.failure} ${_formatTime(failureAt)}',
        );
        if (failureAt >= cutoff &&
            (latestFailure == null || failureAt >= latestFailure)) {
          latestFailure = failureAt;
          problem = event.failure;
        }
      }
    }
    if (problem != null) {
      final state = problem == '需登录' ? problem : '待检查';
      return (
        state: state,
        label: state,
        details: details.join(' · '),
        rank: 0,
      );
    }
    final state = rank == 0
        ? unknown.state
        : _Stage.values[rank - 1].successLabel;
    return (
      state: state,
      label: rank == 3 && bookUrl != null ? '曾读通某章' : state,
      details: details.isEmpty ? unknown.details : details.join(' · '),
      rank: rank,
    );
  }

  /// A delayed save cannot supersede an intervening configuration change.
  /// Progress-only writes never touch the evidence store or the rule catalog.
  Future<void> variablesSaved(BookSource source, String updated) async {
    await load();
    final key = _sourceKey(source);
    if (_knownVersions.containsKey(key) &&
        _knownVersions[key] != _version(source)) {
      return;
    }
    await _replaceVersions([source.copyWith(variableStore: updated)]);
  }

  Future<void> sourcesChanged(Iterable<BookSource> sources) async {
    if (sources.isEmpty) return;
    await load();
    await _replaceVersions(sources);
  }

  Future<void> _replaceVersions(Iterable<BookSource> sources) async {
    var changed = false;
    for (final source in sources) {
      final key = _sourceKey(source);
      final version = _version(source);
      _rememberVersion(key, version);
      if (_sources[key] case final _SourceRecord record
          when record.version != version) {
        _sources.remove(key);
        changed = true;
      }
    }
    if (changed) await flush();
  }

  Future<void> removeSources(Iterable<String> sourceUrls) async {
    await load();
    var changed = false;
    for (final url in sourceUrls) {
      final key = _digest(url);
      _rememberVersion(key, null);
      changed = _sources.remove(key) != null || changed;
    }
    if (changed) await flush();
  }

  Future<void> clear(Iterable<String> deletedUrls) async {
    await load();
    for (final key in _knownVersions.keys.toList()) {
      _knownVersions[key] = null;
    }
    for (final key in _sources.keys) {
      _rememberVersion(key, null);
    }
    for (final url in deletedUrls) {
      _rememberVersion(_digest(url), null);
    }
    _sources.clear();
    await flush();
  }

  void _rememberVersion(String key, String? version) {
    _knownVersions.remove(key);
    _knownVersions[key] = version;
    if (_knownVersions.length > _maxSources) {
      _knownVersions.remove(_knownVersions.keys.first);
    }
  }

  void _scheduleWrite() {
    if (_prefs != null) {
      _timer ??= Timer(
        const Duration(milliseconds: 500),
        () => unawaited(flush()),
      );
    }
  }

  Future<void> flush() {
    _timer?.cancel();
    _timer = null;
    final prefs = _prefs;
    if (prefs == null) return Future.value();
    final previous = _writing;
    Future<void> write() async {
      if (previous != null) await previous;
      try {
        await prefs.setString(_storageKey, jsonEncode(_sources));
      } on Exception {
        // A failed evidence write must not fail reading or editing a source.
      }
    }

    final operation = _writing = write();
    return operation.whenComplete(() {
      if (identical(_writing, operation)) _writing = null;
    });
  }

  String _sourceKey(BookSource source) =>
      _sourceKeyByInstance[source] ??= _digest(source.bookSourceUrl);

  String _version(BookSource source) => _versionByInstance[source] ??= _digest(
    jsonEncode([
      source.lastUpdateTime,
      source.bookSourceType,
      source.bookUrlPattern,
      source.jsLib,
      source.header,
      source.loginUrl,
      source.loginUi,
      source.loginCheckJs,
      source.enabledCookieJar,
      source.cookies,
      source.antiCrawlerConfig,
      BookSource.requestIdentity(source.variableStore),
      source.concurrentRate,
      source.webViewDelayTime,
      source.searchUrl,
      source.exploreUrl,
      source.exploreScreen,
      source.ruleSearch,
      source.ruleExplore,
      source.ruleBookInfo,
      source.ruleToc,
      source.ruleContent,
    ]),
  );

  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();
  static String _formatTime(int value) =>
      DateTime.fromMillisecondsSinceEpoch(value).toString().substring(0, 16);
}

List<_StageRecord> _newStages() =>
    List.generate(_Stage.values.length, (_) => _StageRecord());

class _SourceRecord {
  _SourceRecord(this.version) : stages = _newStages();

  _SourceRecord.restore(Map<String, dynamic> raw)
    : version = raw['version'] as String,
      stages = _restoreStages(raw['stages'] as List<dynamic>) {
    final storedBooks = raw['books'] as Map<String, dynamic>;
    for (final entry in storedBooks.entries.skip(
      storedBooks.length > SourceEvidence._maxBooks
          ? storedBooks.length - SourceEvidence._maxBooks
          : 0,
    )) {
      books[entry.key] = _restoreStages(entry.value as List<dynamic>);
    }
  }

  final String version;
  final List<_StageRecord> stages;
  final books = <String, List<_StageRecord>>{};

  static List<_StageRecord> _restoreStages(List<dynamic> raw) => List.generate(
    _Stage.values.length,
    (index) => _StageRecord.restore(raw[index] as List<dynamic>),
  );

  Map<String, Object> toJson() => {
    'version': version,
    'stages': stages,
    'books': books,
  };
}

class _StageRecord {
  _StageRecord();
  _StageRecord.restore(List<dynamic> raw)
    : success = raw[0] as int?,
      failureAt = raw[1] as int?,
      failure = raw[2] as String?,
      noMatchAt = raw[3] as int?,
      chapterKey = raw[4] as String?;

  int? success;
  int? failureAt;
  String? failure;
  int? noMatchAt;
  String? chapterKey;

  void record(int at, String? reason, bool noMatch, String? chapter) {
    if (noMatch) {
      noMatchAt = at;
    } else if (reason != null) {
      failureAt = at;
      failure = reason;
    } else {
      success = at;
      failureAt = null;
      failure = null;
      chapterKey = chapter;
    }
  }

  List<Object?> toJson() => [
    success,
    failureAt,
    failure,
    noMatchAt,
    chapterKey,
  ];
}
