import 'dart:io';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/import/book_import_screen.dart';
import 'package:legado_ios/providers/book_import_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../../test_utils/test_path_provider.dart';

Widget _buildApp(Widget child) {
  return MaterialApp(theme: ThemeData(useMaterial3: true), home: child);
}

class _FakeFileService implements FileService {
  final Directory booksDir;
  _FakeFileService(this.booksDir);

  @override
  Future<File> copyFileToBooks(
    File sourceFile,
    String fileName, {
    bool deleteSource = true,
    Future<bool> Function(String fileName)? acceptName,
  }) async {
    booksDir.createSync(recursive: true);
    return sourceFile.copySync(path.join(booksDir.path, fileName));
  }

  @override
  Future<String> localFileDigest(File file) async => file.readAsStringSync();

  @override
  Future<File?> existingManagedBookFile(String url) async {
    final file = File(path.join(booksDir.parent.path, url));
    return file.existsSync() ? file : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeImportService extends ImportService {
  final List<List<File>?> _pickResults = <List<File>?>[];
  var pickLocalFilesCallCount = 0;

  void enqueuePickResult(List<File>? files) {
    _pickResults.add(files);
  }

  @override
  Future<List<File>?> pickLocalFiles() async {
    pickLocalFilesCallCount++;
    return _pickResults.isEmpty ? null : _pickResults.removeAt(0);
  }

  final Set<String> failMetadataForBasenames = <String>{};

  @override
  Future<BatchFileInfoResult> getFilesInfo(List<File> files) async {
    final infos = <ImportFileInfo>[];
    final failedNames = <String>[];
    for (final file in files) {
      try {
        if (failMetadataForBasenames.contains(path.basename(file.path))) {
          throw Exception('metadata failure');
        }
        infos.add(_syncFileInfo(file));
      } catch (_) {
        failedNames.add(path.basename(file.path));
      }
    }
    if (infos.isEmpty && files.isNotEmpty) {
      throw Exception('无法读取所选文件信息，请检查文件是否可访问');
    }
    return BatchFileInfoResult(infos: infos, failedNames: failedNames);
  }

  @override
  Future<ImportFileInfo> getFileInfo(File file) async {
    return _syncFileInfo(file);
  }

  static ImportFileInfo _syncFileInfo(File file) {
    return ImportFileInfo(
      file: file,
      name: path.basename(file.path),
      size: 123,
      sizeString: '123 B',
      extension: path.extension(file.path).toLowerCase(),
      encoding: 'utf-8',
      modifiedTime: DateTime.now(),
    );
  }
}

class _FakeTxtParser extends TxtParser {
  final Set<String> failForBasenames = <String>{};

  @override
  Future<Book> parseBook(File file) async {
    if (failForBasenames.contains(path.basename(file.path))) {
      throw Exception(
        '/private/var/mobile/Containers/Data/Application/xxx/Documents/test.txt: SQLITE_ERROR: constraint failed',
      );
    }
    return Book(
      bookUrl: file.path,
      name: path.basenameWithoutExtension(file.path),
      author: 'Test Author',
    );
  }

  @override
  Future<List<BookChapter>> parseChapters(File file, {String? tocRule}) async {
    if (failForBasenames.contains(path.basename(file.path))) {
      throw Exception('parse failed');
    }
    return <BookChapter>[
      BookChapter(
        bookUrl: file.path,
        url: '${file.path}#0',
        title: 'Chapter 1',
        index: 0,
      ),
    ];
  }
}

class _FakeBookRepository extends BookRepository {
  final List<Book> savedBooks = <Book>[];
  List<Book> legacyBooks = [];

  @override
  Future<List<Book>> getBooksByOrigin(String origin, {String? orderBy}) async =>
      legacyBooks;

  @override
  Future<List<Book>> getLocalBooksByDigest(String digest) async => [];

  @override
  Future<Book?> getBookByUrl(String bookUrl) async => null;

  @override
  Future<Book> insertLocalBook(
    Book book,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository,
  ) async {
    savedBooks.add(book);
    await chapterRepository.insertOrUpdateChapters(chapters);
    return book;
  }
}

class _FakeChapterRepository extends ChapterRepository {
  @override
  Future<void> insertOrUpdateChapters(List<BookChapter> chapters) async {}
}

class _CompleterTxtParser extends TxtParser {
  final Completer<Book> _bookCompleter = Completer<Book>();
  final Completer<List<BookChapter>> _chapterCompleter =
      Completer<List<BookChapter>>();

  Completer<Book> get bookCompleter => _bookCompleter;
  Completer<List<BookChapter>> get chapterCompleter => _chapterCompleter;

  @override
  Future<Book> parseBook(File file) async {
    return _bookCompleter.future;
  }

  @override
  Future<List<BookChapter>> parseChapters(File file, {String? tocRule}) async {
    return _chapterCompleter.future;
  }
}

class _ScreenTestEnv {
  _ScreenTestEnv._(
    this.tempDir,
    this.docsDir,
    this.supportDir,
    Directory booksDir,
  ) : fileService = _FakeFileService(booksDir);

  final Directory tempDir;
  final Directory docsDir;
  final Directory supportDir;
  final _FakeFileService fileService;
  final _FakeImportService importService = _FakeImportService();
  final _FakeTxtParser txtParser = _FakeTxtParser();
  final _FakeBookRepository bookRepository = _FakeBookRepository();
  final _FakeChapterRepository chapterRepository = _FakeChapterRepository();
  late final BookImportProvider provider;
  PathProviderPlatform? previousPathProvider;

  static _ScreenTestEnv setupSync() {
    final Directory tempDir = Directory.systemTemp.createTempSync(
      'legado_import_',
    );
    final Directory docsDir = Directory.systemTemp.createTempSync(
      'legado_docs_',
    );
    final Directory supportDir = Directory.systemTemp.createTempSync(
      'legado_support_',
    );
    final Directory booksDir = Directory(path.join(supportDir.path, 'books'))
      ..createSync(recursive: true);
    final env = _ScreenTestEnv._(tempDir, docsDir, supportDir, booksDir);
    env.previousPathProvider = PathProviderPlatform.instance;
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: tempDir,
      applicationDocumentsDirectory: docsDir,
      applicationSupportDirectory: supportDir,
    );
    env.provider = BookImportProvider(
      importService: env.importService,
      txtParser: env.txtParser,
      epubParser: EpubParser(),
      pdfParser: PdfParser(),
      bookRepository: env.bookRepository,
      chapterRepository: env.chapterRepository,
      fileService: env.fileService,
    );
    return env;
  }

  File createBookFileSync(String name) {
    final File file = File(path.join(tempDir.path, name));
    file.writeAsStringSync('Test content for $name');
    return file;
  }

  Future<void> tearDown() async {
    provider.dispose();
    if (previousPathProvider != null) {
      PathProviderPlatform.instance = previousPathProvider!;
    }
    for (final Directory dir in [tempDir, docsDir, supportDir]) {
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    }
  }
}

/// Finds a [SemanticsNode] whose label matches the given [label] by
/// traversing the semantics tree.
SemanticsNode? _findSemanticsNodeByLabel(SemanticsNode root, String label) {
  if (root.label == label) return root;
  SemanticsNode? result;
  root.visitChildren((SemanticsNode child) {
    result ??= _findSemanticsNodeByLabel(child, label);
    return result == null;
  });
  return result;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _ScreenTestEnv env;

  setUp(() {
    env = _ScreenTestEnv.setupSync();
  });

  tearDown(() async {
    await env.tearDown();
  });

  testWidgets('empty state shows one 选择文件 action, no tabs or result label', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    expect(find.byKey(const ValueKey('select-book-files')), findsOneWidget);
    expect(find.text('导入结果'), findsNothing);
    expect(find.text('选择单个文件'), findsNothing);
    expect(find.text('选择多个文件'), findsNothing);
    expect(find.byType(TabBar), findsNothing);
  });

