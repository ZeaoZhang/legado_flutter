import 'package:flutter/foundation.dart';

@immutable
class ReadingStats {
  const ReadingStats({
    required this.bookUrl,
    this.totalReadTime = 0,
    this.todayReadTime = 0,
    this.lastReadDate,
    this.readSpeed = 0,
    this.readChapters = 0,
  });

  final String bookUrl;
  final int totalReadTime; // Total read time in seconds
  final int todayReadTime; // Today's read time in seconds
  final DateTime? lastReadDate;
  final int readSpeed; // Words per minute
  final int readChapters;

  factory ReadingStats.fromJson(Map<String, dynamic> json) {
    return ReadingStats(
      bookUrl: json['bookUrl'] as String,
      totalReadTime: json['totalReadTime'] as int? ?? 0,
      todayReadTime: json['todayReadTime'] as int? ?? 0,
      lastReadDate: json['lastReadDate'] != null
          ? DateTime.fromMillisecondsSinceEpoch(json['lastReadDate'] as int)
          : null,
      readSpeed: json['readSpeed'] as int? ?? 0,
      readChapters: json['readChapters'] as int? ?? 0,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'bookUrl': bookUrl,
      'totalReadTime': totalReadTime,
      'todayReadTime': todayReadTime,
      'lastReadDate': lastReadDate?.millisecondsSinceEpoch,
      'readSpeed': readSpeed,
      'readChapters': readChapters,
    };
  }

  ReadingStats copyWith({
    String? bookUrl,
    int? totalReadTime,
    int? todayReadTime,
    DateTime? lastReadDate,
    int? readSpeed,
    int? readChapters,
  }) {
    return ReadingStats(
      bookUrl: bookUrl ?? this.bookUrl,
      totalReadTime: totalReadTime ?? this.totalReadTime,
      todayReadTime: todayReadTime ?? this.todayReadTime,
      lastReadDate: lastReadDate ?? this.lastReadDate,
      readSpeed: readSpeed ?? this.readSpeed,
      readChapters: readChapters ?? this.readChapters,
    );
  }

  @override
  String toString() {
    return 'ReadingStats(bookUrl: $bookUrl, totalReadTime: $totalReadTime, todayReadTime: $todayReadTime, lastReadDate: $lastReadDate, readSpeed: $readSpeed, readChapters: $readChapters)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is ReadingStats &&
        other.bookUrl == bookUrl &&
        other.totalReadTime == totalReadTime &&
        other.todayReadTime == todayReadTime &&
        other.lastReadDate == lastReadDate &&
        other.readSpeed == readSpeed &&
        other.readChapters == readChapters;
  }

  @override
  int get hashCode {
    return bookUrl.hashCode ^
        totalReadTime.hashCode ^
        todayReadTime.hashCode ^
        lastReadDate.hashCode ^
        readSpeed.hashCode ^
        readChapters.hashCode;
  }
}
