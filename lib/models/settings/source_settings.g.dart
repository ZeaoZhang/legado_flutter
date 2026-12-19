// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'source_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SourceSettings _$SourceSettingsFromJson(
  Map<String, dynamic> json,
) => SourceSettings(
  changeSourceCheckAuthor: json['changeSourceCheckAuthor'] as bool? ?? false,
  autoChangeSource: json['autoChangeSource'] as bool? ?? true,
  changeSourceLoadInfo: json['changeSourceLoadInfo'] as bool? ?? false,
  changeSourceLoadToc: json['changeSourceLoadToc'] as bool? ?? false,
  changeSourceLoadWordCount:
      json['changeSourceLoadWordCount'] as bool? ?? false,
  batchChangeSourceDelay:
      (json['batchChangeSourceDelay'] as num?)?.toInt() ?? 0,
  importKeepName: json['importKeepName'] as bool? ?? false,
  importKeepGroup: json['importKeepGroup'] as bool? ?? false,
  importKeepEnable: json['importKeepEnable'] as bool? ?? false,
  replaceEnableDefault: json['replaceEnableDefault'] as bool? ?? true,
  tocUiUseReplace: json['tocUiUseReplace'] as bool? ?? false,
  tocCountWords: json['tocCountWords'] as bool? ?? true,
  searchScope: json['searchScope'] as String? ?? '',
  searchGroup: json['searchGroup'] as String? ?? '',
  sourceEditMaxLine: (json['sourceEditMaxLine'] as num?)?.toInt() ?? 2147483647,
  searchBatchSize: (json['searchBatchSize'] as num?)?.toInt() ?? 16,
  maxSearchConcurrent: (json['maxSearchConcurrent'] as num?)?.toInt() ?? 9,
  searchTimeout: (json['searchTimeout'] as num?)?.toInt() ?? 30,
  changeSourceTimeout: (json['changeSourceTimeout'] as num?)?.toInt() ?? 5,
  precisionSearch: json['precisionSearch'] as bool? ?? true,
  maxBooksPerSource: (json['maxBooksPerSource'] as num?)?.toInt() ?? 0,
  searchResultBatchSize: (json['searchResultBatchSize'] as num?)?.toInt() ?? 20,
);

Map<String, dynamic> _$SourceSettingsToJson(SourceSettings instance) =>
    <String, dynamic>{
      'changeSourceCheckAuthor': instance.changeSourceCheckAuthor,
      'autoChangeSource': instance.autoChangeSource,
      'changeSourceLoadInfo': instance.changeSourceLoadInfo,
      'changeSourceLoadToc': instance.changeSourceLoadToc,
      'changeSourceLoadWordCount': instance.changeSourceLoadWordCount,
      'batchChangeSourceDelay': instance.batchChangeSourceDelay,
      'importKeepName': instance.importKeepName,
      'importKeepGroup': instance.importKeepGroup,
      'importKeepEnable': instance.importKeepEnable,
      'replaceEnableDefault': instance.replaceEnableDefault,
      'tocUiUseReplace': instance.tocUiUseReplace,
      'tocCountWords': instance.tocCountWords,
      'searchScope': instance.searchScope,
      'searchGroup': instance.searchGroup,
      'sourceEditMaxLine': instance.sourceEditMaxLine,
      'searchBatchSize': instance.searchBatchSize,
      'maxSearchConcurrent': instance.maxSearchConcurrent,
      'searchTimeout': instance.searchTimeout,
      'changeSourceTimeout': instance.changeSourceTimeout,
      'precisionSearch': instance.precisionSearch,
      'maxBooksPerSource': instance.maxBooksPerSource,
      'searchResultBatchSize': instance.searchResultBatchSize,
    };
