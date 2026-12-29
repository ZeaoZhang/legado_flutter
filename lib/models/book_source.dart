import 'dart:convert';

import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/anti_crawler_config.dart';

part 'book_source.g.dart';

@JsonSerializable()
class BookSource {
  // 书源URL
  @JsonKey(name: 'bookSourceUrl')
  final String bookSourceUrl;

  // 书源名称
  @JsonKey(name: 'bookSourceName')
  final String bookSourceName;

  // 书源分组
  @JsonKey(name: 'bookSourceGroup')
  final String? bookSourceGroup;

  // 书源类型
  @JsonKey(name: 'bookSourceType')
  final int bookSourceType;

  // 详情页URL正则
  @JsonKey(name: 'bookUrlPattern')
  final String? bookUrlPattern;

  // 手动排序编号
  @JsonKey(name: 'customOrder')
  final int customOrder;

  // 是否启用 (convert bool to int for SQLite)
  @JsonKey(name: 'enabled', fromJson: _intToBool, toJson: _boolToInt)
  final bool enabled;

  // 启用发现
  @JsonKey(name: 'enabledExplore', fromJson: _intToBool, toJson: _boolToInt)
  final bool enabledExplore;

  // JavaScript库
  @JsonKey(name: 'jsLib')
  final String? jsLib;

  // 启用Cookie Jar
  @JsonKey(name: 'enabledCookieJar', fromJson: _intToBool, toJson: _boolToInt)
  final bool enabledCookieJar;

  // 并发率
  @JsonKey(name: 'concurrentRate')
  final String? concurrentRate;

  // WebView延迟时间(毫秒)，用于等待页面完全加载
  @JsonKey(name: 'webViewDelayTime')
  final int? webViewDelayTime;

  // 排序权重
  final int weight;

  // 响应时间
  @JsonKey(name: 'respondTime')
  final int respondTime;

  // 书源注释
  @JsonKey(name: 'bookSourceComment')
  final String? bookSourceComment;

  // 最后更新时间
  @JsonKey(name: 'lastUpdateTime')
  final int lastUpdateTime;

  // 自定义变量说明
  @JsonKey(name: 'variableComment')
  final String? variableComment;

  // 请求头
  final String? header;

  // 登录URL
  @JsonKey(name: 'loginUrl')
  final String? loginUrl;

  // 登录UI
  @JsonKey(name: 'loginUi')
  final String? loginUi;

  // 登录检查JS
  @JsonKey(name: 'loginCheckJs')
  final String? loginCheckJs;

  // 封面解密JS
  @JsonKey(name: 'coverDecodeJs')
  final String? coverDecodeJs;

  // 搜索地址
  @JsonKey(name: 'searchUrl')
  final String? searchUrl;

  // 发现地址
  @JsonKey(name: 'exploreUrl')
  final String? exploreUrl;

  // 发现筛选规则
  @JsonKey(name: 'exploreScreen')
  final String? exploreScreen;

  // 搜索规则
  @JsonKey(name: 'ruleSearch')
  final SearchRule? ruleSearch;

  // 发现规则
  @JsonKey(name: 'ruleExplore')
  final ExploreRule? ruleExplore;

  // 详情规则
  @JsonKey(name: 'ruleBookInfo')
  final BookInfoRule? ruleBookInfo;

  // 目录规则
  @JsonKey(name: 'ruleToc')
  final TocRule? ruleToc;

  // 正文规则
  @JsonKey(name: 'ruleContent')
  final ContentRule? ruleContent;

  // Cookies for the book source
  final String? cookies;

  // 反爬虫配置 (JSON字符串)
  @JsonKey(name: 'antiCrawlerConfig')
  final String? antiCrawlerConfig;

  bool get useProxy {
    final config = antiCrawlerConfig;
    return config != null &&
        config.isNotEmpty &&
        AntiCrawlerConfig.fromJsonString(config).enableProxy;
  }

  // 变量存储 (用于 jsLib 中的 Get/Put 函数)
  @JsonKey(name: 'variable')
  final String? variableStore;

