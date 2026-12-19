import 'dart:convert';
import 'dart:io';

import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';

Future<void> main(List<String> args) async {
  final sourcePath = args.isNotEmpty
      ? args.first
      : '../booksource_example/booksource_10.json';
  final file = File(sourcePath);
  if (!await file.exists()) {
    stderr.writeln('Source file not found: $sourcePath');
    exit(1);
  }

  final text = await file.readAsString();
  final data = jsonDecode(text) as List<dynamic>;
  final sources = data
      .map((e) => BookSource.fromJson(e as Map<String, dynamic>))
      .toList();

  // 69书吧 搜索
  final shuba = sources.firstWhere(
    (s) => s.bookSourceName.contains('69书吧'),
    orElse: () => throw Exception('69书吧 source not found'),
  );
  final engine = BookSourceEngine();

  stdout.writeln('[LIVE] Searching 69书吧 for 斗破苍穹...');
  try {
    final res = await engine.searchBooks(shuba, '斗破苍穹', page: 1);
    stdout.writeln('[LIVE] 69书吧 results: ${res.length}');
    if (res.isNotEmpty) {
      stdout.writeln(
        '[LIVE] First: ${res.first.name} - ${res.first.originName}',
      );
      stdout.writeln('[LIVE] URL: ${res.first.bookUrl}');
    }
  } catch (e) {
    stderr.writeln('[LIVE] 69书吧 search error: $e');
  }

  // 笔趣阁 发现
  final biqu = sources.firstWhere(
    (s) => s.bookSourceName.trim() == '笔趣阁',
    orElse: () => throw Exception('笔趣阁 source not found'),
  );
  final explore = BookSourceExploreService();
  final kinds = explore.getExploreKinds(biqu);
  stdout.writeln(
    '[LIVE] 笔趣阁 explore kinds: ${kinds.map((k) => k.title).toList()}',
  );
  if (kinds.isNotEmpty) {
    final rule = kinds.firstWhere(
      (k) => k.url.contains('/category/'),
      orElse: () => kinds.first,
    );
    stdout.writeln('[LIVE] Exploring: ${rule.title} -> ${rule.url}');
    final result = await explore.explore(biqu, rule, page: 1);
    stdout.writeln('[LIVE] Explore books: ${result.books.length}');
    if (result.books.isNotEmpty) {
      stdout.writeln(
        '[LIVE] First: ${result.books.first.name} - ${result.books.first.originName}',
      );
      stdout.writeln('[LIVE] URL: ${result.books.first.bookUrl}');
    }
  }
}