  testWidgets('select-book-files keyed button invokes selectLocalFiles', (
    tester,
  ) async {
    final File file = env.createBookFileSync('track_test.txt');
    env.importService.enqueuePickResult(<File>[file]);

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    expect(env.importService.pickLocalFilesCallCount, 0);
    await tester.tap(find.byKey(const ValueKey('select-book-files')));
    await tester.pumpAndSettle();

    expect(env.importService.pickLocalFilesCallCount, 1);
  });

  testWidgets(
    'selected state shows count, continue add, clear, file name/format/size',
    (tester) async {
      final File file = env.createBookFileSync('test_book.txt');
      env.importService.enqueuePickResult(<File>[file]);
      await env.provider.selectLocalFiles();

      await tester.pumpWidget(
        _buildApp(BookImportScreen(provider: env.provider)),
      );
      await tester.pump();

      expect(find.textContaining('已选择'), findsOneWidget);
      expect(find.text('继续添加'), findsOneWidget);
      expect(find.text('清空'), findsOneWidget);
      expect(find.text('test_book.txt'), findsOneWidget);
      expect(find.textContaining('TXT'), findsAtLeast(1));
      expect(find.textContaining('编码'), findsNothing);
      expect(find.textContaining('修改时间'), findsNothing);
      expect(find.byKey(const ValueKey('start-book-import')), findsOneWidget);
    },
  );