  // JS stores contain both request state (cursors, chapter IDs, etc.) and
  // overrides for the account or site. Only the latter identify the request.
  static final _identityKey = RegExp(
    r'auth(?!or(?!ization))|token|login|cookie|session|credential|account|user|password|passwd|secret|apikey|accesskey|bearer|header|host|domain|baseurl|endpoint|origin|server|proxy|referer',
    caseSensitive: false,
  );
  static final _separators = RegExp('[-_. ]');

  static String? requestIdentity(String? store) {
    if (store == null || store.isEmpty) return null;
    final Object? variables;
    try {
      variables = jsonDecode(store);
    } on FormatException {
      return store;
    }
    if (variables is! Map<String, dynamic>) return store;
    final keys = variables.keys
        .where((key) => _identityKey.hasMatch(key.replaceAll(_separators, '')))
        .toList();
    if (keys.isEmpty) return null;
    keys.sort();
    return jsonEncode({for (final key in keys) key: variables[key]});
  }

  BookSource({
    required this.bookSourceUrl,
    required this.bookSourceName,
    this.bookSourceGroup,
    this.bookSourceType = 0,
    this.bookUrlPattern,
    this.customOrder = 0,
    this.enabled = true,
    this.enabledExplore = true,
    this.jsLib,
    this.enabledCookieJar = true,
    this.concurrentRate,
    this.webViewDelayTime,
    this.weight = 0,
    this.respondTime = 5000,
    this.bookSourceComment,
    this.lastUpdateTime = 0,
    this.variableComment,
    this.header,
    this.loginUrl,
    this.loginUi,
    this.loginCheckJs,
    this.coverDecodeJs,
    this.searchUrl,
    this.exploreUrl,
    this.exploreScreen,
    this.ruleSearch,
    this.ruleExplore,
    this.ruleBookInfo,
    this.ruleToc,
    this.ruleContent,
    this.cookies,
    this.antiCrawlerConfig,
    this.variableStore,
    bool localVariables = false,
  }) : _localVariables = localVariables;

