/// 搜索选项模型
///
/// 支持指定单个源、分组或自定义源列表进行搜索
library;

/// 搜索范围枚举
enum SearchScope {
  /// 搜索所有启用的源
  all,

  /// 指定单个源
  singleSource,

  /// 指定分组
  group,

  /// 自定义源列表
  customList,
}

/// 书源类型枚举
///
/// 对应 BookSource.bookSourceType 字段值
enum BookSourceType {
  /// 文本书源（小说等）
  text(0, '文字', '小说、文学等文字内容'),

  /// 音频书源（有声书）
  audio(1, '听书', '有声小说、播客等音频内容'),

  /// 图片书源（漫画）
  image(2, '漫画', '漫画、图片小说等图文内容'),

  /// 文件类型（保留）
  file(3, '文件', '本地文件');

  const BookSourceType(this.value, this.label, this.description);

  /// 书源类型值（对应 BookSource.bookSourceType）
  final int value;

  /// 显示名称
  final String label;

  /// 描述说明
  final String description;

  /// 从 int 值转换为枚举
  static BookSourceType? fromValue(int? value) {
    if (value == null) return null;
    return BookSourceType.values.firstWhere(
      (type) => type.value == value,
      orElse: () => BookSourceType.text,
    );
  }
}

/// 书源搜索选项
class BookSearchOptions {
  /// 搜索范围
  final SearchScope scope;

  /// 单个书源 URL（scope == singleSource 时使用）
  final String? sourceUrl;

  /// 分组名称（scope == group 时使用）
  final String? groupName;

  /// 自定义书源 URL 列表（scope == customList 时使用）
  final List<String>? sourceUrls;

  /// Only group unions are re-resolved on a fresh search. Explicit lists and
  /// the pending queue of a paused session always keep their original URLs.
  final List<String>? groupNames;

  /// 书源类型筛选（null 表示不限类型）
  final BookSourceType? sourceType;

  /// 通用构造函数
  const BookSearchOptions._({
    required this.scope,
    this.sourceUrl,
    this.groupName,
    this.sourceUrls,
    this.groupNames,
    this.sourceType,
  });

  /// 搜索所有启用的书源
  const BookSearchOptions.all({BookSourceType? type})
    : scope = SearchScope.all,
      sourceUrl = null,
      groupName = null,
      sourceUrls = null,
      groupNames = null,
      sourceType = type;

  /// 指定单个书源搜索
  const BookSearchOptions.singleSource(String url, {BookSourceType? type})
    : scope = SearchScope.singleSource,
      sourceUrl = url,
      groupName = null,
      sourceUrls = null,
      groupNames = null,
      sourceType = type;

  /// 指定分组搜索
  const BookSearchOptions.group(String group, {BookSourceType? type})
    : scope = SearchScope.group,
      sourceUrl = null,
      groupName = group,
      sourceUrls = null,
      groupNames = null,
      sourceType = type;

  /// 自定义书源列表搜索
  const BookSearchOptions.customList(
    List<String> urls, {
    BookSourceType? type,
    this.groupNames,
  }) : scope = SearchScope.customList,
       sourceUrl = null,
       groupName = null,
       sourceUrls = urls,
       sourceType = type;

  /// 是否为默认的全源搜索（不含类型限制）
  bool get isAll => scope == SearchScope.all && sourceType == null;

  /// 是否有类型限制
  bool get hasTypeFilter => sourceType != null;

  /// 复制并修改类型筛选
  BookSearchOptions copyWithType(BookSourceType? type) {
    return BookSearchOptions._(
      scope: scope,
      sourceUrl: sourceUrl,
      groupName: groupName,
      sourceUrls: sourceUrls,
      groupNames: groupNames,
      sourceType: type,
    );
  }

  /// 获取搜索范围描述
  String get scopeDescription {
    final typeLabel = sourceType?.label;
    String scopeLabel;
    switch (scope) {
      case SearchScope.all:
        scopeLabel = typeLabel != null ? '$typeLabel书源' : '全部书源';
        break;
      case SearchScope.singleSource:
        scopeLabel = '单个书源';
        break;
      case SearchScope.group:
        scopeLabel = groupName ?? '分组';
        break;
      case SearchScope.customList:
        scopeLabel = groupNames == null
            ? '已选 ${sourceUrls?.length ?? 0} 个书源'
            : '任一分组：${groupNames!.join('、')}';
        break;
    }
    return scopeLabel;
  }

