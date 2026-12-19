import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/pages/book/audio/audio_play_state.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_player_controls.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_progress_bar.dart';
import 'package:legado_ios/pages/book/bookmark/widgets/bookmark_add_dialog.dart';
import 'package:legado_ios/pages/book/bookmark/widgets/bookmark_list_item.dart';
import 'package:legado_ios/pages/book/video/video_fullscreen_page.dart';
import 'package:legado_ios/pages/book/video/video_reader_page.dart';
import 'package:legado_ios/pages/book/video/widgets/video_player_controls.dart';
import 'package:legado_ios/pages/book/video/widgets/video_progress_bar.dart';
import 'package:legado_ios/providers/bookmark_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;
  late Database testDb;
  final dbService = DatabaseService.instance;

  setUp(() async {
    environment = await TestEnvironment.setup(
      sharedPrefs: const <String, Object>{'onboarding_completed': true},
    );
    testDb = await openDatabase(inMemoryDatabasePath, version: 1);
    await dbService.setTestDatabase(testDb);
    await dbService.recreateSchemaForTest(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
    await environment.tearDown();
  });

  group('发布书签和媒体控件补测', () {
    test('书签 Provider 新增、编辑、删除和批量删除有效', () async {
      final bookRepository = BookRepository(databaseService: dbService);
      await bookRepository.insertOrUpdateBook(_book());

      final provider = BookmarkProvider(databaseService: dbService);
      addTearDown(provider.dispose);
      await provider.loadBookmarks();
      expect(provider.bookmarkCount, 0);

      final first = _bookmark(2026052101, chapterName: '第一章');
      expect(await provider.addBookmark(first), isTrue);
      expect(provider.bookmarkCount, 1);
      expect(provider.bookmarks.single.content, '原始备注');

      expect(await provider.addBookmark(first.copyWith(time: 2026052102)), isFalse);
      expect(provider.errorMessage, '该位置已有书签');

      final edited = first.copyWith(content: '编辑后的备注');
      expect(await provider.updateBookmark(edited), isTrue);
      expect(provider.bookmarks.single.content, '编辑后的备注');

      expect(await provider.deleteBookmark(first.time), isTrue);
      expect(provider.bookmarkCount, 0);

      final second = _bookmark(
        2026052103,
        chapterName: '第二章',
        chapterIndex: 1,
        chapterPos: 20,
      );
      final third = _bookmark(
        2026052104,
        chapterName: '第三章',
        chapterIndex: 2,
        chapterPos: 30,
      );
      expect(await provider.addBookmark(second), isTrue);
      expect(await provider.addBookmark(third), isTrue);

      provider.toggleSelectionMode();
      provider.toggleSelectAll();
      expect(provider.isAllSelected, isTrue);
      expect(provider.selectedCount, 2);
      expect(await provider.deleteSelectedBookmarks(), 2);
      expect(provider.isSelectionMode, isFalse);
      expect(provider.bookmarkCount, 0);
    });

    testWidgets('书签添加弹窗和列表项菜单可触发', (tester) async {
      Bookmark? added;
      var tapCount = 0;
      var longPressCount = 0;
      var editCount = 0;
      var deleteCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ListView(
              children: [
                Builder(
                  builder: (context) => ElevatedButton(
                    onPressed: () async {
                      added = await BookmarkAddDialog.show(
                        context,
                        _bookmark(2026052105),
                      );
                    },
                    child: const Text('打开添加书签'),
                  ),
                ),
                BookmarkListItem(
                  bookmark: _bookmark(2026052106, chapterName: '菜单章节'),
                  isSelectionMode: false,
                  isSelected: false,
                  onTap: () => tapCount += 1,
                  onLongPress: () => longPressCount += 1,
                  onEdit: () => editCount += 1,
                  onDelete: () => deleteCount += 1,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      await tester.tap(find.text('打开添加书签'));
      await _pumpShort(tester);
      expect(find.text('添加书签'), findsOneWidget);
      expect(find.text('备注（可选）'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '新增备注');
      await tester.tap(find.text('添加'));
      await _pumpShort(tester);
      expect(added?.content, '新增备注');

      await tester.tap(find.textContaining('菜单章节'));
      await _pumpShort(tester);
      await tester.longPress(find.textContaining('菜单章节'));
      await _pumpShort(tester);
      await tester.tap(find.byIcon(Icons.more_vert));
      await _pumpShort(tester);
      await tester.tap(find.text('编辑'));
      await _pumpShort(tester);
      await tester.tap(find.byIcon(Icons.more_vert));
      await _pumpShort(tester);
      await tester.tap(find.text('删除'));
      await _pumpShort(tester);

      expect(tapCount, 1);
      expect(longPressCount, 1);
      expect(editCount, 1);
      expect(deleteCount, 1);
    });

    testWidgets('音频播放控件和进度条可触发', (tester) async {
      var toggleCalls = 0;
      var previousCalls = 0;
      var nextCalls = 0;
      final seekPositions = <Duration>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                AudioPlayerControlsView(
                  playState: AudioPlayState.paused,
                  isPlaying: false,
                  canPlayPrevious: true,
                  canPlayNext: true,
                  onPrevious: () => previousCalls += 1,
                  onTogglePlayPause: () => toggleCalls += 1,
                  onNext: () => nextCalls += 1,
                ),
                AudioProgressBarView(
                  duration: const Duration(minutes: 3),
                  position: const Duration(seconds: 30),
                  bufferedPosition: const Duration(minutes: 1),
                  onSeek: seekPositions.add,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.byTooltip('播放'), findsOneWidget);
      expect(find.text('00:30'), findsOneWidget);
      expect(find.text('03:00'), findsOneWidget);

      await tester.tap(find.byTooltip('播放'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('上一章'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('下一章'));
      await _pumpShort(tester);
      await tester.drag(find.byType(Slider), const Offset(80, 0));
      await _pumpShort(tester);

      expect(toggleCalls, 1);
      expect(previousCalls, 1);
      expect(nextCalls, 1);
      expect(seekPositions, isNotEmpty);
    });

    testWidgets('视频播放控件、快进快退和进度条可触发', (tester) async {
      var toggleCalls = 0;
      var rewindCalls = 0;
      var fastForwardCalls = 0;
      var previousCalls = 0;
      var nextCalls = 0;
      final seekPositions = <Duration>[];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            backgroundColor: Colors.black,
            body: Column(
              children: [
                VideoPlayerControlsView(
                  isPlaying: false,
                  canPlayPrevious: true,
                  canPlayNext: true,
                  onPrevious: () => previousCalls += 1,
                  onRewind: () => rewindCalls += 1,
                  onTogglePlayPause: () => toggleCalls += 1,
                  onFastForward: () => fastForwardCalls += 1,
                  onNext: () => nextCalls += 1,
                ),
                VideoProgressBarView(
                  progress: 0.25,
                  duration: const Duration(minutes: 4),
                  position: const Duration(minutes: 1),
                  onSeek: seekPositions.add,
                ),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.byTooltip('播放'), findsOneWidget);
      expect(find.text('01:00'), findsOneWidget);
      expect(find.text('04:00'), findsOneWidget);

      await tester.tap(find.byTooltip('播放'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('快退 15 秒'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('快进 15 秒'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('上一章'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('下一章'));
      await _pumpShort(tester);
      await tester.drag(find.byType(Slider), const Offset(80, 0));
      await _pumpShort(tester);

      expect(toggleCalls, 1);
      expect(rewindCalls, 1);
      expect(fastForwardCalls, 1);
      expect(previousCalls, 1);
      expect(nextCalls, 1);
      expect(seekPositions, isNotEmpty);
    });

    testWidgets('视频全屏和退出全屏按钮可触发', (tester) async {
      var fullscreenCalls = 0;
      var exitCalls = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Row(
              children: [
                VideoFullscreenButton(
                  onPressed: () => fullscreenCalls += 1,
                ),
                VideoFullscreenExitButton(onPressed: () => exitCalls += 1),
              ],
            ),
          ),
        ),
      );
      await _pumpShort(tester);

      expect(find.byTooltip('全屏'), findsOneWidget);
      expect(find.byTooltip('退出全屏'), findsOneWidget);

      await tester.tap(find.byTooltip('全屏'));
      await _pumpShort(tester);
      await tester.tap(find.byTooltip('退出全屏'));
      await _pumpShort(tester);

      expect(fullscreenCalls, 1);
      expect(exitCalls, 1);
    });
  });
}

Book _book() => Book(
  bookUrl: 'local://release-bookmark-media',
  name: '发布书签媒体测试书',
  author: '发布作者',
  origin: 'local',
  originName: 'release.txt',
  totalChapterNum: 3,
);

Bookmark _bookmark(
  int time, {
  String chapterName = '第一章',
  int chapterIndex = 0,
  int chapterPos = 10,
}) => Bookmark(
  time: time,
  bookUrl: 'local://release-bookmark-media',
  bookName: '发布书签媒体测试书',
  bookAuthor: '发布作者',
  chapterIndex: chapterIndex,
  chapterPos: chapterPos,
  chapterName: chapterName,
  bookText: '发布书签摘录内容',
  content: '原始备注',
);

Future<void> _pumpShort(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  await tester.pump(const Duration(milliseconds: 120));
}
