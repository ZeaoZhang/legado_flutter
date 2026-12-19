import 'package:json_annotation/json_annotation.dart';

part 'rss_source.g.dart';

@JsonSerializable()
class RssSource {
  // 源URL（主键）
  @JsonKey(name: 'source_url')
  final String sourceUrl;

  // 源名称
  @JsonKey(name: 'source_name')
  final String sourceName;

  // 源图标
  @JsonKey(name: 'source_icon')
  final String sourceIcon;

  // 源分组
  @JsonKey(name: 'source_group')
  final String? sourceGroup;

  // 源注释
  @JsonKey(name: 'source_comment')
  final String? sourceComment;

  // 是否启用 (convert bool to int for SQLite)
  @JsonKey(fromJson: _intToBool, toJson: _boolToInt)
  final bool enabled;

  // 自定义变量说明
  @JsonKey(name: 'variable_comment')
  final String? variableComment;

  // JavaScript库
  @JsonKey(name: 'js_lib')
  final String? jsLib;

  // 启用Cookie Jar (convert bool to int for SQLite)
  @JsonKey(name: 'enabled_cookie_jar', fromJson: _intToBool, toJson: _boolToInt)
  final bool enabledCookieJar;

  // 并发率
  @JsonKey(name: 'concurrent_rate')
  final String? concurrentRate;

  // 请求头
  final String? header;

  // 登录地址
  @JsonKey(name: 'login_url')
  final String? loginUrl;

  // 登录UI
  @JsonKey(name: 'login_ui')
  final String? loginUi;

  // 登录检测JavaScript
  @JsonKey(name: 'login_check_js')
  final String? loginCheckJs;

  // 封面解密JavaScript
  @JsonKey(name: 'cover_decode_js')
  final String? coverDecodeJs;

  // 分类URL
  @JsonKey(name: 'sort_url')
  final String? sortUrl;

  // 是否单URL源 (convert bool to int for SQLite)
  @JsonKey(name: 'single_url', fromJson: _intToBool, toJson: _boolToInt)
  final bool singleUrl;

  // 列表样式 (0,1,2)
  @JsonKey(name: 'article_style')
  final int articleStyle;

  // 列表规则
  @JsonKey(name: 'rule_articles')
  final String? ruleArticles;

  // 下一页规则
  @JsonKey(name: 'rule_next_page')
  final String? ruleNextPage;

  // 标题规则
  @JsonKey(name: 'rule_title')
  final String? ruleTitle;

  // 发布日期规则
  @JsonKey(name: 'rule_pub_date')
  final String? rulePubDate;

  // 描述规则
  @JsonKey(name: 'rule_description')
  final String? ruleDescription;

  // 图片规则
  @JsonKey(name: 'rule_image')
  final String? ruleImage;

  // 链接规则
  @JsonKey(name: 'rule_link')
  final String? ruleLink;

  // 正文规则
  @JsonKey(name: 'rule_content')
  final String? ruleContent;

  // 正文URL白名单
  @JsonKey(name: 'content_whitelist')
  final String? contentWhitelist;

  // 正文URL黑名单
  @JsonKey(name: 'content_blacklist')
  final String? contentBlacklist;

  // 跳转URL拦截
  @JsonKey(name: 'should_override_url_loading')
  final String? shouldOverrideUrlLoading;

  // WebView样式
  final String? style;

  // 启用JavaScript (convert bool to int for SQLite)
  @JsonKey(name: 'enable_js', fromJson: _intToBool, toJson: _boolToInt)
  final bool enableJs;

  // 使用BaseUrl加载 (convert bool to int for SQLite)
  @JsonKey(name: 'load_with_base_url', fromJson: _intToBool, toJson: _boolToInt)
  final bool loadWithBaseUrl;

  // 注入JavaScript
  @JsonKey(name: 'inject_js')
  final String? injectJs;

  // 内容渲染模式：0=自动原生优先, 1=强制 WebView, 2=强制原生解析
  @JsonKey(name: 'content_render_mode')
  final int contentRenderMode;

  // 最后更新时间
  @JsonKey(name: 'last_update_time')
  final int lastUpdateTime;

  // 自定义排序
  @JsonKey(name: 'custom_order')
  final int customOrder;

