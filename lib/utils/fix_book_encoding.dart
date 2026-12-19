import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as path;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/file/file_service.dart';

/// 修复已导入书籍的编码问题
///
/// 用于修复因编码检测错误导致的乱码问题
class BookEncodingFixer {
  final BookRepository _bookRepository;
  final FileService _fileService = FileService();

  BookEncodingFixer({required BookRepository bookRepository})
    : _bookRepository = bookRepository;

  /// 修复所有本地TXT书籍的编码
  ///
  /// 返回修复的书籍数量
  Future<int> fixAllLocalBooks() async {
    int fixedCount = 0;

    try {
      // 获取所有书籍
      final books = await _bookRepository.getAllBooks();

      for (final book in books) {
        // 只处理本地TXT书籍
        if (_isLocalTxtBook(book)) {
          final fixed = await fixBookEncoding(book);
          if (fixed) {
            fixedCount++;
          }
        }
      }

      AppLogger.instance.debug('[编码修复] 共修复 $fixedCount 本书籍');
    } catch (e) {
      AppLogger.instance.debug('[编码修复] 修复失败: $e');
    }

    return fixedCount;
  }

  /// 修复单本书籍的编码
  ///
  /// 返回是否成功修复
  Future<bool> fixBookEncoding(Book book) async {
    try {
      final file = await _getBookFile(book.bookUrl);
      if (!await file.exists()) {
        AppLogger.instance.debug('[编码修复] 文件不存在: ${book.bookUrl}');
        return false;
      }

      // 重新检测编码
      final newEncoding = await _fileService.detectFileEncoding(file);
      AppLogger.instance.debug(
        '[编码修复] ${book.name}: 旧编码=${book.charset}, 新编码=$newEncoding',
      );

      // 如果编码有变化，更新数据库
      if (newEncoding != book.charset) {
        final updatedBook = book.copyWith(charset: newEncoding);
        await _bookRepository.updateBook(updatedBook);
        AppLogger.instance.debug('[编码修复] ✓ 已更新: ${book.name} ($newEncoding)');
        return true;
      }

      return false;
    } catch (e) {
      AppLogger.instance.debug('[编码修复] 修复 ${book.name} 失败: $e');
      return false;
    }
  }

  /// 获取书籍文件的绝对路径
  Future<File> _getBookFile(String bookUrl) async {
    if (bookUrl.startsWith('/')) {
      // 绝对路径
      return File(bookUrl);
    } else {
      // 相对路径，拼接Documents目录
      final appDocDir = await getApplicationDocumentsDirectory();
      final absolutePath = path.join(appDocDir.path, bookUrl);
      return File(absolutePath);
    }
  }

  /// 判断是否为本地TXT书籍
  bool _isLocalTxtBook(Book book) {
    // 本地书籍的origin为"local"
    // bookUrl以.txt结尾或包含books/目录
    return book.origin == 'local' &&
        (book.bookUrl.toLowerCase().endsWith('.txt') ||
            book.bookUrl.contains('books/'));
  }
}

/// 独立工具函数：修复指定书籍的编码
///
/// 注意：此函数需要从已初始化的context中调用
Future<void> fixBookEncodingById(
  String bookUrl,
  BookRepository bookRepository,
) async {
  try {
    final fixer = BookEncodingFixer(bookRepository: bookRepository);

    final book = await bookRepository.getBookByUrl(bookUrl);
    if (book != null) {
      await fixer.fixBookEncoding(book);
    }
  } catch (e) {
    AppLogger.instance.debug('[编码修复工具] 失败: $e');
  }
}

/// 独立工具函数：批量修复所有书籍的编码
///
/// 注意：此函数需要从已初始化的context中调用
Future<int> fixAllBooksEncoding(BookRepository bookRepository) async {
  try {
    final fixer = BookEncodingFixer(bookRepository: bookRepository);
    return await fixer.fixAllLocalBooks();
  } catch (e) {
    AppLogger.instance.debug('[编码修复工具] 失败: $e');
    return 0;
  }
}
