import 'package:json_annotation/json_annotation.dart';

part 'remote_command.g.dart';

/// Remote command base class
abstract class RemoteCommand {
  String get commandType;
  Map<String, dynamic> toJson();
  Future<RemoteCommandResult> execute();
}

/// Remote command result
@JsonSerializable()
class RemoteCommandResult {
  final bool success;
  final String? message;
  final Map<String, dynamic>? data;
  final String? error;

  const RemoteCommandResult({
    required this.success,
    this.message,
    this.data,
    this.error,
  });

  factory RemoteCommandResult.fromJson(Map<String, dynamic> json) =>
      _$RemoteCommandResultFromJson(json);

  Map<String, dynamic> toJson() => _$RemoteCommandResultToJson(this);

  factory RemoteCommandResult.success({
    String? message,
    Map<String, dynamic>? data,
  }) {
    return RemoteCommandResult(success: true, message: message, data: data);
  }

  factory RemoteCommandResult.failure({
    required String error,
    Map<String, dynamic>? data,
  }) {
    return RemoteCommandResult(success: false, error: error, data: data);
  }
}

/// Start reading command
@JsonSerializable()
class StartReadingCommand implements RemoteCommand {
  @override
  String get commandType => 'control:read:start';

  final String bookUrl;
  final int? chapterIndex;

  const StartReadingCommand({required this.bookUrl, this.chapterIndex});

  factory StartReadingCommand.fromJson(Map<String, dynamic> json) =>
      _$StartReadingCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$StartReadingCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'Started reading book',
      data: {'bookUrl': bookUrl, 'chapterIndex': chapterIndex},
    );
  }
}

/// Navigate chapter command
@JsonSerializable()
class NavigateChapterCommand implements RemoteCommand {
  @override
  String get commandType => 'control:navigate';

  final String direction; // 'prev', 'next', 'jump'
  final int? targetChapter;

  const NavigateChapterCommand({required this.direction, this.targetChapter});

  factory NavigateChapterCommand.fromJson(Map<String, dynamic> json) =>
      _$NavigateChapterCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$NavigateChapterCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'Navigated $direction',
      data: {'direction': direction, 'targetChapter': targetChapter},
    );
  }
}

/// Search books command
@JsonSerializable()
class SearchBooksCommand implements RemoteCommand {
  @override
  String get commandType => 'control:search';

  final String query;
  final String? sourceUrl;
  final int? limit;

  const SearchBooksCommand({required this.query, this.sourceUrl, this.limit});

  factory SearchBooksCommand.fromJson(Map<String, dynamic> json) =>
      _$SearchBooksCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SearchBooksCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'Search started',
      data: {'query': query, 'sourceUrl': sourceUrl},
    );
  }
}

/// Control TTS command
@JsonSerializable()
class ControlTtsCommand implements RemoteCommand {
  @override
  String get commandType => 'control:tts';

  final String action; // 'start', 'pause', 'resume', 'stop'
  final double? speed;
  final double? pitch;
  final double? volume;

  const ControlTtsCommand({
    required this.action,
    this.speed,
    this.pitch,
    this.volume,
  });

  factory ControlTtsCommand.fromJson(Map<String, dynamic> json) =>
      _$ControlTtsCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$ControlTtsCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'TTS action: $action',
      data: {
        'action': action,
        'speed': speed,
        'pitch': pitch,
        'volume': volume,
      },
    );
  }
}

/// Update config command
@JsonSerializable()
class UpdateConfigCommand implements RemoteCommand {
  @override
  String get commandType => 'control:config';

  final String configType;
  final Map<String, dynamic> settings;

  const UpdateConfigCommand({required this.configType, required this.settings});

  factory UpdateConfigCommand.fromJson(Map<String, dynamic> json) =>
      _$UpdateConfigCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$UpdateConfigCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'Config updated',
      data: {'configType': configType, 'settings': settings},
    );
  }
}

/// Sync data command
@JsonSerializable()
class SyncDataCommand implements RemoteCommand {
  @override
  String get commandType => 'sync:data';

  final String syncType; // 'progress', 'bookmark', 'config', 'source'
  final Map<String, dynamic> data;

  const SyncDataCommand({required this.syncType, required this.data});

  factory SyncDataCommand.fromJson(Map<String, dynamic> json) =>
      _$SyncDataCommandFromJson(json);

  @override
  Map<String, dynamic> toJson() => _$SyncDataCommandToJson(this);

  @override
  Future<RemoteCommandResult> execute() async {
    return RemoteCommandResult.success(
      message: 'Data synced',
      data: {'syncType': syncType},
    );
  }
}

/// Command factory
class RemoteCommandFactory {
  static RemoteCommand? fromJson(Map<String, dynamic> json) {
    final type = json['commandType'] as String?;
    if (type == null) return null;

    try {
      switch (type) {
        case 'control:read:start':
          return StartReadingCommand.fromJson(json);
        case 'control:navigate':
          return NavigateChapterCommand.fromJson(json);
        case 'control:search':
          return SearchBooksCommand.fromJson(json);
        case 'control:tts':
          return ControlTtsCommand.fromJson(json);
        case 'control:config':
          return UpdateConfigCommand.fromJson(json);
        case 'sync:data':
          return SyncDataCommand.fromJson(json);
        default:
          return null;
      }
    } catch (e) {
      return null;
    }
  }
}
