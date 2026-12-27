import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/backup/transfer_archive.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  final service = DatabaseService.instance;
  late Directory root;
  late Database db;
  late String archive;
  late TransferArchive source;
  late TransferArchive target;
  const book = 'books/same.txt';

  Future<Database> open(String name) async {
    final db = await openDatabase(p.join(root.path, name), version: 3);
    await service.recreateSchemaForTest(db);
    await service.setTestDatabase(db);
    return db;
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    root = await Directory.systemTemp.createTemp('transfer-test-');
    db = await open('source.db');
    archive = p.join(root.path, 'transfer.legado');
    final from = Directory(p.join(root.path, 'from'));
    final to = Directory(p.join(root.path, 'to'));
    source = TransferArchive(
      appData: () async => from,
      documents: () async => from,
      temporary: () async => root,
    );
    target = TransferArchive(
      appData: () async => to,
      documents: () async => to,
      temporary: () async => root,
    );
    final original = await File(
      p.join(from.path, book),
    ).create(recursive: true);
    await original.writeAsString('原书全文');
    final cover = await File(
      p.join(from.path, 'covers', 'same.jpg'),
    ).create(recursive: true);
    await cover.writeAsBytes([255, 216, 255, 217]);
    await db.insert('books', {
      'book_url': book,
      'name': '原书',
      'dur_chapter_pos': 6,
      'custom_cover_url': cover.path,
    });
    await db.insert('book_chapters', {
      'book_url': book,
      'url': '$book#0',
      'title': '目录',
      'index_num': 0,
    });
    await db.insert('reading_progress', {
      'book_url': book,
      'character_index': 6,
    });
    await db.insert('bookmarks', {
      'time': 1,
      'book_url': book,
      'content': '书签',
    });
    await db.insert('text_annotations', {
      'book_url': book,
      'chapter_index': 0,
      'start_offset': 0,
      'end_offset': 1,
      'create_time': 1,
      'update_time': 1,
      'note': '批注',
    });
    await db.insert('servers', {'id': 1, 'password': 'SECRET_TRANSFER_CANARY'});
    await db.insert('config', {
      'key': 'webdav_config',
      'value': 'PRIVATE_WEBDAV_CANARY',
    });
    await ReadingPresets(
      ConfigRepository(),
    ).save('通勤', ReadConfig.defaultConfig);
    await db.insert('rss_sources', {
      'source_url': 'https://feed.example/rss',
      'source_name': '日报',
      'header': 'PRIVATE_RSS_CANARY',
      'rule_title': 'title@text',
    });
    final prefs = await SharedPreferences.getInstance();
    final config = AppConfig.defaults();
    await SettingsService(prefs).saveConfig(
      config.copyWith(general: config.general.copyWith(showUnread: false)),
    );
    await source.create(archive);
    await db.close();
    SharedPreferences.setMockInitialValues({});
    db = await open('target.db');
    await db.insert('config', {
      'key': 'webdav_config',
      'value': 'receiver-only',
    });
    final existing = await File(p.join(to.path, book)).create(recursive: true);
    await existing.writeAsString('接收设备同名文件');
    await db.insert('books', {'book_url': book, 'name': '本机书'});
    await db.insert('servers', {'id': 1, 'password': 'local credential'});
  });

  tearDown(() async {
    service.clearTestDatabase();
    await db.close();
    await root.delete(recursive: true);
  });

  test('换机归档恢复原书、封面、目录、进度和批注，不覆盖同名文件或本机凭据', () async {
    final preview = await target.prepare(archive);
    addTearDown(preview.dispose);
    expect(preview.originals, 1);
    expect(preview.includesSettings, isTrue);
    expect(preview.rssSources, 1);
    expect(await db.query('rss_sources'), isEmpty);
    final settings = SettingsService(await SharedPreferences.getInstance());
    expect((await settings.loadConfig()).general.showUnread, isTrue);
    expect(preview.missingSourceCount, 0);
    expect(preview.booksWithMissingSources, 0);
    final contents = String.fromCharCodes(await File(archive).readAsBytes());
    for (final marker in [
      'SECRET_TRANSFER_CANARY',
      'PRIVATE_WEBDAV_CANARY',
      'PRIVATE_RSS_CANARY',
    ]) {
      expect(contents, isNot(contains(marker)));
    }
    expect(preview.covers, 1);
    expect((await db.query('books')).single['name'], '本机书');
    await File(archive).delete();

    await preview.restore();
    final row = (await db.query('books')).single;
    final restored = row['book_url'] as String;
    expect(restored, isNot(book));
    expect(
      await File(p.join(root.path, 'to', restored)).readAsString(),
      '原书全文',
    );
    expect(await File(row['custom_cover_url'] as String).readAsBytes(), [
      255,
      216,
      255,
      217,
    ]);
    expect(
      await File(p.join(root.path, 'to', book)).readAsString(),
      '接收设备同名文件',
    );
    expect(row['dur_chapter_pos'], 6);
    expect((await db.query('book_chapters')).single['url'], '$restored#0');
    expect((await db.query('reading_progress')).single['book_url'], restored);
    expect((await db.query('reading_progress')).single['character_index'], 6);
    expect((await db.query('bookmarks')).single['book_url'], restored);
    expect((await db.query('bookmarks')).single['content'], '书签');
    expect((await db.query('text_annotations')).single['book_url'], restored);
    expect((await db.query('text_annotations')).single['note'], '批注');
    expect((await db.query('servers')).single['password'], 'local credential');
    expect((await db.query('rss_sources')).single['rule_title'], 'title@text');
    expect((await settings.loadConfig()).general.showUnread, isFalse);
    expect((await ReadingPresets(ConfigRepository()).load()).single.name, '通勤');
    expect(await ConfigRepository().getValue('webdav_config'), 'receiver-only');
  });

  test('单文件补齐缺失书源，同地址保留本机规则和凭据', () async {
    const missing = 'https://missing.example';
    const installed = 'https://installed.example';
    final onlineArchive = p.join(root.path, 'online.legado');
    final receiver = db;
    final sender = await open('online-sender.db');
    try {
      await sender.insert('book_sources', {
        'book_source_url': missing,
        'book_source_name': '同名书源',
        'header': '{"User-Agent":"Reader/1.0","Cookie":"SOURCE_LOGIN_CANARY"}',
        'variable': 'SOURCE_VARIABLE_CANARY',
        'rule_search': '{"bookList":".book"}',
      });
      await sender.insert('book_sources', {
        'book_source_url': installed,
        'book_source_name': '归档内的同地址书源',
      });
      for (final (index, origin) in [missing, missing, installed].indexed) {
        await sender.insert('books', {
          'book_url': '$origin/book/$index',
          'origin': origin,
          'origin_name': '同名书源',
          'name': '在线书籍 $index',
        });
      }
      await source.create(onlineArchive);
    } finally {
      await service.setTestDatabase(receiver);
      await sender.close();
    }
    await db.insert('book_sources', {
      'book_source_url': installed,
      'book_source_name': '同名书源',
      'header': 'receiver header',
    });

    final preview = await target.prepare(onlineArchive);
    addTearDown(preview.dispose);
    expect(preview.bookSources, 2);
    expect(preview.missingSourceCount, 0);
    expect(preview.booksWithMissingSources, 0);
    final bytes = String.fromCharCodes(await File(onlineArchive).readAsBytes());
    expect(bytes, isNot(contains('SOURCE_LOGIN_CANARY')));
    expect(bytes, isNot(contains('SOURCE_VARIABLE_CANARY')));
    expect(await db.query('book_sources'), hasLength(1));
    await preview.restore();
    final rows = await db.query('book_sources');
    expect(
      rows.singleWhere((r) => r['book_source_url'] == installed)['header'],
      'receiver header',
    );
    expect(
      rows.singleWhere((r) => r['book_source_url'] == missing)['rule_search'],
      '{"bookList":".book"}',
    );
    expect(
      rows.singleWhere((r) => r['book_source_url'] == missing)['header'],
      '{"User-Agent":"Reader/1.0"}',
    );
  });

  test('旧版书库归档仍可导入，提示缺少的书源且不更改本机设置', () async {
    final sender = await open('legacy.db');
    await sender.insert('books', {
      'book_url': 'https://legacy.example/book',
      'origin': 'https://legacy.example',
      'name': '旧版在线书',
    });
    await sender.close();
    await service.setTestDatabase(db);
    final bytes = await File(p.join(root.path, 'legacy.db')).readAsBytes();
    final manifest = utf8.encode(
      jsonEncode({
        'version': 1,
        'files': [
          {
            'name': 'library.db',
            'size': bytes.length,
            'sha256': sha256.convert(bytes).toString(),
          },
        ],
      }),
    );
    await File(archive).writeAsBytes([
      ...ascii.encode('LEGADO\u0000\u0001'),
      ...(ByteData(4)..setUint32(0, manifest.length)).buffer.asUint8List(),
      ...manifest,
      ...bytes,
    ]);
    final preview = await target.prepare(archive);
    addTearDown(preview.dispose);
    expect(preview.includesSettings, isFalse);
    expect(preview.missingSourceCount, 1);
    expect(preview.booksWithMissingSources, 1);
    await preview.restore();
    expect((await db.query('books')).single['name'], '旧版在线书');
    expect(await ConfigRepository().getValue('webdav_config'), 'receiver-only');
  });

  test('含登录凭据的订阅地址不生成可分享文件', () async {
    await db.insert('rss_sources', {
      'source_url': 'https://feed.example/rss?access_token=private',
    });
    final file = File(p.join(root.path, 'sensitive.legado'));
    await expectLater(target.create(file.path), throwsFormatException);
    expect(await file.exists(), isFalse);
    expect(
      (await db.query('rss_sources')).single['source_url'],
      'https://feed.example/rss?access_token=private',
    );
  });

  test('载荷损坏拒绝预览，不触碰接收端', () async {
    final bytes = await File(archive).readAsBytes();
    bytes[bytes.length - 1] ^= 1;
    await File(archive).writeAsBytes(bytes);
    await expectLater(target.prepare(archive), throwsFormatException);
    expect((await db.query('books')).single['name'], '本机书');
    expect(
      await File(p.join(root.path, 'to', book)).readAsString(),
      '接收设备同名文件',
    );
  });

  test('拒绝清单中的路径穿越和符号链接输入', () async {
    final original = await File(archive).readAsBytes();
    final changed = String.fromCharCodes(
      original,
    ).replaceFirst('library.db', '../live.db');
    await File(archive).writeAsBytes(changed.codeUnits);
    await expectLater(target.prepare(archive), throwsFormatException);
    await File(archive).writeAsBytes(original);
    final link = Link(p.join(root.path, 'alias.legado'));
    await link.create(archive);
    await expectLater(target.prepare(link.path), throwsFormatException);
    expect((await db.query('books')).single['name'], '本机书');
  });

  test('实际数据库插入失败回滚所有书库记录和新素材', () async {
    await db.execute(
      '''CREATE TRIGGER fail_restore BEFORE INSERT ON books
        WHEN NEW.name = '原书' BEGIN SELECT RAISE(ABORT, 'restore failed'); END''',
    );
    final preview = await target.prepare(archive);
    addTearDown(preview.dispose);
    await expectLater(preview.restore(), throwsA(isA<DatabaseException>()));
    expect(await db.query('rss_sources'), isEmpty);
    expect(await ReadingPresets(ConfigRepository()).load(), isEmpty);
    final settings = SettingsService(await SharedPreferences.getInstance());
    expect((await settings.loadConfig()).general.showUnread, isTrue);
    expect((await db.query('books')).single['name'], '本机书');
    final files = await Directory(
      p.join(root.path, 'to'),
    ).list(recursive: true).where((e) => e is File).toList();
    expect(files.map((e) => e.path), [p.join(root.path, 'to', book)]);
  });
}