  /// Safe integer parsing helper
  static int? _parseInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is String) return int.tryParse(value);
    return null;
  }

  /// 归一化书源类型，避免出现 legado 不支持的扩展类型。
  ///
  /// 对齐 legado：仅支持 0/1/2/3。
  /// 历史自定义视频类型 4 统一并入漫画类型 2。
  static int _normalizeBookSourceType(int? type) {
    switch (type) {
      case 0:
      case 1:
      case 2:
      case 3:
        return type!;
      case 4:
        return 2;
      default:
        return 0;
    }
  }

  // Local JS state may include login material. Keep it available to the rule
  // engine, but never copy it into a shared source, web response or AI prompt.
  bool _localVariables;

  factory BookSource.fromStorage(Map<String, dynamic> json) {
    final source = BookSource.fromJson(json);
    source._localVariables = source.variableStore != null;
    return source;
  }

  factory BookSource.fromJson(Map<String, dynamic> json) {
    try {
      // Clean bookSourceUrl before parsing
      if (json.containsKey('bookSourceUrl')) {
        json['bookSourceUrl'] = json['bookSourceUrl']?.toString().trim() ?? '';
      }
      if (json.containsKey('book_source_url')) {
        json['book_source_url'] =
            json['book_source_url']?.toString().trim() ?? '';
      }

      final source = _$BookSourceFromJson(json);
      final normalizedType = _normalizeBookSourceType(source.bookSourceType);

      // 处理旧格式字段
      String? searchUrl = source.searchUrl?.trim();
      SearchRule? ruleSearch = source.ruleSearch;
      BookInfoRule? ruleBookInfo = source.ruleBookInfo;
      TocRule? ruleToc = source.ruleToc;
      ContentRule? ruleContent = source.ruleContent;

      // 如果 searchUrl 为 null 但有 ruleSearchUrl，使用它
      if ((searchUrl == null || searchUrl.isEmpty) &&
          json.containsKey('ruleSearchUrl')) {
        searchUrl = json['ruleSearchUrl']?.toString();
      }

      // 如果 ruleSearch 为 null，尝试从旧格式字段构建
      ruleSearch ??= _parseRuleSearch(json);

      // 如果 ruleBookInfo 为 null，尝试从旧格式字段构建
      ruleBookInfo ??= _parseRuleBookInfo(json);

      // 如果 ruleToc 为 null，尝试从旧格式字段构建
      ruleToc ??= _parseRuleToc(json);

      // 如果 ruleContent 为 null，尝试从旧格式字段构建
      ruleContent ??= _parseRuleContent(json);

      // 如果有任何字段被更新，返回新的副本
      if (searchUrl != source.searchUrl ||
          ruleSearch != source.ruleSearch ||
          ruleBookInfo != source.ruleBookInfo ||
          ruleToc != source.ruleToc ||
          ruleContent != source.ruleContent ||
          normalizedType != source.bookSourceType) {
        return source.copyWith(
          searchUrl: searchUrl,
          ruleSearch: ruleSearch,
          ruleBookInfo: ruleBookInfo,
          ruleToc: ruleToc,
          ruleContent: ruleContent,
          bookSourceType: normalizedType,
        );
      }

      return source;
    } catch (e) {
      // Handle parsing errors by providing defaults for required fields
      return BookSource(
        bookSourceUrl:
            (json['book_source_url']?.toString() ??
                    json['bookSourceUrl']?.toString() ??
                    '')
                .trim(),
        bookSourceName:
            json['book_source_name']?.toString() ??
            json['bookSourceName']?.toString() ??
            'Unknown Source',
        bookSourceGroup:
            json['book_source_group']?.toString() ??
            json['bookSourceGroup']?.toString(),
        bookSourceType: _normalizeBookSourceType(
          _parseInt(json['book_source_type']) ??
              _parseInt(json['bookSourceType']) ??
              0,
        ),
        bookUrlPattern:
            json['book_url_pattern']?.toString() ??
            json['bookUrlPattern']?.toString(),
        customOrder:
            _parseInt(json['custom_order']) ??
            _parseInt(json['customOrder']) ??
            0,
        enabled: _intToBool(json['enabled'] ?? json['enable'] ?? true),
        enabledExplore: _intToBool(
          json['enabled_explore'] ?? json['enabledExplore'] ?? true,
        ),
        jsLib: json['js_lib']?.toString() ?? json['jsLib']?.toString(),
        enabledCookieJar: _intToBool(
          json['enabled_cookie_jar'] ?? json['enabledCookieJar'] ?? true,
        ),
        concurrentRate:
            json['concurrent_rate']?.toString() ??
            json['concurrentRate']?.toString(),
        webViewDelayTime: _parseInt(
          json['web_view_delay_time'] ?? json['webViewDelayTime'],
        ),
        weight: _parseInt(json['weight']) ?? 0,
        respondTime:
            _parseInt(json['respond_time']) ??
            _parseInt(json['respondTime']) ??
            5000,
        bookSourceComment:
            json['book_source_comment']?.toString() ??
            json['bookSourceComment']?.toString(),
        lastUpdateTime:
            _parseInt(json['last_update_time']) ??
            _parseInt(json['lastUpdateTime']) ??
            0,
        variableComment:
            json['variable_comment']?.toString() ??
            json['variableComment']?.toString(),
        header: json['header']?.toString(),
        loginUrl: json['login_url']?.toString() ?? json['loginUrl']?.toString(),
        loginUi: json['login_ui']?.toString() ?? json['loginUi']?.toString(),
        loginCheckJs:
            json['login_check_js']?.toString() ??
            json['loginCheckJs']?.toString(),
        coverDecodeJs:
            json['cover_decode_js']?.toString() ??
            json['coverDecodeJs']?.toString(),
        searchUrl:
            json['search_url']?.toString() ??
            json['searchUrl']?.toString() ??
            json['ruleSearchUrl']?.toString(), // Android 旧格式
        exploreUrl:
            json['explore_url']?.toString() ?? json['exploreUrl']?.toString(),
        exploreScreen:
            json['explore_screen']?.toString() ??
            json['exploreScreen']?.toString(),
        ruleSearch: _parseRuleSearch(json),
        ruleExplore: _parseRuleExplore(json),
        ruleBookInfo: _parseRuleBookInfo(json),
        ruleToc: _parseRuleToc(json),
        ruleContent: _parseRuleContent(json),
        cookies: json['cookies']?.toString(),
        antiCrawlerConfig:
            json['antiCrawlerConfig']?.toString() ??
            json['anti_crawler_config']?.toString(),
        variableStore: json['variable']?.toString(),
      );
    }
  }

  BookSource copyWith({
    String? bookSourceUrl,
    String? bookSourceName,
    String? bookSourceGroup,
    int? bookSourceType,
    String? bookUrlPattern,
    int? customOrder,
    bool? enabled,
    bool? enabledExplore,
    String? jsLib,
    bool? enabledCookieJar,
    String? concurrentRate,
    int? weight,
    int? respondTime,
    String? bookSourceComment,
    int? lastUpdateTime,
    String? variableComment,
    String? header,
    String? loginUrl,
    String? loginUi,
    String? loginCheckJs,
    String? coverDecodeJs,
    String? searchUrl,
    String? exploreUrl,
    String? exploreScreen,
    SearchRule? ruleSearch,
    ExploreRule? ruleExplore,
    BookInfoRule? ruleBookInfo,
    TocRule? ruleToc,
    ContentRule? ruleContent,
    String? cookies,
    String? antiCrawlerConfig,
    String? variableStore,
  }) {
    return BookSource(
      bookSourceUrl: bookSourceUrl ?? this.bookSourceUrl,
      bookSourceName: bookSourceName ?? this.bookSourceName,
      bookSourceGroup: bookSourceGroup ?? this.bookSourceGroup,
      bookSourceType: _normalizeBookSourceType(
        bookSourceType ?? this.bookSourceType,
      ),
      bookUrlPattern: bookUrlPattern ?? this.bookUrlPattern,
      customOrder: customOrder ?? this.customOrder,
      enabled: enabled ?? this.enabled,
      enabledExplore: enabledExplore ?? this.enabledExplore,
      jsLib: jsLib ?? this.jsLib,
      enabledCookieJar: enabledCookieJar ?? this.enabledCookieJar,
      concurrentRate: concurrentRate ?? this.concurrentRate,
      webViewDelayTime: webViewDelayTime,
      weight: weight ?? this.weight,
      respondTime: respondTime ?? this.respondTime,
      bookSourceComment: bookSourceComment ?? this.bookSourceComment,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
      variableComment: variableComment ?? this.variableComment,
      header: header ?? this.header,
      loginUrl: loginUrl ?? this.loginUrl,
      loginUi: loginUi ?? this.loginUi,
      loginCheckJs: loginCheckJs ?? this.loginCheckJs,
      coverDecodeJs: coverDecodeJs ?? this.coverDecodeJs,
      searchUrl: searchUrl ?? this.searchUrl,
      exploreUrl: exploreUrl ?? this.exploreUrl,
      exploreScreen: exploreScreen ?? this.exploreScreen,
      ruleSearch: ruleSearch ?? this.ruleSearch,
      ruleExplore: ruleExplore ?? this.ruleExplore,
      ruleBookInfo: ruleBookInfo ?? this.ruleBookInfo,
      ruleToc: ruleToc ?? this.ruleToc,
      ruleContent: ruleContent ?? this.ruleContent,
      cookies: cookies ?? this.cookies,
      antiCrawlerConfig: antiCrawlerConfig ?? this.antiCrawlerConfig,
      variableStore: variableStore ?? this.variableStore,
      localVariables: _localVariables,
    );
  }

  static SearchRule? _parseRuleSearch(Map<String, dynamic> json) {
    try {
      // 首先尝试新格式（ruleSearch 对象）
      final data = json['rule_search'] ?? json['ruleSearch'];
      if (data != null && data is Map<String, dynamic>) {
        return SearchRule.fromJson(data);
      }

      // 如果没有 ruleSearch 对象，尝试 Android 旧格式（单独的 ruleSearchXxx 字段）
      // 检查是否有旧格式的字段
      if (json.containsKey('ruleSearchList') ||
          json.containsKey('ruleSearchName') ||
          json.containsKey('ruleSearchAuthor')) {
        // 从旧格式字段构建 SearchRule 对象
        return SearchRule(
          bookList: json['ruleSearchList']?.toString(),
          name: json['ruleSearchName']?.toString(),
          author: json['ruleSearchAuthor']?.toString(),
          kind: json['ruleSearchKind']?.toString(),
          intro:
              json['ruleSearchIntroduce']?.toString() ??
              json['ruleSearchIntro']?.toString(),
          coverUrl: json['ruleSearchCoverUrl']?.toString(),
          bookUrl:
              json['ruleSearchNoteUrl']?.toString() ??
              json['ruleSearchUrl']?.toString(),
          lastChapter: json['ruleSearchLastChapter']?.toString(),
          wordCount: json['ruleSearchWordCount']?.toString(),
        );
      }
    } catch (e) {
      // Ignore parse errors
    }
    return null;
  }

  static ExploreRule? _parseRuleExplore(Map<String, dynamic> json) {
    try {
      final data = json['rule_explore'] ?? json['ruleExplore'];
      if (data != null && data is Map<String, dynamic>) {
        return ExploreRule.fromJson(data);
      }
    } catch (e) {
      // Ignore parse errors
    }
    return null;
  }

  static BookInfoRule? _parseRuleBookInfo(Map<String, dynamic> json) {
    try {
      // 首先尝试新格式
      final data = json['rule_book_info'] ?? json['ruleBookInfo'];
      if (data != null && data is Map<String, dynamic>) {
        return BookInfoRule.fromJson(data);
      }

      // 如果没有 ruleBookInfo 对象，尝试 Android 旧格式
      if (json.containsKey('ruleBookName') ||
          json.containsKey('ruleBookAuthor')) {
        return BookInfoRule(
          name: json['ruleBookName']?.toString(),
          author: json['ruleBookAuthor']?.toString(),
          kind: json['ruleBookKind']?.toString(),
          intro: json['ruleIntroduce']?.toString(),
          coverUrl: json['ruleCoverUrl']?.toString(),
          tocUrl: json['ruleChapterUrl']?.toString(),
          wordCount: json['ruleBookWordCount']?.toString(),
          lastChapter: json['ruleBookLastChapter']?.toString(),
        );
      }
    } catch (e) {
      // Ignore parse errors
    }
    return null;
  }

  static TocRule? _parseRuleToc(Map<String, dynamic> json) {
    try {
      // 首先尝试新格式
      final data = json['rule_toc'] ?? json['ruleToc'];
      if (data != null && data is Map<String, dynamic>) {
        return TocRule.fromJson(data);
      }

      // 如果没有 ruleToc 对象，尝试 Android 旧格式
      if (json.containsKey('ruleChapterList') ||
          json.containsKey('ruleChapterName')) {
        return TocRule(
          chapterList: json['ruleChapterList']?.toString(),
          chapterName: json['ruleChapterName']?.toString(),
          chapterUrl: json['ruleContentUrl']?.toString(),
        );
      }
    } catch (e) {
      // Ignore parse errors
    }
    return null;
  }

  static ContentRule? _parseRuleContent(Map<String, dynamic> json) {
    try {
      // 首先尝试新格式
      final data = json['rule_content'] ?? json['ruleContent'];
      if (data != null && data is Map<String, dynamic>) {
        return ContentRule.fromJson(data);
      }

      // 如果没有 ruleContent 对象，尝试 Android 旧格式
      if (json.containsKey('ruleBookContent')) {
        return ContentRule(content: json['ruleBookContent']?.toString());
      }
    } catch (e) {
      // Ignore parse errors
    }
    return null;
  }

  Map<String, dynamic> toRuleJson() => _$BookSourceToJson(this);

  Map<String, dynamic> toJson() {
    final fields = toRuleJson();
    if (_localVariables) fields['variable'] = null;
    return fields;
  }

  @override
  String toString() {
    return 'BookSource(name: $bookSourceName, url: $bookSourceUrl)';
  }

  // Helper functions for boolean conversion
  static bool _intToBool(dynamic value) {
    if (value == null) return true; // Default to enabled
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      final intValue = int.tryParse(value);
      return intValue == 1;
    }
    return true; // Default fallback
  }

  static int _boolToInt(bool value) => value ? 1 : 0;
}