  @override
  String toString() {
    return 'BookSearchOptions(scope: $scope, sourceUrl: $sourceUrl, '
        'groupName: $groupName, sourceUrls: ${sourceUrls?.length ?? 0} items, '
        'sourceType: $sourceType)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! BookSearchOptions) return false;
    if (scope != other.scope) return false;
    if (sourceUrl != other.sourceUrl) return false;
    if (groupName != other.groupName) return false;
    if (sourceType != other.sourceType) return false;
    if (groupNames?.length != other.groupNames?.length) return false;
    for (var i = 0; i < (groupNames?.length ?? 0); i++) {
      if (groupNames![i] != other.groupNames![i]) return false;
    }
    if (sourceUrls == null && other.sourceUrls == null) return true;
    if (sourceUrls == null || other.sourceUrls == null) return false;
    if (sourceUrls!.length != other.sourceUrls!.length) return false;
    for (var i = 0; i < sourceUrls!.length; i++) {
      if (sourceUrls![i] != other.sourceUrls![i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    scope,
    sourceUrl,
    groupName,
    sourceType,
    groupNames == null ? null : Object.hashAll(groupNames!),
    sourceUrls == null ? null : Object.hashAll(sourceUrls!),
  );
}

/// RSS 搜索选项
class RssSearchOptions {
  /// 搜索范围
  final SearchScope scope;

  /// 单个 RSS 源 URL（scope == singleSource 时使用）
  final String? sourceUrl;

  /// 单个 RSS 源名称（scope == singleSource 时使用，用于显示）
  final String? sourceName;

  /// 分组名称（scope == group 时使用）
  final String? groupName;

  /// 自定义 RSS 源 URL 列表（scope == customList 时使用）
  final List<String>? sourceUrls;

  /// 搜索所有 RSS 源
  const RssSearchOptions.all()
    : scope = SearchScope.all,
      sourceUrl = null,
      sourceName = null,
      groupName = null,
      sourceUrls = null;

  /// 指定单个 RSS 源搜索
  const RssSearchOptions.singleSource(String url, {String? name})
    : scope = SearchScope.singleSource,
      sourceUrl = url,
      sourceName = name,
      groupName = null,
      sourceUrls = null;

  /// 指定分组搜索
  const RssSearchOptions.group(String group)
    : scope = SearchScope.group,
      sourceUrl = null,
      sourceName = null,
      groupName = group,
      sourceUrls = null;

  /// 自定义 RSS 源列表搜索
  const RssSearchOptions.customList(List<String> urls)
    : scope = SearchScope.customList,
      sourceUrl = null,
      sourceName = null,
      groupName = null,
      sourceUrls = urls;

  /// 是否为默认的全源搜索
  bool get isAll => scope == SearchScope.all;

  /// 获取搜索范围描述
  String get scopeDescription {
    switch (scope) {
      case SearchScope.all:
        return '全部订阅源';
      case SearchScope.singleSource:
        return sourceName ?? '单个订阅源';
      case SearchScope.group:
        return '分组: $groupName';
      case SearchScope.customList:
        return '已选 ${sourceUrls?.length ?? 0} 个订阅源';
    }
  }

  @override
  String toString() {
    return 'RssSearchOptions(scope: $scope, sourceUrl: $sourceUrl, '
        'sourceName: $sourceName, groupName: $groupName, '
        'sourceUrls: ${sourceUrls?.length ?? 0} items)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! RssSearchOptions) return false;
    if (scope != other.scope) return false;
    if (sourceUrl != other.sourceUrl) return false;
    if (sourceName != other.sourceName) return false;
    if (groupName != other.groupName) return false;
    if (sourceUrls == null && other.sourceUrls == null) return true;
    if (sourceUrls == null || other.sourceUrls == null) return false;
    if (sourceUrls!.length != other.sourceUrls!.length) return false;
    for (var i = 0; i < sourceUrls!.length; i++) {
      if (sourceUrls![i] != other.sourceUrls![i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(
    scope,
    sourceUrl,
    sourceName,
    groupName,
    sourceUrls == null ? null : Object.hashAll(sourceUrls!),
  );
}
