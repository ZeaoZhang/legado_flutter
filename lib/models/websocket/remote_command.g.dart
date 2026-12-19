// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'remote_command.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

RemoteCommandResult _$RemoteCommandResultFromJson(Map<String, dynamic> json) =>
    RemoteCommandResult(
      success: json['success'] as bool,
      message: json['message'] as String?,
      data: json['data'] as Map<String, dynamic>?,
      error: json['error'] as String?,
    );

Map<String, dynamic> _$RemoteCommandResultToJson(
  RemoteCommandResult instance,
) => <String, dynamic>{
  'success': instance.success,
  'message': instance.message,
  'data': instance.data,
  'error': instance.error,
};

StartReadingCommand _$StartReadingCommandFromJson(Map<String, dynamic> json) =>
    StartReadingCommand(
      bookUrl: json['bookUrl'] as String,
      chapterIndex: (json['chapterIndex'] as num?)?.toInt(),
    );

Map<String, dynamic> _$StartReadingCommandToJson(
  StartReadingCommand instance,
) => <String, dynamic>{
  'bookUrl': instance.bookUrl,
  'chapterIndex': instance.chapterIndex,
};

NavigateChapterCommand _$NavigateChapterCommandFromJson(
  Map<String, dynamic> json,
) => NavigateChapterCommand(
  direction: json['direction'] as String,
  targetChapter: (json['targetChapter'] as num?)?.toInt(),
);

Map<String, dynamic> _$NavigateChapterCommandToJson(
  NavigateChapterCommand instance,
) => <String, dynamic>{
  'direction': instance.direction,
  'targetChapter': instance.targetChapter,
};

SearchBooksCommand _$SearchBooksCommandFromJson(Map<String, dynamic> json) =>
    SearchBooksCommand(
      query: json['query'] as String,
      sourceUrl: json['sourceUrl'] as String?,
      limit: (json['limit'] as num?)?.toInt(),
    );

Map<String, dynamic> _$SearchBooksCommandToJson(SearchBooksCommand instance) =>
    <String, dynamic>{
      'query': instance.query,
      'sourceUrl': instance.sourceUrl,
      'limit': instance.limit,
    };

ControlTtsCommand _$ControlTtsCommandFromJson(Map<String, dynamic> json) =>
    ControlTtsCommand(
      action: json['action'] as String,
      speed: (json['speed'] as num?)?.toDouble(),
      pitch: (json['pitch'] as num?)?.toDouble(),
      volume: (json['volume'] as num?)?.toDouble(),
    );

Map<String, dynamic> _$ControlTtsCommandToJson(ControlTtsCommand instance) =>
    <String, dynamic>{
      'action': instance.action,
      'speed': instance.speed,
      'pitch': instance.pitch,
      'volume': instance.volume,
    };

UpdateConfigCommand _$UpdateConfigCommandFromJson(Map<String, dynamic> json) =>
    UpdateConfigCommand(
      configType: json['configType'] as String,
      settings: json['settings'] as Map<String, dynamic>,
    );

Map<String, dynamic> _$UpdateConfigCommandToJson(
  UpdateConfigCommand instance,
) => <String, dynamic>{
  'configType': instance.configType,
  'settings': instance.settings,
};

SyncDataCommand _$SyncDataCommandFromJson(Map<String, dynamic> json) =>
    SyncDataCommand(
      syncType: json['syncType'] as String,
      data: json['data'] as Map<String, dynamic>,
    );

Map<String, dynamic> _$SyncDataCommandToJson(SyncDataCommand instance) =>
    <String, dynamic>{'syncType': instance.syncType, 'data': instance.data};
