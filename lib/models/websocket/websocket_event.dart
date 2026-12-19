import 'package:json_annotation/json_annotation.dart';

part 'websocket_event.g.dart';

/// Base class for WebSocket events
abstract class WebSocketEvent {
  String get eventType;
  Map<String, dynamic> toJson();
}

/// Sync progress event
@JsonSerializable()
class SyncProgressEvent implements WebSocketEvent {
  @override
  String get eventType => 'sync:progress';

  final String bookUrl;
  final String bookName;
  final int chapterIndex;
  final int chapterPos;
  final int readTime;

  const SyncProgressEvent({
    required this.bookUrl,
    required this.bookName,
    required this.chapterIndex,
    required this.chapterPos,
    required this.readTime,
  });

  factory SyncProgressEvent.fromJson(Map<String, dynamic> json) =>
      _$SyncProgressEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncProgressEventToJson(this);
}

/// Sync bookmark event
@JsonSerializable()
class SyncBookmarkEvent implements WebSocketEvent {
  @override
  String get eventType => 'sync:bookmark';

  final String bookUrl;
  final String bookName;
  final int chapterIndex;
  final String chapterName;
  final int chapterPos;
  final String? content;

  const SyncBookmarkEvent({
    required this.bookUrl,
    required this.bookName,
    required this.chapterIndex,
    required this.chapterName,
    required this.chapterPos,
    this.content,
  });

  factory SyncBookmarkEvent.fromJson(Map<String, dynamic> json) =>
      _$SyncBookmarkEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncBookmarkEventToJson(this);
}

/// Sync config event
@JsonSerializable()
class SyncConfigEvent implements WebSocketEvent {
  @override
  String get eventType => 'sync:config';

  final String configType;
  final Map<String, dynamic> config;

  const SyncConfigEvent({required this.configType, required this.config});

  factory SyncConfigEvent.fromJson(Map<String, dynamic> json) =>
      _$SyncConfigEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncConfigEventToJson(this);
}

/// Sync source event
@JsonSerializable()
class SyncSourceEvent implements WebSocketEvent {
  @override
  String get eventType => 'sync:source';

  final String action; // 'add', 'update', 'delete'
  final String sourceUrl;
  final String sourceName;
  final Map<String, dynamic>? sourceData;

  const SyncSourceEvent({
    required this.action,
    required this.sourceUrl,
    required this.sourceName,
    this.sourceData,
  });

  factory SyncSourceEvent.fromJson(Map<String, dynamic> json) =>
      _$SyncSourceEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncSourceEventToJson(this);
}

/// New chapter notification event
@JsonSerializable()
class NewChapterEvent implements WebSocketEvent {
  @override
  String get eventType => 'notify:chapter';

  final String bookUrl;
  final String bookName;
  final String chapterName;
  final int chapterIndex;

  const NewChapterEvent({
    required this.bookUrl,
    required this.bookName,
    required this.chapterName,
    required this.chapterIndex,
  });

  factory NewChapterEvent.fromJson(Map<String, dynamic> json) =>
      _$NewChapterEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$NewChapterEventToJson(this);
}

/// App update notification event
@JsonSerializable()
class AppUpdateEvent implements WebSocketEvent {
  @override
  String get eventType => 'notify:update';

  final String version;
  final String updateUrl;
  final String changeLog;

  const AppUpdateEvent({
    required this.version,
    required this.updateUrl,
    required this.changeLog,
  });

  factory AppUpdateEvent.fromJson(Map<String, dynamic> json) =>
      _$AppUpdateEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$AppUpdateEventToJson(this);
}

/// System message notification event
@JsonSerializable()
class SystemMessageEvent implements WebSocketEvent {
  @override
  String get eventType => 'notify:message';

  final String title;
  final String message;
  final String level; // 'info', 'warning', 'error'

  const SystemMessageEvent({
    required this.title,
    required this.message,
    required this.level,
  });

  factory SystemMessageEvent.fromJson(Map<String, dynamic> json) =>
      _$SystemMessageEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SystemMessageEventToJson(this);
}

/// Remote control read event
@JsonSerializable()
class RemoteReadEvent implements WebSocketEvent {
  @override
  String get eventType => 'control:read';

  final String action; // 'start', 'pause', 'resume', 'stop'
  final String? bookUrl;
  final int? chapterIndex;

  const RemoteReadEvent({
    required this.action,
    this.bookUrl,
    this.chapterIndex,
  });

  factory RemoteReadEvent.fromJson(Map<String, dynamic> json) =>
      _$RemoteReadEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$RemoteReadEventToJson(this);
}

/// Remote control navigate event
@JsonSerializable()
class RemoteNavigateEvent implements WebSocketEvent {
  @override
  String get eventType => 'control:navigate';

  final String direction; // 'prev', 'next', 'chapter'
  final int? chapterIndex;

  const RemoteNavigateEvent({required this.direction, this.chapterIndex});

  factory RemoteNavigateEvent.fromJson(Map<String, dynamic> json) =>
      _$RemoteNavigateEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$RemoteNavigateEventToJson(this);
}

/// Remote control search event
@JsonSerializable()
class RemoteSearchEvent implements WebSocketEvent {
  @override
  String get eventType => 'control:search';

  final String query;
  final String? sourceUrl;

  const RemoteSearchEvent({required this.query, this.sourceUrl});

  factory RemoteSearchEvent.fromJson(Map<String, dynamic> json) =>
      _$RemoteSearchEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$RemoteSearchEventToJson(this);
}

/// Remote control TTS event
@JsonSerializable()
class RemoteTtsEvent implements WebSocketEvent {
  @override
  String get eventType => 'control:tts';

  final String action; // 'start', 'pause', 'resume', 'stop'
  final Map<String, dynamic>? settings;

  const RemoteTtsEvent({required this.action, this.settings});

  factory RemoteTtsEvent.fromJson(Map<String, dynamic> json) =>
      _$RemoteTtsEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$RemoteTtsEventToJson(this);
}

/// Remote control config event
@JsonSerializable()
class RemoteConfigEvent implements WebSocketEvent {
  @override
  String get eventType => 'control:config';

  final String configType;
  final Map<String, dynamic> settings;

  const RemoteConfigEvent({required this.configType, required this.settings});

  factory RemoteConfigEvent.fromJson(Map<String, dynamic> json) =>
      _$RemoteConfigEventFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$RemoteConfigEventToJson(this);
}
