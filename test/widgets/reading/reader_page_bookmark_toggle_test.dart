import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'bookmark action follows the page across rapid taps and reopening',
    (tester) async {
      final repository = _MemoryBookmarks();
      final service = BookmarkService(bookmarkRepository: repository);
      final reader = _Reader(
        service,
        ReadConfigManager(
          sharedPreferences: await SharedPreferences.getInstance(),
        ),
      );
      addTearDown(service.dispose);
      addTearDown(reader.dispose);
      await tester.binding.setSurfaceSize(const Size(390, 720));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      reader.toggleMenu();
      await tester.pumpWidget(
        ChangeNotifierProvider<ReadBookProvider>.value(
          value: reader,
          child: MaterialApp(
            home: Scaffold(
              body: Consumer<ReadBookProvider>(
                builder: (context, reader, _) => reader.showMenu
                    ? ReaderMenuWidget(
                        onClose: reader.toggleMenu,
                        onShowChapterList: () {},
                        onConfigChanged: (_) {},
                        onAddBookmark: reader.addBookmark,
                        onSourceLogin: () async {},
                      )
                    : const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final bookmark = find.byKey(
        const ValueKey('reader-menu-action-bookmark'),
      );
      final close = find.byKey(const ValueKey('reader-menu-close-button'));
      Future<void> reopen() async {
        await tester.tap(close);
        await tester.pumpAndSettle();
        expect(bookmark, findsNothing);
        reader.toggleMenu();
        await tester.pumpAndSettle();
      }

      String action() => tester.getSemantics(bookmark).label;
      expect(action(), '添加本页书签');
      await tester.tap(bookmark);
      await tester.tap(bookmark);
      await reopen();
      repository.allowInsert.complete();
      await tester.pumpAndSettle();
      expect(action(), '移除本页书签');
      expect(tester.getSemantics(bookmark).value, '本页已加书签');
      expect(repository.bookmarks.single.chapterPos, 0);
      expect(repository.inserts, 1);

      reader.showPage(1);
      await tester.pumpAndSettle();
      expect(action(), '添加本页书签');

      reader.showPage(0);
      await tester.pumpAndSettle();
      await reopen();
      expect(action(), '移除本页书签');
      await tester.tap(bookmark);
      await tester.pumpAndSettle();
      expect(action(), '添加本页书签');
      expect(repository.bookmarks, isEmpty);

      repository.bookmarks.add(
        Bookmark(
          time: 1,
          bookUrl: reader.currentBook.bookUrl,
          bookName: reader.currentBook.name,
          bookAuthor: reader.currentBook.author,
          content: '需要保留的摘录',
        ),
      );
      await reopen();
      await tester.tap(bookmark);
      await tester.pumpAndSettle();
      expect(find.byType(CupertinoAlertDialog), findsOneWidget);
      await tester.tap(find.text('保留'));
      await tester.pumpAndSettle();
      expect(repository.bookmarks.single.content, '需要保留的摘录');
      expect(action(), '移除本页书签');
      await tester.tap(bookmark);
      await tester.pumpAndSettle();
      await tester.tap(find.text('移除'));
      await tester.pumpAndSettle();
      expect(repository.bookmarks, isEmpty);

      repository.bookmarks.add(
        Bookmark(
          time: 2,
          bookName: reader.currentBook.name,
          bookAuthor: reader.currentBook.author,
        ),
      );
      await reopen();
      expect(action(), '旧书签请在全部书签中管理');
      await tester.tap(bookmark);
      await tester.pumpAndSettle();
      expect(repository.bookmarks.single.time, 2);
      expect(repository.inserts, 1);
      await tester.pumpWidget(const SizedBox.shrink());
      RuleJsExecutor.instance.dispose();
    },
  );
}

class _Reader extends ReadBookProvider {
  _Reader(BookmarkService bookmarks, ReadConfigManager config)
    : super(
        readingStatsRepository: ReadingStatsRepository(),
        effectiveReplaceService: EffectiveReplaceService.instance,
        bookmarkService: bookmarks,
        configService: config,
        brightnessService: ScreenBrightnessControlService(),
        ttsService: TTSService(),
        readingService: BookReadingService(),
      );

  @override
  final Book currentBook = Book(
    bookUrl: 'book.txt',
    name: '测试书',
    author: '测试作者',
    origin: 'local',
  );

  @override
  BookChapter get currentChapter => BookChapter(
    bookUrl: currentBook.bookUrl,
    url: '1',
    title: '第一章',
    index: 0,
  );

  @override
  int get currentChapterIndex => 0;

  @override
  TextPage get currentPage => TextPage(
    lines: const [],
    title: '第一章',
    pageIndex: _page,
    totalPages: 2,
    chapterIndex: 0,
    chapterTitle: '第一章',
    width: 360,
    height: 620,
    textStart: _page * 10,
    textEnd: _page * 10 + 9,
  );

  int _page = 0;

  void showPage(int index) {
    _page = index;
    notifyListeners();
  }
}

class _MemoryBookmarks extends BookmarkRepository {
  final bookmarks = <Bookmark>[];
  final allowInsert = Completer<void>();
  int inserts = 0;

  @override
  Future<List<Bookmark>> getAllBookmarks() async => List.of(bookmarks);

  @override
  Future<Bookmark?> findBookmark({
    required String bookName,
    required String bookAuthor,
    required int chapterIndex,
    required int chapterPos,
    String? bookUrl,
  }) async => bookmarks
      .where(
        (bookmark) =>
            bookmark.bookName == bookName &&
            bookmark.bookAuthor == bookAuthor &&
            (bookmark.bookUrl == bookUrl || bookmark.bookUrl == null) &&
            bookmark.chapterIndex == chapterIndex &&
            bookmark.chapterPos == chapterPos,
      )
      .firstOrNull;

  @override
  Future<int> insertBookmark(Bookmark bookmark) async {
    inserts++;
    await allowInsert.future;
    bookmarks.add(bookmark);
    return 1;
  }

  @override
  Future<int> deleteBookmark(int time) async {
    final before = bookmarks.length;
    bookmarks.removeWhere((bookmark) => bookmark.time == time);
    return before - bookmarks.length;
  }
}