  const RssSource({
    this.sourceUrl = '',
    this.sourceName = '',
    this.sourceIcon = '',
    this.sourceGroup,
    this.sourceComment,
    this.enabled = true,
    this.variableComment,
    this.jsLib,
    this.enabledCookieJar = true,
    this.concurrentRate,
    this.header,
    this.loginUrl,
    this.loginUi,
    this.loginCheckJs,
    this.coverDecodeJs,
    this.sortUrl,
    this.singleUrl = false,
    this.articleStyle = 0,
    this.ruleArticles,
    this.ruleNextPage,
    this.ruleTitle,
    this.rulePubDate,
    this.ruleDescription,
    this.ruleImage,
    this.ruleLink,
    this.ruleContent,
    this.contentWhitelist,
    this.contentBlacklist,
    this.shouldOverrideUrlLoading,
    this.style,
    this.enableJs = true,
    this.loadWithBaseUrl = true,
    this.injectJs,
    this.contentRenderMode = 0,
    this.lastUpdateTime = 0,
    this.customOrder = 0,
  });

  factory RssSource.fromJson(Map<String, dynamic> json) =>
      _$RssSourceFromJson(json);

  Map<String, dynamic> toJson() => _$RssSourceToJson(this);

  RssSource copyWith({
    String? sourceUrl,
    String? sourceName,
    String? sourceIcon,
    String? sourceGroup,
    String? sourceComment,
    bool? enabled,
    String? variableComment,
    String? jsLib,
    bool? enabledCookieJar,
    String? concurrentRate,
    String? header,
    String? loginUrl,
    String? loginUi,
    String? loginCheckJs,
    String? coverDecodeJs,
    String? sortUrl,
    bool? singleUrl,
    int? articleStyle,
    String? ruleArticles,
    String? ruleNextPage,
    String? ruleTitle,
    String? rulePubDate,
    String? ruleDescription,
    String? ruleImage,
    String? ruleLink,
    String? ruleContent,
    String? contentWhitelist,
    String? contentBlacklist,
    String? shouldOverrideUrlLoading,
    String? style,
    bool? enableJs,
    bool? loadWithBaseUrl,
    String? injectJs,
    int? contentRenderMode,
    int? lastUpdateTime,
    int? customOrder,
  }) {
    return RssSource(
      sourceUrl: sourceUrl ?? this.sourceUrl,
      sourceName: sourceName ?? this.sourceName,
      sourceIcon: sourceIcon ?? this.sourceIcon,
      sourceGroup: sourceGroup ?? this.sourceGroup,
      sourceComment: sourceComment ?? this.sourceComment,
      enabled: enabled ?? this.enabled,
      variableComment: variableComment ?? this.variableComment,
      jsLib: jsLib ?? this.jsLib,
      enabledCookieJar: enabledCookieJar ?? this.enabledCookieJar,
      concurrentRate: concurrentRate ?? this.concurrentRate,
      header: header ?? this.header,
      loginUrl: loginUrl ?? this.loginUrl,
      loginUi: loginUi ?? this.loginUi,
      loginCheckJs: loginCheckJs ?? this.loginCheckJs,
      coverDecodeJs: coverDecodeJs ?? this.coverDecodeJs,
      sortUrl: sortUrl ?? this.sortUrl,
      singleUrl: singleUrl ?? this.singleUrl,
      articleStyle: articleStyle ?? this.articleStyle,
      ruleArticles: ruleArticles ?? this.ruleArticles,
      ruleNextPage: ruleNextPage ?? this.ruleNextPage,
      ruleTitle: ruleTitle ?? this.ruleTitle,
      rulePubDate: rulePubDate ?? this.rulePubDate,
      ruleDescription: ruleDescription ?? this.ruleDescription,
      ruleImage: ruleImage ?? this.ruleImage,
      ruleLink: ruleLink ?? this.ruleLink,
      ruleContent: ruleContent ?? this.ruleContent,
      contentWhitelist: contentWhitelist ?? this.contentWhitelist,
      contentBlacklist: contentBlacklist ?? this.contentBlacklist,
      shouldOverrideUrlLoading:
          shouldOverrideUrlLoading ?? this.shouldOverrideUrlLoading,
      style: style ?? this.style,
      enableJs: enableJs ?? this.enableJs,
      loadWithBaseUrl: loadWithBaseUrl ?? this.loadWithBaseUrl,
      injectJs: injectJs ?? this.injectJs,
      contentRenderMode: contentRenderMode ?? this.contentRenderMode,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
      customOrder: customOrder ?? this.customOrder,
    );
  }

