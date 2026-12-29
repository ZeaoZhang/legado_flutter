import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/services/backup/transfer_archive.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

class _SingleFilePicker extends FilePicker {
  _SingleFilePicker(this.path);

  final String path;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    expect(allowMultiple, isFalse);
    return FilePickerResult([
      PlatformFile(
        name: p.basename(path),
        size: File(path).lengthSync(),
        path: path,
      ),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const shareChannel = MethodChannel('dev.fluttercommunity.plus/share');
  late TestEnvironment env;
  late Database db;
  final dbService = DatabaseService.instance;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
    db = await openDatabase(p.join(env.tempDir.path, 'library.db'), version: 3);
    await dbService.recreateSchemaForTest(db);
    await dbService.setTestDatabase(db);
  });

  tearDown(() async {
    await db.close();
    dbService.clearTestDatabase();
    await env.tearDown();
  });

  Future<void> pumpUntil(
    WidgetTester tester,
    Finder finder, {
    Future<void> Function()? action,
    bool preview = false,
  }) async {
    if (action != null) await tester.runAsync(action);
    // SQLite, archive compression and sharing complete on the real event
    // loop. Fake frame counts cannot bound that work under parallel load.
    final elapsed = Stopwatch()..start();
    while (elapsed.elapsed < const Duration(seconds: 10)) {
      await tester.pump(const Duration(milliseconds: 100));
      final view = tester.widget<BackupSettingsView>(
        find.byType(BackupSettingsView),
      );
      if (finder.evaluate().isNotEmpty && (preview || !view.isLoading)) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
    }
    final view = tester.widget<BackupSettingsView>(
      find.byType(BackupSettingsView),
    );
    fail('未等到 $finder，当前状态 ${view.statusMessage}，加载中 ${view.isLoading}');
  }

  testWidgets('自动备份写入失败保留开关并提示', (tester) async {
    await tester.runAsync(
      () =>
          db.execute('''CREATE TEMP TRIGGER reject_auto BEFORE INSERT ON config
      WHEN NEW.key = 'auto_backup' BEGIN SELECT RAISE(ABORT, 'full'); END'''),
    );
    await tester.pumpWidget(
      Provider<DatabaseService>.value(
        value: dbService,
        child: const MaterialApp(home: BackupSettingsPage()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    final toggle = find.text('启用自动备份');
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await pumpUntil(
      tester,
      find.textContaining('备份设置保存失败'),
      action: () => tester.tap(toggle),
    );
    expect(find.text('备份间隔'), findsNothing);
  });

  testWidgets('导出数据取消或失败后不再停留在正在导出状态', (tester) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    Object? shareResult = '';
    final shares = <List<String>>[];
    messenger.setMockMethodCallHandler(shareChannel, (call) async {
      shares.add(List<String>.from(call.arguments['paths'] as List));
      if (shareResult is Exception) throw shareResult;
      return shareResult;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(shareChannel, null));

    await tester.pumpWidget(
      Provider<DatabaseService>.value(
        value: dbService,
        child: const MaterialApp(home: BackupSettingsPage()),
      ),
    );
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('导出数据'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();

    await pumpUntil(
      tester,
      find.text('导出文件已生成，已取消分享'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('正在导出数据...'), findsNothing);
    expect(find.text('导出文件已生成，已取消分享'), findsOneWidget);
    expect(find.text(p.basename(shares.single.single)), findsOneWidget);

    shareResult = PlatformException(code: 'failed');
    await pumpUntil(
      tester,
      find.text('导出文件已生成，但分享失败'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('正在导出数据...'), findsNothing);

    for (final share in shares) {
      expect(find.text(p.basename(share.single)), findsOneWidget);
    }

    shareResult = 'ok';
    await pumpUntil(
      tester,
      find.text('导出成功'),
      action: () => tester.tap(find.text('导出数据')),
    );
    expect(find.text('导出成功'), findsOneWidget);
    final backups = p.join(env.docsDir.path, 'backups');
    final files = Directory(backups).listSync().map((file) => file.path);
    final paths = shares.map((share) => share.single).toList();
    expect(paths, hasLength(3));
    expect(files, unorderedEquals(paths));
    for (final path in paths) {
      expect(p.dirname(path), backups);
      expect(p.extension(path), '.legado');
      expect(find.text(p.basename(path)), findsOneWidget);
    }
    final saved = find.text(p.basename(paths.first));
    await tester.ensureVisible(saved);
    await tester.pumpAndSettle();
    await tester.tap(saved);
    await tester.pumpAndSettle();
    await tester.tap(find.text('分享备份文件'));
    await tester.pumpAndSettle();
    expect(shares.last, [paths.first]);
  });

  testWidgets('导入归档先预览，取消不写入，确认后重新加载偏好和书架', (tester) async {
    final settings = (await tester.runAsync(
      () async => SettingsProvider(
        settingsService: SettingsService(await SharedPreferences.getInstance()),
      ),
    ))!;
    final books = BookshelfProvider(databaseService: dbService);
    addTearDown(settings.dispose);
    addTearDown(books.dispose);
    final archive = p.join(env.tempDir.path, 'transfer.legado');
    await tester.runAsync(() async {
      await settings.initialize();
      await settings.updateGeneral(
        (general) => general.copyWith(showUnread: false),
      );
      await TransferArchive().create(archive);
      await settings.updateGeneral(
        (general) => general.copyWith(showUnread: true),
      );
      await db.insert('books', {
        'book_url': 'https://example.org/receiver',
        'name': '本机书籍',
        'origin': 'https://example.org',
      });
      await books.loadBooks();
    });
    FilePicker.platform = _SingleFilePicker(archive);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          Provider<DatabaseService>.value(value: dbService),
          ChangeNotifierProvider.value(value: settings),
          ChangeNotifierProvider.value(value: books),
        ],
        child: const MaterialApp(home: BackupSettingsPage()),
      ),
    );
    Future<void> preview() async {
      await pumpUntil(
        tester,
        find.text('数据导入预览'),
        preview: true,
        action: () => tester.tap(find.text('导入数据')),
      );
      await tester.pumpAndSettle();
    }

    await preview();
    await pumpUntil(
      tester,
      find.text('已取消导入，当前数据未变更'),
      action: () => tester.tap(find.text('取消')),
    );
    await tester.pumpAndSettle();
    expect(settings.general.showUnread, isTrue);
    expect(books.allBooks.single.name, '本机书籍');
    expect(
      Directory(p.join(env.docsDir.path, 'backups')).existsSync(),
      isFalse,
    );

    await preview();
    await pumpUntil(
      tester,
      find.text('导入成功'),
      action: () => tester.tap(find.text('确认导入')),
    );
    expect(settings.general.showUnread, isFalse);
    expect(books.allBooks, isEmpty);
    final snapshots = Directory(p.join(env.docsDir.path, 'backups')).listSync();
    expect(p.extension(snapshots.single.path), '.db');
  });
}