@JsonSerializable()
class SearchRule {
  // 校验关键字
  @JsonKey(name: 'checkKeyWord')
  final String? checkKeyWord;

  @JsonKey(name: 'bookList')
  final String? bookList;

  final String? name;
  final String? author;
  final String? kind;
  final String? intro;
  @JsonKey(name: 'coverUrl')
  final String? coverUrl;
  @JsonKey(name: 'bookUrl')
  final String? bookUrl;
  @JsonKey(name: 'lastChapter')
  final String? lastChapter;
  @JsonKey(name: 'updateTime')
  final String? updateTime;
  @JsonKey(name: 'wordCount')
  final String? wordCount;

  SearchRule({
    this.checkKeyWord,
    this.bookList,
    this.name,
    this.author,
    this.kind,
    this.intro,
    this.coverUrl,
    this.bookUrl,
    this.lastChapter,
    this.updateTime,
    this.wordCount,
  });

  factory SearchRule.fromJson(Map<String, dynamic> json) =>
      _$SearchRuleFromJson(json);

  Map<String, dynamic> toJson() => _$SearchRuleToJson(this);
}

@JsonSerializable()
class ExploreRule {
  @JsonKey(name: 'bookList')
  final String? bookList;

  final String? name;
  final String? author;
  final String? kind;
  final String? intro;
  @JsonKey(name: 'coverUrl')
  final String? coverUrl;
  @JsonKey(name: 'bookUrl')
  final String? bookUrl;
  @JsonKey(name: 'lastChapter')
  final String? lastChapter;
  @JsonKey(name: 'updateTime')
  final String? updateTime;
  @JsonKey(name: 'wordCount')
  final String? wordCount;

