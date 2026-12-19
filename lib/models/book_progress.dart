import 'package:json_annotation/json_annotation.dart';
import 'package:legado_ios/models/book.dart';

part 'book_progress.g.dart';

/// BookProgress model for WebDAV synchronization, based on Android version
@JsonSerializable()
class BookProgress {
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

  const BookProgress({
    required this.name,
    required this.author,
    required this.durChapterIndex,
    this.durChapterPos = 0,
    this.durChapterTitle,
    this.durChapterTime = 0,
  });

  /// Create BookProgress from Book
  ///
  /// Throws [ArgumentError] if book name or author is empty
  factory BookProgress.fromBook(Book book) {
    if (book.name.isEmpty) {
      throw ArgumentError('Book name cannot be empty for progress tracking');
    }
    if (book.author.isEmpty) {
      throw ArgumentError('Book author cannot be empty for progress tracking');
    }

    return BookProgress(
      name: book.name,
      author: book.author,
      durChapterIndex: book.durChapterIndex,
      durChapterPos: book.durChapterPos,
      durChapterTitle: book.durChapterTitle,
      durChapterTime: book.durChapterTime,
    );
  }

  /// Factory constructor for creating a new BookProgress instance from a map
  factory BookProgress.fromJson(Map<String, dynamic> json) =>
      _$BookProgressFromJson(json);

  /// Convert BookProgress instance to a map
  Map<String, dynamic> toJson() => _$BookProgressToJson(this);

  /// Create a copy with updated values
  BookProgress copyWith({
    String? name,
    String? author,
    int? durChapterIndex,
    int? durChapterPos,
    String? durChapterTitle,
    int? durChapterTime,
  }) {
    return BookProgress(
      name: name ?? this.name,
      author: author ?? this.author,
      durChapterIndex: durChapterIndex ?? this.durChapterIndex,
      durChapterPos: durChapterPos ?? this.durChapterPos,
      durChapterTitle: durChapterTitle ?? this.durChapterTitle,
      durChapterTime: durChapterTime ?? this.durChapterTime,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BookProgress &&
          runtimeType == other.runtimeType &&
          name == other.name &&
          author == other.author &&
          durChapterIndex == other.durChapterIndex &&
          durChapterPos == other.durChapterPos &&
          durChapterTitle == other.durChapterTitle &&
          durChapterTime == other.durChapterTime;

  @override
  int get hashCode =>
      name.hashCode ^
      author.hashCode ^
      durChapterIndex.hashCode ^
      durChapterPos.hashCode ^
      durChapterTitle.hashCode ^
      durChapterTime.hashCode;

  @override
  String toString() {
    return 'BookProgress(name: $name, author: $author, chapter: $durChapterIndex, pos: $durChapterPos)';
  }
}
