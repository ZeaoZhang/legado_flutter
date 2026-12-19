// test/integration/batch_test_sources_pilot.dart
// 试点测试 - 15个书源小批量验证

@Tags(['network', 'integration', 'js'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/services/enhanced_book_source_fetch_service.dart';

import 'batch_test_sources.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<BookSource> sources;
  late BookSourceEngine engine;

  setUpAll(() async {
    // 读取书源文件
    final jsonFile = findBookSourceBatchFixture();

    final raw = jsonDecode(await jsonFile.readAsString()) as List<dynamic>;
    final allSources = raw
        .map((e) => BookSource.fromJson(e as Map<String, dynamic>))
        .where((s) => s.enabled)
        .toList();

    // 试点: 只取前15个书源
    sources = allSources.take(15).toList();

    // 初始化引擎
    final databaseService = DatabaseService.instance;
    await databaseService.database;
    engine = BookSourceEngine(
      httpClient: HttpClient(),
      fetchService: EnhancedBookSourceFetchService.instance,
    );
  });

  group('试点测试 - 15书源', () {
    test('Day 1 试点测试', () async {
      final runner = BatchTestRunner(
        engine: engine,
        sources: sources,
        timeout: 10000,
      );

      final results = await runner.runBatchTest();

      // 生成报告
      final report = BatchTestRunner.generateReport(results);

      // 保存报告 (使用 pilot 前缀)
      final timestamp = DateTime.now()
          .toIso8601String()
          .split('T')[0]
          .replaceAll('-', '');
      await BatchTestRunner.saveReport(
        report,
        outputPath: 'docs/test_results/pilot_day1_$timestamp.json',
      );

      // 断言: 验证工具运行成功
      expect(results.length, equals(15), reason: '应该测试15个书源');
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