  ExploreRule({
    this.bookList,
    this.name,
    this.author,
    this.kind,
    this.intro,
    this.coverUrl,
    this.bookUrl,
    this.lastChapter,
    this.updateTime,
    this.wordCount,
  });

  factory ExploreRule.fromJson(Map<String, dynamic> json) =>
      _$ExploreRuleFromJson(json);

  Map<String, dynamic> toJson() => _$ExploreRuleToJson(this);
}

@JsonSerializable()
class BookInfoRule {
  final String? init;
  final String? name;
  final String? author;
  final String? kind;
  final String? intro;
  @JsonKey(name: 'coverUrl')
  final String? coverUrl;
  @JsonKey(name: 'tocUrl')
  final String? tocUrl;
  @JsonKey(name: 'wordCount')
  final String? wordCount;
  @JsonKey(name: 'lastChapter')
  final String? lastChapter;
  @JsonKey(name: 'updateTime')
  final String? updateTime;
  @JsonKey(name: 'canReName')
  final String? canReName;
  @JsonKey(name: 'downloadUrls')
  final String? downloadUrls;

  BookInfoRule({
    this.init,
    this.name,
    this.author,
    this.kind,
    this.intro,
    this.coverUrl,
    this.tocUrl,
    this.wordCount,
    this.lastChapter,
    this.updateTime,
    this.canReName,
    this.downloadUrls,
  });

