// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'websocket_event.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

SyncProgressEvent _$SyncProgressEventFromJson(Map<String, dynamic> json) =>
    SyncProgressEvent(
      bookUrl: json['bookUrl'] as String,
      bookName: json['bookName'] as String,
      chapterIndex: (json['chapterIndex'] as num).toInt(),
      chapterPos: (json['chapterPos'] as num).toInt(),
      readTime: (json['readTime'] as num).toInt(),
    );

Map<String, dynamic> _$SyncProgressEventToJson(SyncProgressEvent instance) =>
    <String, dynamic>{
      'bookUrl': instance.bookUrl,
      'bookName': instance.bookName,
      'chapterIndex': instance.chapterIndex,
      'chapterPos': instance.chapterPos,
      'readTime': instance.readTime,
    };

SyncBookmarkEvent _$SyncBookmarkEventFromJson(Map<String, dynamic> json) =>
    SyncBookmarkEvent(
      bookUrl: json['bookUrl'] as String,
      bookName: json['bookName'] as String,
      chapterIndex: (json['chapterIndex'] as num).toInt(),
      chapterName: json['chapterName'] as String,
      chapterPos: (json['chapterPos'] as num).toInt(),
      content: json['content'] as String?,
    );

Map<String, dynamic> _$SyncBookmarkEventToJson(SyncBookmarkEvent instance) =>
    <String, dynamic>{
      'bookUrl': instance.bookUrl,
      'bookName': instance.bookName,
      'chapterIndex': instance.chapterIndex,
      'chapterName': instance.chapterName,
      'chapterPos': instance.chapterPos,
      'content': instance.content,
    };

SyncConfigEvent _$SyncConfigEventFromJson(Map<String, dynamic> json) =>
    SyncConfigEvent(
      configType: json['configType'] as String,
      config: json['config'] as Map<String, dynamic>,
    );

Map<String, dynamic> _$SyncConfigEventToJson(SyncConfigEvent instance) =>
    <String, dynamic>{
      'configType': instance.configType,
      'config': instance.config,
    };

SyncSourceEvent _$SyncSourceEventFromJson(Map<String, dynamic> json) =>
    SyncSourceEvent(
      action: json['action'] as String,
      sourceUrl: json['sourceUrl'] as String,
      sourceName: json['sourceName'] as String,
      sourceData: json['sourceData'] as Map<String, dynamic>?,
    );

Map<String, dynamic> _$SyncSourceEventToJson(SyncSourceEvent instance) =>
    <String, dynamic>{
      'action': instance.action,
      'sourceUrl': instance.sourceUrl,
      'sourceName': instance.sourceName,
      'sourceData': instance.sourceData,
    };

NewChapterEvent _$NewChapterEventFromJson(Map<String, dynamic> json) =>
    NewChapterEvent(
      bookUrl: json['bookUrl'] as String,
      bookName: json['bookName'] as String,
      chapterName: json['chapterName'] as String,
      chapterIndex: (json['chapterIndex'] as num).toInt(),
    );

Map<String, dynamic> _$NewChapterEventToJson(NewChapterEvent instance) =>
    <String, dynamic>{
      'bookUrl': instance.bookUrl,
      'bookName': instance.bookName,
      'chapterName': instance.chapterName,
      'chapterIndex': instance.chapterIndex,
    };

AppUpdateEvent _$AppUpdateEventFromJson(Map<String, dynamic> json) =>
    AppUpdateEvent(
      version: json['version'] as String,
      updateUrl: json['updateUrl'] as String,
      changeLog: json['changeLog'] as String,
    );

Map<String, dynamic> _$AppUpdateEventToJson(AppUpdateEvent instance) =>
    <String, dynamic>{
      'version': instance.version,
      'updateUrl': instance.updateUrl,
      'changeLog': instance.changeLog,
    };

SystemMessageEvent _$SystemMessageEventFromJson(Map<String, dynamic> json) =>
    SystemMessageEvent(
      title: json['title'] as String,
      message: json['message'] as String,
      level: json['level'] as String,
    );

Map<String, dynamic> _$SystemMessageEventToJson(SystemMessageEvent instance) =>
    <String, dynamic>{
      'title': instance.title,
      'message': instance.message,
      'level': instance.level,
    };

RemoteReadEvent _$RemoteReadEventFromJson(Map<String, dynamic> json) =>
    RemoteReadEvent(
      action: json['action'] as String,
      bookUrl: json['bookUrl'] as String?,
      chapterIndex: (json['chapterIndex'] as num?)?.toInt(),
    );

Map<String, dynamic> _$RemoteReadEventToJson(RemoteReadEvent instance) =>
    <String, dynamic>{
      'action': instance.action,
      'bookUrl': instance.bookUrl,
      'chapterIndex': instance.chapterIndex,
    };

RemoteNavigateEvent _$RemoteNavigateEventFromJson(Map<String, dynamic> json) =>
    RemoteNavigateEvent(
      direction: json['direction'] as String,
      chapterIndex: (json['chapterIndex'] as num?)?.toInt(),
    );

Map<String, dynamic> _$RemoteNavigateEventToJson(
  RemoteNavigateEvent instance,
) => <String, dynamic>{
  'direction': instance.direction,
  'chapterIndex': instance.chapterIndex,
};

RemoteSearchEvent _$RemoteSearchEventFromJson(Map<String, dynamic> json) =>
    RemoteSearchEvent(
      query: json['query'] as String,
      sourceUrl: json['sourceUrl'] as String?,
    );

Map<String, dynamic> _$RemoteSearchEventToJson(RemoteSearchEvent instance) =>
    <String, dynamic>{'query': instance.query, 'sourceUrl': instance.sourceUrl};

RemoteTtsEvent _$RemoteTtsEventFromJson(Map<String, dynamic> json) =>
    RemoteTtsEvent(
      action: json['action'] as String,
      settings: json['settings'] as Map<String, dynamic>?,
    );

Map<String, dynamic> _$RemoteTtsEventToJson(RemoteTtsEvent instance) =>
    <String, dynamic>{'action': instance.action, 'settings': instance.settings};

RemoteConfigEvent _$RemoteConfigEventFromJson(Map<String, dynamic> json) =>
    RemoteConfigEvent(
      configType: json['configType'] as String,
      settings: json['settings'] as Map<String, dynamic>,
    );

Map<String, dynamic> _$RemoteConfigEventToJson(RemoteConfigEvent instance) =>
    <String, dynamic>{
      'configType': instance.configType,
      'settings': instance.settings,
    };
