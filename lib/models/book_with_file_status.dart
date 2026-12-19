import 'package:legado_ios/models/book.dart';

/// Book 模型的扩展，包含文件存在状态（不持久化到数据库）
class BookWithFileStatus {
  final Book book;
  final bool fileExists;

  const BookWithFileStatus({required this.book, required this.fileExists});

  BookWithFileStatus copyWith({Book? book, bool? fileExists}) {
    return BookWithFileStatus(
      book: book ?? this.book,
      fileExists: fileExists ?? this.fileExists,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is BookWithFileStatus &&
        other.book == book &&
        other.fileExists == fileExists;
  }

  @override
  int get hashCode => Object.hash(book, fileExists);

  @override
  String toString() {
    return 'BookWithFileStatus(book: ${book.name}, fileExists: $fileExists)';
  }
}
