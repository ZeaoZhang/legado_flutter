import 'package:json_annotation/json_annotation.dart';

part 'source_settings.g.dart';

/// 书源相关设置
@JsonSerializable(explicitToJson: true)
class SourceSettings {
  /// 更换书源时是否校验作者
  final bool changeSourceCheckAuthor;

  /// 当前书源失败时是否自动换源
  final bool autoChangeSource;

  /// 更换书源时是否加载书籍信息
  final bool changeSourceLoadInfo;

  /// 更换书源时是否加载目录
  final bool changeSourceLoadToc;

  /// 更换书源时是否加载字数
  final bool changeSourceLoadWordCount;

  /// 批量更换书源时的延迟（毫秒）
  final int batchChangeSourceDelay;

  /// 导入时是否保留书名
  final bool importKeepName;

  /// 导入时是否保留分组
  final bool importKeepGroup;

  /// 导入时是否保留启用状态
  final bool importKeepEnable;

  /// 替换规则是否默认启用
  final bool replaceEnableDefault;

  /// 目录 UI 是否应用替换规则
  final bool tocUiUseReplace;

  /// 目录是否统计字数
  final bool tocCountWords;

  /// 搜索范围（逗号分隔的书源 ID）
  final String searchScope;

  /// 搜索分组过滤
  final String searchGroup;

  /// 源编辑最大行数
  final int sourceEditMaxLine;

  /// 每批参与搜索的书源数量（用于控制搜索时的并发，对齐 Android threadCount）
  final int searchBatchSize;

  /// 搜索并发上限（对齐 Android AppConst.MAX_THREAD = 9）
  final int maxSearchConcurrent;

  /// 搜索超时时间（秒）
  final int searchTimeout;

  /// 换源搜索超时时间（秒）
  final int changeSourceTimeout;

  /// 精确搜索模式（开启后只返回书名或作者包含关键词的结果，对齐 Android PreferKey.precisionSearch）
  final bool precisionSearch;

  /// 每个书源最大返回书籍数量（0 表示不限制）
  final int maxBooksPerSource;

  /// 每批加载的命中书源数量（搜索/换源时，达到此数量后暂停等待用户继续）
  final int searchResultBatchSize;

  const SourceSettings({
    this.changeSourceCheckAuthor = false,
    this.autoChangeSource = true,
    this.changeSourceLoadInfo = false,
    this.changeSourceLoadToc = false,
    this.changeSourceLoadWordCount = false,
    this.batchChangeSourceDelay = 0,
    this.importKeepName = false,
    this.importKeepGroup = false,
    this.importKeepEnable = false,
    this.replaceEnableDefault = true,
    this.tocUiUseReplace = false,
    this.tocCountWords = true,
    this.searchScope = '',
    this.searchGroup = '',
    this.sourceEditMaxLine = 2147483647, // Int.MAX_VALUE
    this.searchBatchSize = 16, // 对齐 Legado Android threadCount 默认值
    this.maxSearchConcurrent = 9, // 对齐 Legado Android AppConst.MAX_THREAD
    this.searchTimeout = 30, // 默认 30 秒，与 Legado Android 保持一致
    this.changeSourceTimeout = 5, // 默认 5 秒，可在设置中调整
    this.precisionSearch = true, // 默认开启，与 Android 保持一致
    this.maxBooksPerSource = 0, // 默认不限制单个书源返回数量
    this.searchResultBatchSize = 20, // 默认每批加载 20 个命中书源后暂停
  });

  factory SourceSettings.fromJson(Map<String, dynamic> json) =>
      _$SourceSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$SourceSettingsToJson(this);

  SourceSettings copyWith({
    bool? changeSourceCheckAuthor,
    bool? autoChangeSource,
    bool? changeSourceLoadInfo,
    bool? changeSourceLoadToc,
    bool? changeSourceLoadWordCount,
    int? batchChangeSourceDelay,
    bool? importKeepName,
    bool? importKeepGroup,
    bool? importKeepEnable,
    bool? replaceEnableDefault,
    bool? tocUiUseReplace,
    bool? tocCountWords,
    String? searchScope,
    String? searchGroup,
    int? sourceEditMaxLine,
    int? searchBatchSize,
    int? maxSearchConcurrent,
    int? searchTimeout,
    int? changeSourceTimeout,
    bool? precisionSearch,
    int? maxBooksPerSource,
    int? searchResultBatchSize,
  }) {
    return SourceSettings(
      changeSourceCheckAuthor:
          changeSourceCheckAuthor ?? this.changeSourceCheckAuthor,
      autoChangeSource: autoChangeSource ?? this.autoChangeSource,
      changeSourceLoadInfo: changeSourceLoadInfo ?? this.changeSourceLoadInfo,
      changeSourceLoadToc: changeSourceLoadToc ?? this.changeSourceLoadToc,
      changeSourceLoadWordCount:
          changeSourceLoadWordCount ?? this.changeSourceLoadWordCount,
      batchChangeSourceDelay:
          batchChangeSourceDelay ?? this.batchChangeSourceDelay,
      importKeepName: importKeepName ?? this.importKeepName,
      importKeepGroup: importKeepGroup ?? this.importKeepGroup,
      importKeepEnable: importKeepEnable ?? this.importKeepEnable,
      replaceEnableDefault: replaceEnableDefault ?? this.replaceEnableDefault,
      tocUiUseReplace: tocUiUseReplace ?? this.tocUiUseReplace,
      tocCountWords: tocCountWords ?? this.tocCountWords,
      searchScope: searchScope ?? this.searchScope,
      searchGroup: searchGroup ?? this.searchGroup,
      sourceEditMaxLine: sourceEditMaxLine ?? this.sourceEditMaxLine,
      searchBatchSize: searchBatchSize ?? this.searchBatchSize,
      maxSearchConcurrent: maxSearchConcurrent ?? this.maxSearchConcurrent,
      searchTimeout: searchTimeout ?? this.searchTimeout,
      changeSourceTimeout: changeSourceTimeout ?? this.changeSourceTimeout,
      precisionSearch: precisionSearch ?? this.precisionSearch,
      maxBooksPerSource: maxBooksPerSource ?? this.maxBooksPerSource,
      searchResultBatchSize:
          searchResultBatchSize ?? this.searchResultBatchSize,
    );
  }
}