  // 获取标签（用于显示）
  String getTag() => sourceName;

  // 获取唯一键
  String getKey() => sourceUrl;

  // 获取显示名称和分组
  String getDisplayNameGroup() {
    if (sourceGroup == null || sourceGroup!.isEmpty) {
      return sourceName;
    } else {
      return '$sourceName ($sourceGroup)';
    }
  }

  // 添加分组
  RssSource addGroup(String groups) {
    if (sourceGroup == null || sourceGroup!.isEmpty) {
      return copyWith(sourceGroup: groups);
    }

    final currentGroups = sourceGroup!
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final newGroups = groups
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);

    currentGroups.addAll(newGroups);
    return copyWith(sourceGroup: currentGroups.join(','));
  }

  // 移除分组
  RssSource removeGroup(String groups) {
    if (sourceGroup == null || sourceGroup!.isEmpty) {
      return this;
    }

    final currentGroups = sourceGroup!
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();
    final groupsToRemove = groups
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toSet();

    currentGroups.removeAll(groupsToRemove);
    return copyWith(
      sourceGroup: currentGroups.isEmpty ? null : currentGroups.join(','),
    );
  }

  // 获取显示的变量注释
  String getDisplayVariableComment(String otherComment) {
    if (variableComment == null || variableComment!.isEmpty) {
      return otherComment;
    } else {
      return '$variableComment\n$otherComment';
    }
  }

  // 获取最后更新时间的DateTime对象
  DateTime get lastUpdateDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastUpdateTime);

  // 获取分组列表
  List<String> get groupList {
    if (sourceGroup == null || sourceGroup!.isEmpty) {
      return [];
    }
    return sourceGroup!
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  @override
  String toString() {
    return 'RssSource(sourceUrl: $sourceUrl, sourceName: $sourceName)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RssSource && other.sourceUrl == sourceUrl;
  }

  @override
  int get hashCode => sourceUrl.hashCode;

  // 布尔类型转换辅助函数 (Helper functions for boolean conversion)
  static bool _intToBool(dynamic value) {
    if (value == null) return true; // 默认启用
    if (value is bool) return value;
    if (value is int) return value == 1;
    if (value is String) {
      final intValue = int.tryParse(value);
      return intValue == 1;
    }
    return true; // 默认回退值
  }

  static int _boolToInt(bool value) => value ? 1 : 0;

  /// 判断是否是标准 RSS/Atom 订阅源（无自定义规则）
  bool get isStandardRssFeed =>
      ruleArticles == null || ruleArticles!.trim().isEmpty;

  /// 获取实际使用的渲染模式
  /// - 如果显式设置了渲染模式，使用设置值
  /// - `auto` 模式：标准 RSS/Atom 源（无自定义规则）使用 WebView，有自定义规则的原生优先
  int get effectiveRenderMode {
    if (contentRenderMode != ContentRenderMode.auto) return contentRenderMode;
    return isStandardRssFeed ? ContentRenderMode.webView : ContentRenderMode.native;
  }
}

/// 内容渲染模式常量
class ContentRenderMode {
  ContentRenderMode._();

  /// 自动模式：优先原生正文整理，失败时再回退网页
  static const int auto = 0;

  /// 强制使用 WebView 渲染（支持完整 JS/CSS，适合复杂网页）
  static const int webView = 1;

  /// 强制使用原生解析渲染（轻量快速，支持 LaTeX）
  static const int native = 2;

  /// 获取模式名称
  static String getName(int mode) {
    switch (mode) {
      case auto:
        return '自动';
      case webView:
        return '全WebView';
      case native:
        return '原生解析';
      default:
        return '未知';
    }
  }

  /// 获取模式描述
  static String getDescription(int mode) {
    switch (mode) {
      case auto:
        return '优先正文整理，失败时再回退网页模式';
      case webView:
        return '使用浏览器内核，支持完整 JS/CSS 渲染（兼容性最好）';
      case native:
        return '使用Flutter原生组件，轻量快速，支持LaTeX公式';
      default:
        return '';
    }
  }
}
