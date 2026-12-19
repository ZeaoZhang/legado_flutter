// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'rss_source.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RssSource _$RssSourceFromJson(Map<String, dynamic> json) => RssSource(
  sourceUrl: json['source_url'] as String? ?? '',
  sourceName: json['source_name'] as String? ?? '',
  sourceIcon: json['source_icon'] as String? ?? '',
  sourceGroup: json['source_group'] as String?,
  sourceComment: json['source_comment'] as String?,
  enabled: json['enabled'] == null
      ? true
      : RssSource._intToBool(json['enabled']),
  variableComment: json['variable_comment'] as String?,
  jsLib: json['js_lib'] as String?,
  enabledCookieJar: json['enabled_cookie_jar'] == null
      ? true
      : RssSource._intToBool(json['enabled_cookie_jar']),
  concurrentRate: json['concurrent_rate'] as String?,
  header: json['header'] as String?,
  loginUrl: json['login_url'] as String?,
  loginUi: json['login_ui'] as String?,
  loginCheckJs: json['login_check_js'] as String?,
  coverDecodeJs: json['cover_decode_js'] as String?,
  sortUrl: json['sort_url'] as String?,
  singleUrl: json['single_url'] == null
      ? false
      : RssSource._intToBool(json['single_url']),
  articleStyle: (json['article_style'] as num?)?.toInt() ?? 0,
  ruleArticles: json['rule_articles'] as String?,
  ruleNextPage: json['rule_next_page'] as String?,
  ruleTitle: json['rule_title'] as String?,
  rulePubDate: json['rule_pub_date'] as String?,
  ruleDescription: json['rule_description'] as String?,
  ruleImage: json['rule_image'] as String?,
  ruleLink: json['rule_link'] as String?,
  ruleContent: json['rule_content'] as String?,
  contentWhitelist: json['content_whitelist'] as String?,
  contentBlacklist: json['content_blacklist'] as String?,
  shouldOverrideUrlLoading: json['should_override_url_loading'] as String?,
  style: json['style'] as String?,
  enableJs: json['enable_js'] == null
      ? true
      : RssSource._intToBool(json['enable_js']),
  loadWithBaseUrl: json['load_with_base_url'] == null
      ? true
      : RssSource._intToBool(json['load_with_base_url']),
  injectJs: json['inject_js'] as String?,
  contentRenderMode: (json['content_render_mode'] as num?)?.toInt() ?? 0,
  lastUpdateTime: (json['last_update_time'] as num?)?.toInt() ?? 0,
  customOrder: (json['custom_order'] as num?)?.toInt() ?? 0,
);

Map<String, dynamic> _$RssSourceToJson(RssSource instance) => <String, dynamic>{
  'source_url': instance.sourceUrl,
  'source_name': instance.sourceName,
  'source_icon': instance.sourceIcon,
  'source_group': instance.sourceGroup,
  'source_comment': instance.sourceComment,
  'enabled': RssSource._boolToInt(instance.enabled),
  'variable_comment': instance.variableComment,
  'js_lib': instance.jsLib,
  'enabled_cookie_jar': RssSource._boolToInt(instance.enabledCookieJar),
  'concurrent_rate': instance.concurrentRate,
  'header': instance.header,
  'login_url': instance.loginUrl,
  'login_ui': instance.loginUi,
  'login_check_js': instance.loginCheckJs,
  'cover_decode_js': instance.coverDecodeJs,
  'sort_url': instance.sortUrl,
  'single_url': RssSource._boolToInt(instance.singleUrl),
  'article_style': instance.articleStyle,
  'rule_articles': instance.ruleArticles,
  'rule_next_page': instance.ruleNextPage,
  'rule_title': instance.ruleTitle,
  'rule_pub_date': instance.rulePubDate,
  'rule_description': instance.ruleDescription,
  'rule_image': instance.ruleImage,
  'rule_link': instance.ruleLink,
  'rule_content': instance.ruleContent,
  'content_whitelist': instance.contentWhitelist,
  'content_blacklist': instance.contentBlacklist,
  'should_override_url_loading': instance.shouldOverrideUrlLoading,
  'style': instance.style,
  'enable_js': RssSource._boolToInt(instance.enableJs),
  'load_with_base_url': RssSource._boolToInt(instance.loadWithBaseUrl),
  'inject_js': instance.injectJs,
  'content_render_mode': instance.contentRenderMode,
  'last_update_time': instance.lastUpdateTime,
  'custom_order': instance.customOrder,
};
