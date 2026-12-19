import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/book_progress.dart';

part 'reading_progress_sync.g.dart';

/// Reading progress sync data model
@JsonSerializable()
class ReadingProgressSync {
  /// Book name
  final String name;

  /// Book author
  final String author;

  /// Current chapter index
  @JsonKey(name: 'dur_chapter_index')
  final int durChapterIndex;

  /// Current chapter position
  @JsonKey(name: 'dur_chapter_pos')
  final int durChapterPos;

  /// Current chapter title
  @JsonKey(name: 'dur_chapter_title')
  final String? durChapterTitle;

  /// Current chapter reading time
  @JsonKey(name: 'dur_chapter_time')
  final int durChapterTime;

  /// Last sync timestamp (milliseconds since epoch)
  @JsonKey(name: 'last_sync_time')
  final int lastSyncTime;

  /// Device ID that last synced this progress
  @JsonKey(name: 'device_id')
  final String? deviceId;

  /// Total reading time in seconds
  @JsonKey(name: 'total_read_time')
  final int totalReadTime;

  /// Version number for conflict resolution
  final int version;

  const ReadingProgressSync({
    required this.name,
    required this.author,
    required this.durChapterIndex,
    required this.durChapterPos,
    this.durChapterTitle,
    required this.durChapterTime,
    required this.lastSyncTime,
    this.deviceId,
    this.totalReadTime = 0,
    this.version = 1,
  });

  /// Create from BookProgress
  factory ReadingProgressSync.fromBookProgress(
    BookProgress progress, {
    String? deviceId,
    int totalReadTime = 0,
  }) {
    return ReadingProgressSync(
      name: progress.name,
      author: progress.author,
      durChapterIndex: progress.durChapterIndex,
      durChapterPos: progress.durChapterPos,
      durChapterTitle: progress.durChapterTitle,
      durChapterTime: progress.durChapterTime,
      lastSyncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      totalReadTime: totalReadTime,
      version: 1,
    );
  }

  /// Convert to BookProgress
  BookProgress toBookProgress() {
    return BookProgress(
      name: name,
      author: author,
      durChapterIndex: durChapterIndex,
      durChapterPos: durChapterPos,
      durChapterTitle: durChapterTitle,
      durChapterTime: durChapterTime,
    );
  }

  factory ReadingProgressSync.fromJson(Map<String, dynamic> json) =>
      _$ReadingProgressSyncFromJson(json);

  Map<String, dynamic> toJson() => _$ReadingProgressSyncToJson(this);

  ReadingProgressSync copyWith({
    String? name,
    String? author,
    int? durChapterIndex,
    int? durChapterPos,
    String? durChapterTitle,
    int? durChapterTime,
    int? lastSyncTime,
    String? deviceId,
    int? totalReadTime,
    int? version,
  }) {
    return ReadingProgressSync(
      name: name ?? this.name,
      author: author ?? this.author,
      durChapterIndex: durChapterIndex ?? this.durChapterIndex,
      durChapterPos: durChapterPos ?? this.durChapterPos,
      durChapterTitle: durChapterTitle ?? this.durChapterTitle,
      durChapterTime: durChapterTime ?? this.durChapterTime,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      deviceId: deviceId ?? this.deviceId,
      totalReadTime: totalReadTime ?? this.totalReadTime,
      version: version ?? this.version,
    );
  }

  /// Check if this progress is more advanced than another
  bool isMoreAdvancedThan(ReadingProgressSync other) {
    if (durChapterIndex > other.durChapterIndex) return true;
    if (durChapterIndex == other.durChapterIndex) {
      return durChapterPos > other.durChapterPos;
    }
    return false;
  }

  /// Check if this progress is newer than another
  bool isNewerThan(ReadingProgressSync other) {
    return lastSyncTime > other.lastSyncTime;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ReadingProgressSync &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          author == other.author &&
          durChapterIndex == other.durChapterIndex &&
          durChapterPos == other.durChapterPos;

  @override
  int get hashCode =>
      name.hashCode ^
      author.hashCode ^
      durChapterIndex.hashCode ^
      durChapterPos.hashCode;

  @override
  String toString() {
    return 'ReadingProgressSync(name: $name, author: $author, chapter: $durChapterIndex, pos: $durChapterPos, syncTime: $lastSyncTime)';
  }
}
