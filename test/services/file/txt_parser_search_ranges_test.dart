import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gbk_codec/gbk_codec.dart' show gbk_bytes;
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/search/search_content_service.dart';

class _CountingFile implements File {
  _CountingFile(this.inner);

  final File inner;
  int bytesRead = 0;
  int fullReads = 0;
  int rangeReads = 0;
  Completer<void>? readStarted;
  Completer<void>? readGate;
  Completer<void>? rangeStarted;
  Completer<void>? rangeGate;

  @override
  String get path => inner.path;

  @override
  Future<int> length() => inner.length();

  @override
  Future<FileStat> stat() => inner.stat();

  @override
  Stream<List<int>> openRead([int? start, int? end]) {
    rangeReads++;
    final stream = inner.openRead(start, end).map((chunk) {
      bytesRead += chunk.length;
      return chunk;
    });
    if (rangeStarted == null && rangeGate == null) return stream;
    return () async* {
      if (rangeStarted != null && !rangeStarted!.isCompleted) {
        rangeStarted!.complete();
      }
      if (rangeGate != null) await rangeGate!.future;
      yield* stream;
    }();
  }

  @override
  Future<Uint8List> readAsBytes() async {
    fullReads++;
    if (readStarted != null && !readStarted!.isCompleted) {
      readStarted!.complete();
    }
    if (readGate != null) await readGate!.future;
    final bytes = await inner.readAsBytes();
    bytesRead += bytes.length;
    return bytes;
  }

