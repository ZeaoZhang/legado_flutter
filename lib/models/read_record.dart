class ReadRecord {
  final int? id;
  final String deviceId;
  final String bookName;
  final int readTime;
  final int lastRead;
  final String bookUrl;
  final String bookAuthor;

  ReadRecord({
    this.id,
    required this.deviceId,
    required this.bookName,
    this.readTime = 0,
    this.lastRead = 0,
    required this.bookUrl,
    required this.bookAuthor,
  });

  factory ReadRecord.fromJson(Map<String, dynamic> json) {
    return ReadRecord(
      id: json['id'] as int?,
      deviceId: json['deviceId'] as String,
      bookName: json['bookName'] as String,
      readTime: json['readTime'] as int,
      lastRead: json['lastRead'] as int,
      bookUrl: json['bookUrl'] as String,
      bookAuthor: json['bookAuthor'] as String,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'deviceId': deviceId,
      'bookName': bookName,
      'readTime': readTime,
      'lastRead': lastRead,
      'bookUrl': bookUrl,
      'bookAuthor': bookAuthor,
    };
  }

  String get formattedReadTime {
    final duration = Duration(milliseconds: readTime);
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    String twoDigitMinutes = twoDigits(duration.inMinutes.remainder(60));
    String twoDigitSeconds = twoDigits(duration.inSeconds.remainder(60));
    if (duration.inHours > 0) {
      return '${twoDigits(duration.inHours)}小时$twoDigitMinutes分$twoDigitSeconds秒';
    } else if (duration.inMinutes > 0) {
      return '$twoDigitMinutes分$twoDigitSeconds秒';
    } else {
      return '$twoDigitSeconds秒';
    }
  }

  DateTime get lastReadTime => DateTime.fromMillisecondsSinceEpoch(lastRead);

  ReadRecord addReadTime(int timeToAdd) {
    return copyWith(
      readTime: readTime + timeToAdd,
      lastRead: DateTime.now().millisecondsSinceEpoch,
    );
  }

  String get primaryKey => '$deviceId-$bookName';

  ReadRecord copyWith({
    int? id,
    String? deviceId,
    String? bookName,
    int? readTime,
    int? lastRead,
    String? bookUrl,
    String? bookAuthor,
  }) {
    return ReadRecord(
      id: id ?? this.id,
      deviceId: deviceId ?? this.deviceId,
      bookName: bookName ?? this.bookName,
      readTime: readTime ?? this.readTime,
      lastRead: lastRead ?? this.lastRead,
      bookUrl: bookUrl ?? this.bookUrl,
      bookAuthor: bookAuthor ?? this.bookAuthor,
    );
  }
}
