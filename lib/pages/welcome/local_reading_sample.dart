import 'dart:io';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/book_import_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:path/path.dart' as path;

/// The sample uses the normal local import pipeline without sharing the file
/// picker's selection or import results.
class LocalReadingSample {
  LocalReadingSample(this._books, this._chapters, this._parser);

  final BookRepository _books;
  final ChapterRepository _chapters;
  final TxtParser _parser;
  static Future<Book>? _opening;

  static const title = '把月亮寄到下游';
  static const _author = '阅读示例';
  static const _filename = '$title.txt';
  static const _content =
      '''
第一章 河边的信

傍晚，阿澄把作业纸折成一条船。她在船底画了一扇窗，窗外是一轮圆月。奶奶问她要把船寄给谁，她说，寄给住在下游、今天没有看见月亮的人。

纸船贴着石阶转了个弯，在芦苇边打了一个小小的旋。阿澄以为它搁浅了，正要伸手，一尾鱼搅动了水，船便摇摇晃晃地走远了。

第二章 桥下的回信

第二天，她在桥下发现一张晒干的叶子，叶脉上挂着一滴水。她蹲下来，那滴水里也有一轮倒过来的月亮。

阿澄把叶子夹进书里，想等下一次看见月亮时，再写一封信。这次不用画窗，她想，河上的风知道怎么把信读完。

作者：$_author
''';

  Future<Book> open() => _opening ??= _open().whenComplete(() {
    _opening = null;
  });

  static bool isSample(Book book) =>
      book.origin == 'local' &&
      book.name == title &&
      book.author == _author &&
      book.originName == _filename &&
      path.dirname(book.bookUrl) == 'books' &&
      path.extension(book.bookUrl) == '.txt' &&
      path.basename(book.bookUrl).startsWith(title);

  Future<Book> _open() async {
    final matches = await _books.getBooksWithFilter(
      origin: 'local',
      keyword: title,
    );
    final existing = matches.where(isSample).firstOrNull;
    if (existing != null) {
      final file = await FileService().resolveBookFile(existing.bookUrl);
      // Backups can restore the shelf without its local files.
      if (!await file.exists()) {
        await file.parent.create(recursive: true);
        await file.writeAsString(_content);
      }
      if (await _chapters.getChapterCount(existing.bookUrl) == 0) {
        final chapters = await _parser.parseChapters(file);
        await _chapters.insertOrUpdateChapters([
          for (final chapter in chapters)
            chapter.copyWith(
              bookUrl: existing.bookUrl,
              url: '${existing.bookUrl}#${chapter.index}',
            ),
        ]);
      }
      return existing;
    }

    final directory = await Directory.systemTemp.createTemp('legado_sample_');
    final importer = BookImportProvider(
      importService: _SampleFilePicker(
        File(path.join(directory.path, _filename)),
      ),
      txtParser: _parser,
      epubParser: EpubParser(),
      bookRepository: _books,
      chapterRepository: _chapters,
    );
    try {
      await importer.selectLocalFiles();
      await importer.importSelectedFiles();
      final result = importer.importResults.singleOrNull;
      final book = result?.book;
      if (result?.status == ImportStatus.success && book != null) return book;
      throw StateError(result?.error ?? importer.error ?? '未能导入示例');
    } finally {
      importer.dispose();
      await directory.delete(recursive: true);
    }
  }
}

class _SampleFilePicker extends ImportService {
  _SampleFilePicker(this.file);

  final File file;

  @override
  Future<List<File>> pickLocalFiles() async => [
    await file.writeAsString(LocalReadingSample._content),
  ];
}