  @override
  Future<String> readAsString({Encoding encoding = utf8}) {
    fullReads++;
    return inner.readAsString(encoding: encoding);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;
  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('txt_search_ranges_');
  });
  tearDown(() async {
    await tempDir.delete(recursive: true);
  });

  test('UTF-8 有效字节范围逐章直接读取，不重读整本文件', () async {
    final file = File('${tempDir.path}/utf8.txt');
    final filler = '这是填充正文，用来拉开文件和章节。' * 400;
    await file.writeAsString(
      '第一章 开始\n　　$filler\n第二章 继续\n　　目标段落在第二章。\n第三章 收尾\n　　结束。\n',
    );
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    expect(chapters.length, 3);
    final counting = _CountingFile(file);
    final content = await parser.getChapterContent(
      counting,
      chapters[1],
      charset: 'utf-8',
    );
    expect(content, contains('目标段落在第二章'));
    expect(counting.fullReads, 0);
    expect(counting.rangeReads, 1);
    final rangeSize = chapters[1].end! - chapters[1].start!;
    expect(counting.bytesRead, rangeSize);

    final noCharset = _CountingFile(file);
    final detected = await parser.getChapterContent(noCharset, chapters[1]);
    expect(detected, contains('目标段落在第二章'));
    expect(noCharset.fullReads, 0);
    expect(noCharset.bytesRead, lessThanOrEqualTo(16388 + rangeSize));
  });

  test('GBK 字节范围按保存编码直接解码', () async {
    final file = File('${tempDir.path}/gbk.txt');
    const source = '第一章：开始\n　　甲段正文。\n第二章：继续\n　　乙段正文。\n';
    await file.writeAsBytes(gbk_bytes.encode(source));
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final counting = _CountingFile(file);
    final content = await parser.getChapterContent(
      counting,
      chapters.first,
      charset: 'gbk',
    );
    expect(content, contains('甲段正文'));
    expect(content, isNot(contains(chapters[1].title)));
    expect(counting.fullReads, 0);
    expect(counting.rangeReads, 1);
  });

  test('旧字符偏移兼容路径在一次查询内最多解码一次整本文件', () async {
    final file = File('${tempDir.path}/legacy_chars.txt');
    const source =
        '第一章：开始\n　　旧版甲。\n第二章：继续\n　　旧版乙。\n第三章：收尾\n　　旧版丙。\n';
    await file.writeAsString(source, encoding: utf8);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    // 模拟旧版本保存的字符偏移（不是当前字节偏移）。
    final legacy = [
      chapters[0].copyWith(
        start: source.indexOf('第一章：开始'),
        end: source.indexOf('第二章：继续'),
      ),
      chapters[1].copyWith(
        start: source.indexOf('第二章：继续'),
        end: source.indexOf('第三章：收尾'),
      ),
    ];
    final counting = _CountingFile(file);
    final first = await parser.getChapterContent(
      counting,
      legacy[0],
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    final second = await parser.getChapterContent(
      counting,
      legacy[1],
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    expect(first, contains('旧版甲'));
    expect(second, contains('旧版乙'));
    expect(counting.fullReads, 1);
    expect(counting.rangeReads, 2);
    parser.clearLegacyContentCache();
  });

  test('编码兼容回退按整文件统计乱码，与旧版阈值一致', () async {
    final file = File('${tempDir.path}/compat_fallback.txt');
    final head = <int>[0xB5, ...List.filled(16383, 0x41)];
    final tail = gbk_bytes.encode('锟斤拷' * 4);
    await file.writeAsBytes([...head, ...tail]);
    expect(await file.length(), greaterThan(16384));
    expect(await FileService().detectFileEncoding(file), 'utf-8');
  });

  test('一次搜索内无 charset 时只检测一次编码', () async {
    final file = File('${tempDir.path}/one_detection.txt');
    await file.writeAsString(
      '第一章 开始\n　　甲段正文。\n第二章 继续\n　　乙段正文。\n第三章 收尾\n　　丙段正文。\n',
    );
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    expect(chapters, hasLength(3));
    final counting = _CountingFile(file);
    for (final chapter in chapters) {
      final content = await parser.getChapterContent(
        counting,
        chapter,
        cacheLegacyFullContent: true,
      );
      expect(content, contains('段正文'));
    }
    // 1 次编码采样 + 每章 1 次字节段读取。
    expect(counting.rangeReads, chapters.length + 1);
    expect(counting.fullReads, 0);

    parser.clearLegacyContentCache();
    await parser.getChapterContent(
      counting,
      chapters.first,
      cacheLegacyFullContent: true,
    );
    expect(counting.rangeReads, chapters.length + 3);
  });

  test('取消发生在旧偏移整本读入期间时不复活缓存', () async {
    final file = File('${tempDir.path}/legacy_cancel.txt');
    const source =
        '第一章：开始\n　　旧版甲。\n第二章：继续\n　　旧版乙。\n第三章：收尾\n　　旧版丙。\n';
    await file.writeAsString(source, encoding: utf8);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final legacy = [
      chapters[0].copyWith(
        start: source.indexOf('第一章：开始'),
        end: source.indexOf('第二章：继续'),
      ),
    ];
    final counting = _CountingFile(file);
    counting.readStarted = Completer<void>();
    counting.readGate = Completer<void>();
    final firstFuture = parser.getChapterContent(
      counting,
      legacy[0],
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    await counting.readStarted!.future;
    parser.clearLegacyContentCache();
    counting.readGate!.complete();
    final first = await firstFuture;
    expect(first, contains('旧版甲'));
    expect(counting.fullReads, 1);

    counting.readStarted = null;
    counting.readGate = null;
    final second = await parser.getChapterContent(
      counting,
      legacy[0],
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    expect(second, contains('旧版甲'));
    expect(counting.fullReads, 2);
    parser.clearLegacyContentCache();
  });

  test('取消发生在范围读取后回退旧偏移前时，整本缓存不复活', () async {
    final file = File('${tempDir.path}/legacy_cancel_range.txt');
    const source =
        '第一章：开始\n　　旧版甲。\n第二章：继续\n　　旧版乙。\n第三章：收尾\n　　旧版丙。\n';
    await file.writeAsString(source, encoding: utf8);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final legacy = [
      chapters[1].copyWith(
        start: source.indexOf('第二章：继续'),
        end: source.indexOf('第三章：收尾'),
      ),
    ];
    final counting = _CountingFile(file);
    counting.rangeStarted = Completer<void>();
    counting.rangeGate = Completer<void>();
    final firstFuture = parser.getChapterContent(
      counting,
      legacy.single,
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    await counting.rangeStarted!.future;
    parser.clearLegacyContentCache();
    counting.rangeGate!.complete();
    final first = await firstFuture;
    expect(first, contains('旧版乙'));
    expect(counting.fullReads, 1);

    counting.rangeStarted = null;
    counting.rangeGate = null;
    final second = await parser.getChapterContent(
      counting,
      legacy.single,
      charset: 'utf-8',
      cacheLegacyFullContent: true,
    );
    expect(second, contains('旧版乙'));
    expect(counting.fullReads, 2);
    parser.clearLegacyContentCache();
  });

  test('取消发生在编码探测期间时不写回编码和旧偏移回退缓存', () async {
    final file = File('${tempDir.path}/legacy_cancel_detect.txt');
    const source =
        '第一章：开始\n　　旧版甲。\n第二章：继续\n　　旧版乙。\n第三章：收尾\n　　旧版丙。\n';
    await file.writeAsString(source, encoding: utf8);
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final legacy = chapters[1].copyWith(
      start: source.indexOf('第二章：继续'),
      end: source.indexOf('第三章：收尾'),
    );
    final counting = _CountingFile(file);
    counting.rangeStarted = Completer<void>();
    counting.rangeGate = Completer<void>();
    final firstFuture = parser.getChapterContent(
      counting,
      legacy,
      cacheLegacyFullContent: true,
    );
    await counting.rangeStarted!.future;
    parser.clearLegacyContentCache();
    counting.rangeGate!.complete();
    final first = await firstFuture;
    expect(first, contains('旧版乙'));
    expect(counting.fullReads, 1);

    counting.rangeStarted = null;
    counting.rangeGate = null;
    final rangesBeforeRetry = counting.rangeReads;
    final second = await parser.getChapterContent(
      counting,
      legacy,
      cacheLegacyFullContent: true,
    );
    expect(second, contains('旧版乙'));
    expect(
      counting.rangeReads - rangesBeforeRetry,
      2,
      reason: '新查询必须重新探测编码，再读取章节字节范围',
    );
    expect(counting.fullReads, 2);
    parser.clearLegacyContentCache();
  });

  test('全书搜索取消后不再读取后续章节', () async {
    final file = File('${tempDir.path}/cancel.txt');
    await file.writeAsString(
      '第一章：开始\n　　关键词一。\n第二章：继续\n　　关键词二。\n第三章：收尾\n　　关键词三。\n',
    );
    final parser = TxtParser();
    final chapters = await parser.parseChapters(file);
    final book = Book(bookUrl: file.path, origin: 'local', charset: 'utf-8');
    final counting = _CountingFile(file);
    var reads = 0;
    var hits = 0;
    await for (final _ in SearchContentService().searchInRange(
      book,
      chapters,
      '关键词',
      readChapter: (chapter) async {
        reads++;
        return parser.getChapterContent(
          counting,
          chapter,
          charset: 'utf-8',
          cacheLegacyFullContent: true,
        );
      },
      cancelled: () => hits >= 1,
    )) {
      hits++;
    }
    expect(hits, 1);
    expect(reads, 1);
  });
}
