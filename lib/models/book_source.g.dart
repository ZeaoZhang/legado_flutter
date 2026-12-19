// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'book_source.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BookSource _$BookSourceFromJson(Map<String, dynamic> json) => BookSource(
  bookSourceUrl: json['bookSourceUrl'] as String,
  bookSourceName: json['bookSourceName'] as String,
  bookSourceGroup: json['bookSourceGroup'] as String?,
  bookSourceType: (json['bookSourceType'] as num?)?.toInt() ?? 0,
  bookUrlPattern: json['bookUrlPattern'] as String?,
  customOrder: (json['customOrder'] as num?)?.toInt() ?? 0,
  enabled: json['enabled'] == null
      ? true
      : BookSource._intToBool(json['enabled']),
  enabledExplore: json['enabledExplore'] == null
      ? true
      : BookSource._intToBool(json['enabledExplore']),
  jsLib: json['jsLib'] as String?,
  enabledCookieJar: json['enabledCookieJar'] == null
      ? true
      : BookSource._intToBool(json['enabledCookieJar']),
  concurrentRate: json['concurrentRate'] as String?,
  webViewDelayTime: (json['webViewDelayTime'] as num?)?.toInt(),
  weight: (json['weight'] as num?)?.toInt() ?? 0,
  respondTime: (json['respondTime'] as num?)?.toInt() ?? 5000,
  bookSourceComment: json['bookSourceComment'] as String?,
  lastUpdateTime: (json['lastUpdateTime'] as num?)?.toInt() ?? 0,
  variableComment: json['variableComment'] as String?,
  header: json['header'] as String?,
  loginUrl: json['loginUrl'] as String?,
  loginUi: json['loginUi'] as String?,
  loginCheckJs: json['loginCheckJs'] as String?,
  coverDecodeJs: json['coverDecodeJs'] as String?,
  searchUrl: json['searchUrl'] as String?,
  exploreUrl: json['exploreUrl'] as String?,
  exploreScreen: json['exploreScreen'] as String?,
  ruleSearch: json['ruleSearch'] == null
      ? null
      : SearchRule.fromJson(json['ruleSearch'] as Map<String, dynamic>),
  ruleExplore: json['ruleExplore'] == null
      ? null
      : ExploreRule.fromJson(json['ruleExplore'] as Map<String, dynamic>),
  ruleBookInfo: json['ruleBookInfo'] == null
      ? null
      : BookInfoRule.fromJson(json['ruleBookInfo'] as Map<String, dynamic>),
  ruleToc: json['ruleToc'] == null
      ? null
      : TocRule.fromJson(json['ruleToc'] as Map<String, dynamic>),
  ruleContent: json['ruleContent'] == null
      ? null
      : ContentRule.fromJson(json['ruleContent'] as Map<String, dynamic>),
  cookies: json['cookies'] as String?,
  antiCrawlerConfig: json['antiCrawlerConfig'] as String?,
  variableStore: json['variable'] as String?,
);

Map<String, dynamic> _$BookSourceToJson(BookSource instance) =>
    <String, dynamic>{
      'bookSourceUrl': instance.bookSourceUrl,
      'bookSourceName': instance.bookSourceName,
      'bookSourceGroup': instance.bookSourceGroup,
      'bookSourceType': instance.bookSourceType,
      'bookUrlPattern': instance.bookUrlPattern,
      'customOrder': instance.customOrder,
      'enabled': BookSource._boolToInt(instance.enabled),
      'enabledExplore': BookSource._boolToInt(instance.enabledExplore),
      'jsLib': instance.jsLib,
      'enabledCookieJar': BookSource._boolToInt(instance.enabledCookieJar),
      'concurrentRate': instance.concurrentRate,
      'webViewDelayTime': instance.webViewDelayTime,
      'weight': instance.weight,
      'respondTime': instance.respondTime,
      'bookSourceComment': instance.bookSourceComment,
      'lastUpdateTime': instance.lastUpdateTime,
      'variableComment': instance.variableComment,
      'header': instance.header,
      'loginUrl': instance.loginUrl,
      'loginUi': instance.loginUi,
      'loginCheckJs': instance.loginCheckJs,
      'coverDecodeJs': instance.coverDecodeJs,
      'searchUrl': instance.searchUrl,
      'exploreUrl': instance.exploreUrl,
      'exploreScreen': instance.exploreScreen,
      'ruleSearch': instance.ruleSearch?.toJson(),
      'ruleExplore': instance.ruleExplore?.toJson(),
      'ruleBookInfo': instance.ruleBookInfo?.toJson(),
      'ruleToc': instance.ruleToc?.toJson(),
      'ruleContent': instance.ruleContent?.toJson(),
      'cookies': instance.cookies,
      'antiCrawlerConfig': instance.antiCrawlerConfig,
      'variable': instance.variableStore,
    };

SearchRule _$SearchRuleFromJson(Map<String, dynamic> json) => SearchRule(
  checkKeyWord: json['checkKeyWord'] as String?,
  bookList: json['bookList'] as String?,
  name: json['name'] as String?,
  author: json['author'] as String?,
  kind: json['kind'] as String?,
  intro: json['intro'] as String?,
  coverUrl: json['coverUrl'] as String?,
  bookUrl: json['bookUrl'] as String?,
  lastChapter: json['lastChapter'] as String?,
  updateTime: json['updateTime'] as String?,
  wordCount: json['wordCount'] as String?,
);