  testWidgets('reconnect requires picking a missing book and then confirming', (
    tester,
  ) async {
    final file = env.createBookFileSync('picked.txt');
    env.bookRepository.legacyBooks = [
      Book(
        bookUrl: 'books/first.txt',
        name: '第一本旧书',
        author: '甲',
        origin: 'local',
      ),
      Book(
        bookUrl: 'books/second.txt',
        name: '第二本旧书',
        author: '乙',
        origin: 'local',
      ),
    ];
    env.importService.enqueuePickResult([file]);
    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.tap(find.byKey(const ValueKey('select-book-files')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('文件操作 picked.txt'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('重新关联缺失书籍'));
    await tester.pumpAndSettle();
    expect(find.text('第一本旧书'), findsOneWidget);
    await tester.tap(find.text('第二本旧书'));
    await tester.pumpAndSettle();
    expect(find.text('确认重新关联'), findsOneWidget);
    expect(env.provider.importResults, isEmpty);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(env.provider.importResults, isEmpty);
    expect(env.bookRepository.savedBooks, isEmpty);
  });

  testWidgets('keyed import triggers provider import with real import flow', (
    tester,
  ) async {
    final File file = env.createBookFileSync('test_import.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    expect(env.provider.isImporting, isFalse);

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(env.bookRepository.savedBooks.length, 1);
    expect(env.provider.allImportsSucceeded, isTrue);
  });

  testWidgets('single success returns the persisted book when asked to read', (
    tester,
  ) async {
    final File file = env.createBookFileSync('test_success.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();
    Book? result;

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('push-import'),
                onPressed: () async {
                  result = await Navigator.of(context).push<Book>(
                    MaterialPageRoute<Book>(
                      builder: (_) => BookImportScreen(provider: env.provider),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('push-import')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('start-book-import')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(find.text('成功导入 1 本书籍'), findsOneWidget);
    expect(find.text('Open'), findsNothing);
    await tester.tap(find.text('立即阅读'));
    await tester.pumpAndSettle();
    expect(result, same(env.bookRepository.savedBooks.single));
    expect(result?.bookUrl, 'books/test_success.txt');
    expect(find.text('Open'), findsOneWidget);
    expect(find.byKey(const ValueKey('start-book-import')), findsNothing);
  });

  testWidgets('failure stays, shows sanitized inline error and keyed retry', (
    tester,
  ) async {
    final File file = env.createBookFileSync('test_fail.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('push-import'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BookImportScreen(provider: env.provider),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('push-import')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsNothing);
    expect(find.byKey(const ValueKey('retry-book-import')), findsOneWidget);

    expect(find.textContaining('SQLITE'), findsNothing);
    expect(find.textContaining('/private/'), findsNothing);
    expect(find.textContaining('书籍信息保存失败'), findsOneWidget);

    env.txtParser.failForBasenames.remove(path.basename(file.path));
    await tester.tap(find.byKey(const ValueKey('retry-book-import')));
    await tester.pumpAndSettle();

    expect(find.text('Open'), findsNothing);
    expect(find.text('成功导入 1 本书籍'), findsOneWidget);
    await tester.tap(find.text('返回书架'));
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('system back after retry success returns to the caller', (
    tester,
  ) async {
    final File file = env.createBookFileSync('retry_transition.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                key: const ValueKey('push-retry'),
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => BookImportScreen(provider: env.provider),
                    ),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('push-retry')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('retry-book-import')), findsOneWidget);
    expect(find.text('Open'), findsNothing);

    env.txtParser.failForBasenames.remove(path.basename(file.path));
    await tester.tap(find.byKey(const ValueKey('retry-book-import')));
    await tester.pumpAndSettle();

    expect(find.text('成功导入 1 本书籍'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('goToImport returns a book through GoRouter, or null on back', (
    tester,
  ) async {
    env.importService.enqueuePickResult([env.createBookFileSync('routed.txt')]);
    await env.provider.selectLocalFiles();
    final results = <Book?>[];
    final router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(
            body: TextButton(
              onPressed: () async {
                results.add(await context.goToImport());
              },
              child: const Text('Open'),
            ),
          ),
        ),
        GoRoute(
          path: AppRouter.import,
          builder: (_, _) => BookImportScreen(provider: env.provider),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('立即阅读'));
    await tester.pumpAndSettle();
    expect(results.single?.bookUrl, 'books/routed.txt');

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('返回书架'));
    await tester.pumpAndSettle();
    expect(results.last, isNull);
    expect(results, hasLength(2));
  });

  testWidgets('goToImport can be cancelled without GoRouter', (tester) async {
    final results = <Book?>[];
    await tester.pumpWidget(
      Provider<DatabaseService>.value(
        value: DatabaseService.instance,
        child: _buildApp(
          Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async {
                  results.add(await context.goToImport());
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(results, [null]);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets(
    'partial success can be viewed and only failed books are retried',
    (tester) async {
      final good = env.createBookFileSync('first.txt');
      final bad = env.createBookFileSync('second.txt');
      env.txtParser.failForBasenames.add('second.txt');
      env.importService.enqueuePickResult([good, bad]);
      await env.provider.selectLocalFiles();
      await tester.pumpWidget(
        _buildApp(BookImportScreen(provider: env.provider)),
      );

      await tester.tap(find.byKey(const ValueKey('start-book-import')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('查看已导入'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('first'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('second'),
        ),
        findsNothing,
      );
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();

      env.txtParser.failForBasenames.clear();
      await tester.tap(find.byKey(const ValueKey('retry-book-import')));
      await tester.pumpAndSettle();
      expect(find.text('成功导入 2 本书籍'), findsOneWidget);
      expect(find.text('立即阅读'), findsNothing);
      expect(env.bookRepository.savedBooks.map((b) => b.name), [
        'first',
        'second',
      ]);
    },
  );

  testWidgets('clearing after failure then re-selecting shows start action', (
    tester,
  ) async {
    final File file = env.createBookFileSync('test_clear_fail.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('retry-book-import')), findsOneWidget);

    await tester.tap(find.text('清空'));
    await tester.pump();

    expect(find.byKey(const ValueKey('select-book-files')), findsOneWidget);

    final File file2 = env.createBookFileSync('test_re_add.txt');
    env.importService.enqueuePickResult(<File>[file2]);
    await env.provider.selectLocalFiles();
    await tester.pump();

    expect(find.byKey(const ValueKey('start-book-import')), findsOneWidget);
    expect(find.byKey(const ValueKey('retry-book-import')), findsNothing);
  });

  testWidgets('no overflow at 320x720 with 1.6 text scale', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final File file = env.createBookFileSync('test_overflow.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(1.6)),
            child: child!,
          );
        },
        home: BookImportScreen(provider: env.provider),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
  });

  testWidgets('error detail semantics action opens sanitized dialog', (
    tester,
  ) async {
    final File file = env.createBookFileSync('error_detail_sem.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(find.textContaining('书籍信息保存失败'), findsOneWidget);

    final SemanticsHandle handle = tester.ensureSemantics();
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    const String label = '查看 error_detail_sem.txt 错误详情\n书籍信息保存失败，请稍后重试';

    final SemanticsNode? node = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      label,
    );
    expect(
      node,
      isNotNull,
      reason: 'Must find semantics node labelled "$label"',
    );

    final SemanticsData data = node!.getSemanticsData();
    expect(
      data.hasAction(SemanticsAction.tap),
      isTrue,
      reason: 'Semantics node "$label" must expose SemanticsAction.tap',
    );

    owner.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();

    expect(find.textContaining('错误详情'), findsOneWidget);
    expect(find.textContaining('SQLITE'), findsNothing);
    expect(find.textContaining('/private/'), findsNothing);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pumpAndSettle();
    expect(find.text('关闭'), findsNothing);

    handle.dispose();
  });

  testWidgets('preview semantics action opens preview dialog', (tester) async {
    final File file = env.createBookFileSync('preview_sem.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    final Finder popupButton = find.byType(PopupMenuButton<String>);
    expect(popupButton, findsOneWidget);
    await tester.tap(popupButton);
    await tester.pumpAndSettle();

    final SemanticsHandle handle = tester.ensureSemantics();
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    const String label = '预览 preview_sem.txt\n预览';

    final SemanticsNode? node = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      label,
    );
    expect(
      node,
      isNotNull,
      reason: 'Must find semantics node labelled "$label"',
    );

    final SemanticsData data = node!.getSemanticsData();
    expect(
      data.hasAction(SemanticsAction.tap),
      isTrue,
      reason: 'Semantics node "$label" must expose SemanticsAction.tap',
    );

    owner.performAction(node.id, SemanticsAction.tap);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('预览 - preview_sem.txt'), findsOneWidget);
    expect(find.text('关闭'), findsOneWidget);

    await tester.tap(find.text('关闭'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    handle.dispose();
  });

  testWidgets('delete semantics action removes selected file', (tester) async {
    final File file1 = env.createBookFileSync('del_sem_a.txt');
    final File file2 = env.createBookFileSync('del_sem_b.txt');
    env.importService.enqueuePickResult(<File>[file1, file2]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    expect(env.provider.selectedFiles.length, 2);

    final Finder popupButton = find.byType(PopupMenuButton<String>);
    await tester.tap(popupButton.first);
    await tester.pumpAndSettle();

    final SemanticsHandle handle = tester.ensureSemantics();
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    const String label = '删除 del_sem_a.txt\n删除';

    final SemanticsNode? node = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      label,
    );
    expect(
      node,
      isNotNull,
      reason: 'Must find semantics node labelled "$label"',
    );

    final SemanticsData data = node!.getSemanticsData();
    expect(
      data.hasAction(SemanticsAction.tap),
      isTrue,
      reason: 'Semantics node "$label" must expose SemanticsAction.tap',
    );

    owner.performAction(node.id, SemanticsAction.tap);
    await tester.pumpAndSettle();

    expect(env.provider.selectedFiles.length, 1);
    expect(find.text('del_sem_a.txt'), findsNothing);
    expect(find.text('del_sem_b.txt'), findsOneWidget);

    handle.dispose();
  });

  testWidgets('error detail semantics target RenderBox rect >=48', (
    tester,
  ) async {
    final File file = env.createBookFileSync('rect_err.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();
    await env.provider.importSelectedFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    final SemanticsHandle handle = tester.ensureSemantics();
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;
    const String label = '查看 rect_err.txt 错误详情\n书籍信息保存失败，请稍后重试';

    final SemanticsNode? node = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      label,
    );
    expect(
      node,
      isNotNull,
      reason: 'Must find semantics node labelled "$label"',
    );

    expect(
      node!.rect.width,
      greaterThanOrEqualTo(48),
      reason: 'error detail semantics target width must be >=48',
    );
    expect(
      node.rect.height,
      greaterThanOrEqualTo(48),
      reason: 'error detail semantics target height must be >=48',
    );

    handle.dispose();
  });

  testWidgets('popup menu item semantics target RenderBox rect >=48', (
    tester,
  ) async {
    final File file = env.createBookFileSync('rect_menu.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();
    await env.provider.importSelectedFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    final Finder popupButton = find.byType(PopupMenuButton<String>);
    await tester.tap(popupButton);
    await tester.pumpAndSettle();

    final SemanticsHandle handle = tester.ensureSemantics();
    final owner = tester.binding.renderViews.single.owner!.semanticsOwner!;

    const String previewLabel = '预览 rect_menu.txt\n预览';
    final SemanticsNode? previewNode = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      previewLabel,
    );
    expect(
      previewNode,
      isNotNull,
      reason: 'Must find semantics node labelled "$previewLabel"',
    );
    expect(
      previewNode!.rect.height,
      greaterThanOrEqualTo(48),
      reason: 'preview popup menu item height must be >=48',
    );

    const String deleteLabel = '删除 rect_menu.txt\n删除';
    final SemanticsNode? deleteNode = _findSemanticsNodeByLabel(
      owner.rootSemanticsNode!,
      deleteLabel,
    );
    expect(
      deleteNode,
      isNotNull,
      reason: 'Must find semantics node labelled "$deleteLabel"',
    );
    expect(
      deleteNode!.rect.height,
      greaterThanOrEqualTo(48),
      reason: 'delete popup menu item height must be >=48',
    );

    handle.dispose();
  });

  testWidgets('empty state survives 320px at text scale 2.0', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: BookImportScreen(provider: env.provider),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('select-book-files')), findsOneWidget);
  });

  testWidgets('selected state survives 320px at text scale 2.0', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final File file = env.createBookFileSync('adaptive_sel.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: BookImportScreen(provider: env.provider),
      ),
    );
    await tester.pump();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('start-book-import')), findsOneWidget);
  });

  testWidgets('importing holds at max DT with real in-flight operation', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final _CompleterTxtParser completerParser = _CompleterTxtParser();
    final BookImportProvider heldProvider = BookImportProvider(
      importService: env.importService,
      txtParser: completerParser,
      epubParser: EpubParser(),
      pdfParser: PdfParser(),
      bookRepository: env.bookRepository,
      chapterRepository: env.chapterRepository,
      fileService: env.fileService,
    );
    addTearDown(heldProvider.dispose);

    final File file = env.createBookFileSync('held_importing.txt');
    env.importService.enqueuePickResult(<File>[file]);
    await heldProvider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: BookImportScreen(provider: heldProvider),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pump();

    expect(heldProvider.isImporting, isTrue);
    expect(find.text('\u6b63\u5728\u5bfc\u5165 0/1'), findsOneWidget);
    expect(tester.takeException(), isNull);

    completerParser.bookCompleter.complete(
      Book(
        bookUrl: file.path,
        name: path.basenameWithoutExtension(file.path),
        author: 'Test Author',
      ),
    );
    completerParser.chapterCompleter.complete(<BookChapter>[
      BookChapter(
        bookUrl: file.path,
        url: '${file.path}#0',
        title: 'Chapter 1',
        index: 0,
      ),
    ]);
    await tester.pumpAndSettle();
  });

  testWidgets('failed state survives 320px at text scale 2.0', (tester) async {
    tester.view.physicalSize = const Size(320, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final File file = env.createBookFileSync('adaptive_failed.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) {
          return MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2.0)),
            child: child!,
          );
        },
        home: BookImportScreen(provider: env.provider),
      ),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('retry-book-import')), findsOneWidget);
  });

  testWidgets('raw SQLITE and path details are absent from rendered error', (
    tester,
  ) async {
    final File file = env.createBookFileSync('sanitize_sql.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    final Finder allText = find.byType(Text);
    bool hasRawSecret = false;
    for (final element in allText.evaluate()) {
      final Text text = element.widget as Text;
      final String? data = text.data;
      if (data != null) {
        if (data.contains('SQLITE') ||
            data.contains('/private/') ||
            data.contains('constraint failed')) {
          hasRawSecret = true;
        }
      }
    }
    expect(
      hasRawSecret,
      isFalse,
      reason: 'no raw SQLITE, file path, or schema details in UI',
    );

    expect(find.textContaining('书籍信息保存失败'), findsWidgets);
  });

  testWidgets('error detail dialog exposes only sanitized detail', (
    tester,
  ) async {
    final File file = env.createBookFileSync('detail_sanitize.txt');
    env.txtParser.failForBasenames.add(path.basename(file.path));
    env.importService.enqueuePickResult(<File>[file]);
    await env.provider.selectLocalFiles();

    await tester.pumpWidget(
      _buildApp(BookImportScreen(provider: env.provider)),
    );
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('start-book-import')));
    await tester.pumpAndSettle();

    await tester.tap(find.textContaining('书籍信息保存失败'));
    await tester.pumpAndSettle();

    expect(find.textContaining('错误详情'), findsOneWidget);

    final Finder dialogContent = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(Text),
    );
    bool hasSecret = false;
    for (final element in dialogContent.evaluate()) {
      final Text text = element.widget as Text;
      final String? data = text.data;
      if (data != null &&
          (data.contains('SQLITE') || data.contains('/private/'))) {
        hasSecret = true;
      }
    }
    expect(
      hasSecret,
      isFalse,
      reason: 'error detail dialog must not expose raw secrets',
    );
  });

  group('delete affordances', () {
    testWidgets(
      'successful row has no delete action; failed row remains deletable',
      (tester) async {
        final File good = env.createBookFileSync('will_succeed.txt');
        final File bad = env.createBookFileSync('will_fail.txt');
        env.txtParser.failForBasenames.add(path.basename(bad.path));
        env.importService.enqueuePickResult(<File>[good, bad]);
        await env.provider.selectLocalFiles();

        await tester.pumpWidget(
          _buildApp(BookImportScreen(provider: env.provider)),
        );
        await tester.pump();

        await tester.tap(find.byKey(const ValueKey('start-book-import')));
        await tester.pumpAndSettle();

        // Successful row: no delete in popup
        final Finder successPopupButton = find.descendant(
          of: find.byKey(ValueKey(good.absolute.path)),
          matching: find.byType(PopupMenuButton<String>),
        );
        await tester.tap(successPopupButton);
        await tester.pumpAndSettle();
        expect(find.text('删除'), findsNothing);
        // Close popup
        await tester.tapAt(const Offset(0, 0));
        await tester.pumpAndSettle();

        // Failed row: delete IS in popup
        final Finder failPopupButton = find.descendant(
          of: find.byKey(ValueKey(bad.absolute.path)),
          matching: find.byType(PopupMenuButton<String>),
        );
        await tester.tap(failPopupButton);
        await tester.pumpAndSettle();
        expect(find.text('删除'), findsOneWidget);
      },
    );
  });

  group('preview dialog sanitization', () {
    testWidgets('preview dialog omits raw absolute path data', (tester) async {
      final File file = env.createBookFileSync('preview_check.txt');
      env.importService.enqueuePickResult(<File>[file]);
      await env.provider.selectLocalFiles();

      await tester.pumpWidget(
        _buildApp(BookImportScreen(provider: env.provider)),
      );
      await tester.pump();

      // Open preview via popup
      final Finder popupButton = find.byType(PopupMenuButton<String>);
      await tester.tap(popupButton);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('预览'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));

      // Dialog content must never include absolute path
      expect(find.textContaining(file.absolute.path), findsNothing);
    });
  });

  group('metadata inspection snackbar', () {
    testWidgets('partial metadata failure surfaces sanitized snackbar', (
      tester,
    ) async {
      final File good = env.createBookFileSync('meta_good.txt');
      final File bad = env.createBookFileSync('meta_bad.txt');
      env.importService.failMetadataForBasenames.add(path.basename(bad.path));
      env.importService.enqueuePickResult(<File>[good, bad]);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultDark),
          home: BookImportScreen(provider: env.provider),
        ),
      );
      await tester.pump();

      await tester.tap(find.byKey(const ValueKey('select-book-files')));
      await tester.pumpAndSettle();

      // Snackbar should show sanitized message with failed file name
      expect(find.textContaining('部分文件信息读取失败'), findsOneWidget);
      expect(find.textContaining('meta_bad.txt'), findsOneWidget);
      final snackbar = tester.widget<SnackBar>(find.byType(SnackBar));
      final foreground = (snackbar.content as Text).style!.color!;
      final background = snackbar.backgroundColor!;
      final a = foreground.computeLuminance();
      final b = background.computeLuminance();
      final ratio = (a > b) ? (a + 0.05) / (b + 0.05) : (b + 0.05) / (a + 0.05);
      expect(ratio, greaterThanOrEqualTo(4.5));
      expect(snackbar.action!.textColor, foreground);
      // But raw path details should be absent
      expect(find.textContaining(bad.absolute.path), findsNothing);
    });
  });
}