  factory BookInfoRule.fromJson(Map<String, dynamic> json) =>
      _$BookInfoRuleFromJson(json);

  Map<String, dynamic> toJson() => _$BookInfoRuleToJson(this);
}

@JsonSerializable()
class TocRule {
  @JsonKey(name: 'preUpdateJs')
  final String? preUpdateJs;
  @JsonKey(name: 'chapterList')
  final String? chapterList;
  @JsonKey(name: 'chapterName')
  final String? chapterName;
  @JsonKey(name: 'chapterUrl')
  final String? chapterUrl;
  @JsonKey(name: 'formatJs')
  final String? formatJs;
  @JsonKey(name: 'isVolume')
  final String? isVolume;
  @JsonKey(name: 'isVip')
  final String? isVip;
  @JsonKey(name: 'isPay')
  final String? isPay;
  @JsonKey(name: 'updateTime')
  final String? updateTime;
  @JsonKey(name: 'nextTocUrl')
  final String? nextTocUrl;

  TocRule({
    this.preUpdateJs,
    this.chapterList,
    this.chapterName,
    this.chapterUrl,
    this.formatJs,
    this.isVolume,
    this.isVip,
    this.isPay,
    this.updateTime,
    this.nextTocUrl,
  });

  factory TocRule.fromJson(Map<String, dynamic> json) =>
      _$TocRuleFromJson(json);

