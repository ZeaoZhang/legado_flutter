class ReadRecordShow {
  final String bookName;
  final int readTime;
  final int lastRead;

  ReadRecordShow({
    required this.bookName,
    required this.readTime,
    required this.lastRead,
  });

  factory ReadRecordShow.fromJson(Map<String, dynamic> json) {
    return ReadRecordShow(
      bookName: json['bookName'] as String,
      readTime: json['readTime'] as int,
      lastRead: json['lastRead'] as int,
    );
  }

  Map<String, dynamic> toJson() {
    return {'bookName': bookName, 'readTime': readTime, 'lastRead': lastRead};
  }
}
