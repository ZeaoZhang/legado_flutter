import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/bookmark.dart';

part 'bookmark_sync.g.dart';

/// Bookmark sync data model
@JsonSerializable()
class BookmarkSync {
  /// Book name
  @JsonKey(name: 'book_name')
  final String bookName;

  /// Book author
  @JsonKey(name: 'book_author')
  final String bookAuthor;

  /// List of bookmarks for this book
  final List<BookmarkItem> bookmarks;

  /// Last sync timestamp
  @JsonKey(name: 'last_sync_time')
  final int lastSyncTime;

  /// Device ID that last synced
  @JsonKey(name: 'device_id')
  final String? deviceId;

  /// Version for conflict resolution
  final int version;

  const BookmarkSync({
    required this.bookName,
    required this.bookAuthor,
    required this.bookmarks,
    required this.lastSyncTime,
    this.deviceId,
    this.version = 1,
  });

  /// Create from list of bookmarks
  factory BookmarkSync.fromBookmarks(
    String bookName,
    String bookAuthor,
    List<Bookmark> bookmarks, {
    String? deviceId,
  }) {
    return BookmarkSync(
      bookName: bookName,
      bookAuthor: bookAuthor,
      bookmarks: bookmarks.map((b) => BookmarkItem.fromBookmark(b)).toList(),
      lastSyncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      version: 1,
    );
  }

  /// Convert to list of bookmarks
  List<Bookmark> toBookmarks() {
    return bookmarks.map((item) => item.toBookmark()).toList();
  }

  factory BookmarkSync.fromJson(Map<String, dynamic> json) =>
      _$BookmarkSyncFromJson(json);

  Map<String, dynamic> toJson() => _$BookmarkSyncToJson(this);

  BookmarkSync copyWith({
    String? bookName,
    String? bookAuthor,
    List<BookmarkItem>? bookmarks,
    int? lastSyncTime,
    String? deviceId,
    int? version,
  }) {
    return BookmarkSync(
      bookName: bookName ?? this.bookName,
      bookAuthor: bookAuthor ?? this.bookAuthor,
      bookmarks: bookmarks ?? this.bookmarks,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      deviceId: deviceId ?? this.deviceId,
      version: version ?? this.version,
    );
  }

  /// Merge with another bookmark sync (union of bookmarks)
  BookmarkSync mergeWith(BookmarkSync other) {
    final mergedBookmarks = <int, BookmarkItem>{};

    // Add all bookmarks from this sync
    for (final bookmark in bookmarks) {
      mergedBookmarks[bookmark.time] = bookmark;
    }

    // Add bookmarks from other sync (newer ones override)
    for (final bookmark in other.bookmarks) {
      final existing = mergedBookmarks[bookmark.time];
      if (existing == null || bookmark.time >= existing.time) {
        mergedBookmarks[bookmark.time] = bookmark;
      }
    }

    return BookmarkSync(
      bookName: bookName,
      bookAuthor: bookAuthor,
      bookmarks: mergedBookmarks.values.toList()
        ..sort((a, b) => b.time.compareTo(a.time)),
      lastSyncTime: DateTime.now().millisecondsSinceEpoch,
      deviceId: deviceId,
      version: version + 1,
    );
  }

  @override
  String toString() {
    return 'BookmarkSync(book: $bookName by $bookAuthor, count: ${bookmarks.length}, syncTime: $lastSyncTime)';
  }
}

/// Individual bookmark item for sync
@JsonSerializable()
class BookmarkItem {
  /// Timestamp (serves as unique identifier)
  final int time;

  /// Chapter index
  @JsonKey(name: 'chapter_index')
  final int chapterIndex;

  /// Chapter position
  @JsonKey(name: 'chapter_pos')
  final int chapterPos;

  /// Chapter name
  @JsonKey(name: 'chapter_name')
  final String chapterName;

  /// Book text excerpt
  @JsonKey(name: 'book_text')
  final String bookText;

  /// User content/note
  final String content;

  /// Deleted flag (for soft delete during sync)
  final bool deleted;

  const BookmarkItem({
    required this.time,
    required this.chapterIndex,
    required this.chapterPos,
    required this.chapterName,
    required this.bookText,
    required this.content,
    this.deleted = false,
  });

  factory BookmarkItem.fromBookmark(Bookmark bookmark) {
    return BookmarkItem(
      time: bookmark.time,
      chapterIndex: bookmark.chapterIndex,
      chapterPos: bookmark.chapterPos,
      chapterName: bookmark.chapterName,
      bookText: bookmark.bookText,
      content: bookmark.content,
      deleted: false,
    );
  }

  Bookmark toBookmark() {
    return Bookmark(
      time: time,
      bookName: '', // Will be filled by parent
      bookAuthor: '', // Will be filled by parent
      chapterIndex: chapterIndex,
      chapterPos: chapterPos,
      chapterName: chapterName,
      bookText: bookText,
      content: content,
    );
  }

  factory BookmarkItem.fromJson(Map<String, dynamic> json) =>
      _$BookmarkItemFromJson(json);

  Map<String, dynamic> toJson() => _$BookmarkItemToJson(this);

  BookmarkItem copyWith({
    int? time,
    int? chapterIndex,
    int? chapterPos,
    String? chapterName,
    String? bookText,
    String? content,
    bool? deleted,
  }) {
    return BookmarkItem(
      time: time ?? this.time,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      chapterPos: chapterPos ?? this.chapterPos,
      chapterName: chapterName ?? this.chapterName,
      bookText: bookText ?? this.bookText,
      content: content ?? this.content,
      deleted: deleted ?? this.deleted,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BookmarkItem &&
          runtimeType == other.runtimeType &&
          time == other.time;

  @override
  int get hashCode => time.hashCode;
}