  Map<String, dynamic> toJson() => _$TocRuleToJson(this);
}

@JsonSerializable()
class ContentRule {
  final String? content;
  final String? title;
  @JsonKey(name: 'nextContentUrl')
  final String? nextContentUrl;
  @JsonKey(name: 'webJs')
  final String? webJs;
  @JsonKey(name: 'sourceRegex')
  final String? sourceRegex;
  @JsonKey(name: 'replaceRegex')
  final String? replaceRegex;
  @JsonKey(name: 'imageStyle')
  final String? imageStyle;
  @JsonKey(name: 'imageDecode')
  final String? imageDecode;
  @JsonKey(name: 'payAction')
  final String? payAction;

  ContentRule({
    this.content,
    this.title,
    this.nextContentUrl,
    this.webJs,
    this.sourceRegex,
    this.replaceRegex,
    this.imageStyle,
    this.imageDecode,
    this.payAction,
  });

  factory ContentRule.fromJson(Map<String, dynamic> json) =>
      _$ContentRuleFromJson(json);

  Map<String, dynamic> toJson() => _$ContentRuleToJson(this);
}

/// 轻量级书源模型，用于搜索列表等不需要规则/脚本字段的场景
///
/// 对齐 Android 的 BookSourcePart DatabaseView
class BookSourcePart {
  final String bookSourceUrl;
  final String bookSourceName;
  final String? bookSourceGroup;
  final int bookSourceType;
  final String? bookUrlPattern;
  final bool enabled;
  final bool enabledExplore;
  final int weight;
  final int respondTime;
  final String? searchUrl;
  final String? exploreUrl;
  final int customOrder;
  final String? bookSourceComment;

  const BookSourcePart({
    required this.bookSourceUrl,
    required this.bookSourceName,
    this.bookSourceGroup,
    this.bookSourceType = 0,
    this.bookUrlPattern,
    this.enabled = true,
    this.enabledExplore = true,
    this.weight = 0,
    this.respondTime = 5000,
    this.searchUrl,
    this.exploreUrl,
    this.customOrder = 0,
    this.bookSourceComment,
  });

  factory BookSourcePart.fromBookSource(BookSource source) => BookSourcePart(
    bookSourceUrl: source.bookSourceUrl,
    bookSourceName: source.bookSourceName,
    bookSourceGroup: source.bookSourceGroup,
    bookSourceType: source.bookSourceType,
    bookUrlPattern: source.bookUrlPattern,
    enabled: source.enabled,
    enabledExplore: source.enabledExplore,
    weight: source.weight,
    respondTime: source.respondTime,
    searchUrl: source.searchUrl,
    exploreUrl: source.exploreUrl,
    customOrder: source.customOrder,
    bookSourceComment: source.bookSourceComment,
  );
}
