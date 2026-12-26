import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/book_source_groups.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';

/// Local eligibility only. A search URL may return details directly; do not
/// require a separate parser, recent success, or a connectivity check.
class SearchCandidates {
  final List<BookSource> sources;
  final int enabledCount;
  final String title;
  final String explanation;
  int get count => sources.length;
  Set<String> get urls => sources.map((s) => s.bookSourceUrl).toSet();

  final int _revision;
  bool get isCurrent => _revision == BookSourceChangeNotifier.instance.revision;

  // Compare the rule as well as the source ID: an edit may send the same
  // keyword to another host or replace a request-building script.
  static String fingerprint(BookSource source) => sha256
      .convert(
        utf8.encode(
          jsonEncode([
            source.bookSourceUrl,
            source.searchUrl,
            source.ruleSearch,
            source.jsLib,
            source.header,
            source.loginUrl,
            source.loginCheckJs,
            source.ruleBookInfo,
            source.bookSourceType,
            source.bookSourceGroup,
            source.enabledCookieJar,
            source.antiCrawlerConfig,
            source.webViewDelayTime,
            BookSource.requestIdentity(source.variableStore),
          ]),
        ),
      )
      .toString();

  late final Map<String, String> fingerprints = {
    for (final source in sources) source.bookSourceUrl: fingerprint(source),
  };

  /// Show only origins, never credentials, request parameters or script text.
  /// This is deliberately static: preview must not execute a rule.
  static String destination(BookSource source) {
    final raw = source.searchUrl?.trim() ?? '';
    final dynamicRule = RegExp(
      r'@js:|<js>|\{\{(?!\s*(?:key|keyword|searchKey|page)\s*\}\})|["\x27]js["\x27]\s*:',
      caseSensitive: false,
    );
    final scripted =
        dynamicRule.hasMatch(raw) ||
        source.jsLib?.trim().isNotEmpty == true ||
        dynamicRule.hasMatch(source.header ?? '') ||
        (source.ruleSearch != null &&
            dynamicRule.hasMatch(jsonEncode(source.ruleSearch)));
    const unknown = '动态地址 · 无法预先确定目标网站';
    final address = raw
        .split(RegExp(r',\s*\{|@js:|<js>', caseSensitive: false))
        .first
        .trim();
    if (address.isEmpty || address.startsWith('{{')) return unknown;
    final authority = RegExp(
      r'^(?:https?:)?//([^/?#]*)',
      caseSensitive: false,
    ).firstMatch(address)?.group(1);
    if (authority != null && RegExp(r'[{}<>\\]').hasMatch(authority)) {
      return unknown;
    }
    final relative = Uri.tryParse(address);
    if (relative == null) return unknown;
    final base = Uri.tryParse(source.bookSourceUrl.split('#').first);
    final uri = relative.hasScheme ? relative : base?.resolveUri(relative);
    if (uri == null ||
        uri.host.isEmpty ||
        !(uri.isScheme('https') || uri.isScheme('http'))) {
      return unknown;
    }
    return scripted ? '${uri.origin} · 动态脚本可能访问其他网站' : uri.origin;
  }

  SearchCandidates._(
    this.sources,
    this.enabledCount,
    this.title,
    this.explanation,
    this._revision,
  );

  static Future<SearchCandidates> load(
    BookSearchOptions options, {
    BookSourceRepository? repository,
  }) async {
    final revision = BookSourceChangeNotifier.instance.revision;
    final all = await (repository ?? BookSourceRepository())
        .getAllBookSources();
    return SearchCandidates.select(all, options, revision: revision);
  }

  factory SearchCandidates.select(
    Iterable<BookSource> all,
    BookSearchOptions options, {
    int? revision,
  }) {
    final seen = <String>{};
    final selected = <BookSource>[];
    final single = options.scope == SearchScope.singleSource;
    final urls = options.sourceUrls?.toSet();
    final groups =
        (options.groupNames ??
                [if (options.groupName != null) options.groupName!])
            .map((g) => g.trim().toLowerCase())
            .where((g) => g.isNotEmpty)
            .toSet();
    var enabled = 0, excluded = 0, disabled = 0, missing = 0, wrongType = 0;
    for (final source in all) {
      final url = source.bookSourceUrl;
      if (!seen.add(url)) continue;
      if (source.enabled) enabled++;
      final included = switch (options.scope) {
        SearchScope.all => true,
        SearchScope.singleSource => url.isNotEmpty && url == options.sourceUrl,
        SearchScope.customList when options.groupNames == null =>
          urls?.contains(url) == true,
        _ => sourceGroupNames(
          source.bookSourceGroup,
        ).any((name) => groups.contains(sourceGroupKey(name))),
      };
      if (!included) {
        excluded++;
      } else if (!single && !source.enabled) {
        disabled++;
      } else if (source.searchUrl?.trim().isNotEmpty != true) {
        missing++;
      } else if (options.sourceType != null &&
          options.sourceType!.value != source.bookSourceType) {
        wrongType++;
      } else {
        selected.add(source);
      }
    }
    final counts = [
      if (disabled > 0) '已停用 $disabled',
      if (missing > 0) '无搜索地址 $missing',
      if (wrongType > 0) '类型不符 $wrongType',
      if (excluded > 0) '范围外 $excluded',
      if (single && selected.isNotEmpty && !selected.first.enabled)
        '仅调试指定的停用书源',
    ];
    final title = switch (selected.length) {
      > 0 => '配置可搜 · 未验证',
      _ when single && seen.length == excluded => '指定书源不存在，请重选',
      _ when seen.isEmpty => '还没有添加书源',
      _ when seen.length == excluded => '所选范围已空，请重新选择',
      _ when disabled + excluded == seen.length => '范围内书源已全部停用',
      _ when wrongType > 0 => '没有符合所选类型的书源',
      _ => '没有可用的搜索地址',
    };
    final explanation = [
      if (selected.isEmpty) ...[
        title,
        if (seen.isEmpty)
          '导入可信网站的规则后，才能在线搜书。'
        else if (excluded != seen.length)
          '请在书源管理中检查配置、启用书源或更换范围。',
      ],
      ...counts,
    ].join(' · ');
    return SearchCandidates._(
      selected,
      enabled,
      title,
      explanation,
      revision ?? BookSourceChangeNotifier.instance.revision,
    );
  }
}