Map<String, dynamic> _$SearchRuleToJson(SearchRule instance) =>
    <String, dynamic>{
      'checkKeyWord': instance.checkKeyWord,
      'bookList': instance.bookList,
      'name': instance.name,
      'author': instance.author,
      'kind': instance.kind,
      'intro': instance.intro,
      'coverUrl': instance.coverUrl,
      'bookUrl': instance.bookUrl,
      'lastChapter': instance.lastChapter,
      'updateTime': instance.updateTime,
      'wordCount': instance.wordCount,
    };

ExploreRule _$ExploreRuleFromJson(Map<String, dynamic> json) => ExploreRule(
  bookList: json['bookList'] as String?,
  name: json['name'] as String?,
  author: json['author'] as String?,
  kind: json['kind'] as String?,
  intro: json['intro'] as String?,
  coverUrl: json['coverUrl'] as String?,
  bookUrl: json['bookUrl'] as String?,
  lastChapter: json['lastChapter'] as String?,
  updateTime: json['updateTime'] as String?,
  wordCount: json['wordCount'] as String?,
);

Map<String, dynamic> _$ExploreRuleToJson(ExploreRule instance) =>
    <String, dynamic>{
      'bookList': instance.bookList,
      'name': instance.name,
      'author': instance.author,
      'kind': instance.kind,
      'intro': instance.intro,
      'coverUrl': instance.coverUrl,
      'bookUrl': instance.bookUrl,
      'lastChapter': instance.lastChapter,
      'updateTime': instance.updateTime,
      'wordCount': instance.wordCount,
    };

BookInfoRule _$BookInfoRuleFromJson(Map<String, dynamic> json) => BookInfoRule(
  init: json['init'] as String?,
  name: json['name'] as String?,
  author: json['author'] as String?,
  kind: json['kind'] as String?,
  intro: json['intro'] as String?,
  coverUrl: json['coverUrl'] as String?,
  tocUrl: json['tocUrl'] as String?,
  wordCount: json['wordCount'] as String?,
  lastChapter: json['lastChapter'] as String?,
  updateTime: json['updateTime'] as String?,
  canReName: json['canReName'] as String?,
  downloadUrls: json['downloadUrls'] as String?,
);

Map<String, dynamic> _$BookInfoRuleToJson(BookInfoRule instance) =>
    <String, dynamic>{
      'init': instance.init,
      'name': instance.name,
      'author': instance.author,
      'kind': instance.kind,
      'intro': instance.intro,
      'coverUrl': instance.coverUrl,
      'tocUrl': instance.tocUrl,
      'wordCount': instance.wordCount,
      'lastChapter': instance.lastChapter,
      'updateTime': instance.updateTime,
      'canReName': instance.canReName,
      'downloadUrls': instance.downloadUrls,
    };

TocRule _$TocRuleFromJson(Map<String, dynamic> json) => TocRule(
  preUpdateJs: json['preUpdateJs'] as String?,
  chapterList: json['chapterList'] as String?,
  chapterName: json['chapterName'] as String?,
  chapterUrl: json['chapterUrl'] as String?,
  formatJs: json['formatJs'] as String?,
  isVolume: json['isVolume'] as String?,
  isVip: json['isVip'] as String?,
  isPay: json['isPay'] as String?,
  updateTime: json['updateTime'] as String?,
  nextTocUrl: json['nextTocUrl'] as String?,
);

Map<String, dynamic> _$TocRuleToJson(TocRule instance) => <String, dynamic>{
  'preUpdateJs': instance.preUpdateJs,
  'chapterList': instance.chapterList,
  'chapterName': instance.chapterName,
  'chapterUrl': instance.chapterUrl,
  'formatJs': instance.formatJs,
  'isVolume': instance.isVolume,
  'isVip': instance.isVip,
  'isPay': instance.isPay,
  'updateTime': instance.updateTime,
  'nextTocUrl': instance.nextTocUrl,
};

ContentRule _$ContentRuleFromJson(Map<String, dynamic> json) => ContentRule(
  content: json['content'] as String?,
  title: json['title'] as String?,
  nextContentUrl: json['nextContentUrl'] as String?,
  webJs: json['webJs'] as String?,
  sourceRegex: json['sourceRegex'] as String?,
  replaceRegex: json['replaceRegex'] as String?,
  imageStyle: json['imageStyle'] as String?,
  imageDecode: json['imageDecode'] as String?,
  payAction: json['payAction'] as String?,
);

Map<String, dynamic> _$ContentRuleToJson(ContentRule instance) =>
    <String, dynamic>{
      'content': instance.content,
      'title': instance.title,
      'nextContentUrl': instance.nextContentUrl,
      'webJs': instance.webJs,
      'sourceRegex': instance.sourceRegex,
      'replaceRegex': instance.replaceRegex,
      'imageStyle': instance.imageStyle,
      'imageDecode': instance.imageDecode,
      'payAction': instance.payAction,
    };
