import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gbk_codec/gbk_codec.dart' show gbk_bytes;
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('自动目录规则不把正文中的简介字段划分为章节', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'txt_toc_false_positive_',
    );
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/false_positive.txt');
    final longBody = List.filled(1100, '甲').join();
    await file.writeAsString('''
第一章：开始
　　本章正文。
　　简介：道具甲
$longBody
第二章：继续
　　本章正文。
　　简介：道具乙
$longBody
第三章：结束
　　本章正文。
　　简介：道具丙
''');
    final parser = TxtParser();

    final chapters = await parser.parseChapters(file);

    expect(chapters.map((chapter) => chapter.title), <String>[
      '第一章：开始',
      '第二章：继续',
      '第三章：结束',
    ]);
  });

  test('重复章节标题按目录中的位置读取对应正文', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'txt_duplicate_heading_',
    );
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/duplicate_heading.txt');
    await file.writeAsString('''
第一章：启程
　　旧世界正文。
第二章：过渡
　　过渡正文。
第一章：启程
　　新世界正文。
第二章：收尾
　　收尾正文。
''');
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    expect(chapters.map((chapter) => chapter.title), <String>[
      '第一章：启程',
      '第二章：过渡',
      '第一章：启程',
      '第二章：收尾',
    ]);

    final content = await parser.getChapterContent(file, chapters[2]);
    expect(content, contains('新世界正文'));
    expect(content, isNot(contains('旧世界正文')));
  });

  test('章节范围经数据库保存后仍能读取重名章节正文', () async {
    final env = await TestEnvironment.setup(separateApplicationSupport: true);
    addTearDown(env.tearDown);
    final databaseService = DatabaseService.instance;
    final db = await openDatabase(inMemoryDatabasePath, singleInstance: false);
    await databaseService.recreateSchemaForTest(db);
    await databaseService.setTestDatabase(db);
    addTearDown(() async {
      databaseService.clearTestDatabase();
      await db.close();
    });
    final file = File('${env.tempDir.path}/persisted_duplicate.txt');
    await file.writeAsString('''
第一章：启程
　　旧世界正文。
第二章：过渡
　　过渡正文。
第一章：启程
　　新世界正文。
第二章：收尾
　　收尾正文。
''');
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final repository = ChapterRepository(databaseService: databaseService);
    await repository.insertOrUpdateChapters(chapters);

    final restored = await repository.getChapterByIndex(file.path, 2);

    expect(restored, isNotNull);
    expect(restored!.start, chapters[2].start);
    expect(restored.end, chapters[2].end);
    final content = await parser.getChapterContent(file, restored);
    expect(content, contains('新世界正文'));
    expect(content, isNot(contains('旧世界正文')));
  });

  test('英文目录从文件首字符开始时仍可自动识别', () async {
    final tempDir = await Directory.systemTemp.createTemp('txt_english_toc_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/english.txt');
    await file.writeAsString('''Chapter 1 Start
First body.
Chapter 2 Continue
Second body.
Chapter 3 End
Third body.
''');

    final chapters = await TxtParser().parseChapters(file);

    expect(chapters.map((chapter) => chapter.title), <String>[
      'Chapter 1 Start',
      'Chapter 2 Continue',
      'Chapter 3 End',
    ]);
  });

  test('失效的章节范围会回退到重新解析', () async {
    final tempDir = await Directory.systemTemp.createTemp('txt_stale_range_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/stale.txt');
    await file.writeAsString('''
第一章：开始
　　正确正文。
第二章：结束
　　结束正文。
''');
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);

    final content = await parser.getChapterContent(
      file,
      chapters.first.copyWith(start: -1, end: 9999),
    );

    expect(content, contains('正确正文'));
  });

  test('UTF-8 中文章节范围和章节大小使用原文件字节偏移', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'txt_utf8_byte_offsets_',
    );
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/utf8_byte_offsets.txt');
    const source = '''
第一章：开始
　　这是第一章正文。
第二章：继续
　　这是第二章正文。
''';
    await file.writeAsString(source);
    final parser = TxtParser();

    final chapters = await parser.parseChapters(file);

    final firstTitleStart = source.indexOf('第一章：开始');
    final secondTitleStart = source.indexOf('第二章：继续');
    final expectedStart = utf8
        .encode(source.substring(0, firstTitleStart))
        .length;
    final expectedEnd = utf8
        .encode(source.substring(0, secondTitleStart))
        .length;

    expect(chapters, hasLength(2));
    expect(chapters.first.start, expectedStart);
    expect(chapters.first.end, expectedEnd);
    expect(chapters.first.chapterSize, expectedEnd - expectedStart);

    final firstContent = await parser.getChapterContent(file, chapters.first);
    expect(firstContent, contains('这是第一章正文'));
    expect(firstContent, isNot(contains('第一章：开始')));
    expect(firstContent, isNot(contains('第二章：继续')));
  });

  test('UTF-8 BOM 不进入章节内容且字节偏移保留 BOM 长度', () async {
    final tempDir = await Directory.systemTemp.createTemp('txt_utf8_bom_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/utf8_bom.txt');
    const source = '''
第一章：开始
　　本章正文甲。
第二章：结束
　　本章正文乙。
''';
    await file.writeAsBytes(<int>[0xEF, 0xBB, 0xBF, ...utf8.encode(source)]);
    final parser = TxtParser();

    final chapters = await parser.parseChapters(file);
    final firstContent = await parser.getChapterContent(file, chapters.first);

    expect(chapters.first.start, 3);
    expect(firstContent, contains('本章正文甲'));
    expect(firstContent, isNot(contains('\uFEFF')));
    expect(firstContent, isNot(contains(chapters.first.title)));
  });

  test('GBK 中文章节使用原文件字节偏移并可按范围读取', () async {
    final tempDir = await Directory.systemTemp.createTemp('txt_gbk_offsets_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/gbk_offsets.txt');
    const source = '''
第一章：开始
　　本章正文甲。
第二章：结束
　　本章正文乙。
''';
    await file.writeAsBytes(gbk_bytes.encode(source));
    final parser = TxtParser();

    final chapters = await parser.parseChapters(file);
    final secondTitleStart = source.indexOf('第二章：结束');
    final expectedFirstEnd = gbk_bytes
        .encode(source.substring(0, secondTitleStart))
        .length;
    final firstContent = await parser.getChapterContent(file, chapters.first);

    expect(chapters, hasLength(2));
    expect(chapters.first.start, 0);
    expect(chapters.first.end, expectedFirstEnd);
    expect(chapters.first.chapterSize, expectedFirstEnd);
    expect(firstContent, contains('本章正文甲'));
    expect(firstContent, isNot(contains(chapters[1].title)));
  });

  test('首个标题前的非空内容保留为前言章节', () async {
    final tempDir = await Directory.systemTemp.createTemp('txt_preface_');
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/preface.txt');
    await file.writeAsString('''
作者：测试作者

第一章：开始
　　本章正文甲。
第二章：结束
　　本章正文乙。
''');
    final parser = TxtParser();

    final chapters = await parser.parseChapters(file);
    final prefaceContent = await parser.getChapterContent(file, chapters.first);

    expect(chapters.map((chapter) => chapter.title), <String>[
      '前言',
      '第一章：开始',
      '第二章：结束',
    ]);
    expect(prefaceContent, contains('作者：测试作者'));
  });

  test('旧版 ASCII 字符范围仍可回退读取正文', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'txt_legacy_ascii_offsets_',
    );
    addTearDown(() => tempDir.delete(recursive: true));
    final file = File('${tempDir.path}/legacy_ascii_offsets.txt');
    const source = '''Chapter 1 Start
First body.
Chapter 2 Continue
Second body.
Chapter 3 End
Third body.
''';
    await file.writeAsString(source);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final legacyStart = source.indexOf('\n') + 1;
    final legacyEnd = source.indexOf('Chapter 2 Continue');

    final content = await parser.getChapterContent(
      file,
      chapters.first.copyWith(start: legacyStart, end: legacyEnd),
    );

    expect(content, contains('First body.'));
    expect(content, isNot(contains('Chapter 1 Start')));
    expect(content, isNot(contains('Chapter 2 Continue')));
  });
}
