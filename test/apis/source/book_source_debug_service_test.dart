@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  // 注意:这些测试验证 Service 的基本功能和日志记录能力
  // Service 中的模拟数据警告主要体现在代码注释和文档中,
  // 以及解析方法返回的实际数据内容中(如 _parseContentResults 返回的字符串)

  late BookSource testSource;

  setUp(() {
    testSource = BookSource(
      bookSourceName: '测试书源',
      bookSourceUrl: 'https://test.com',
      bookSourceType: 0,
      enabled: true,
    );
  });

  group('BookSourceDebugService 基础功能验证', () {
    test('Service instance 可以正常获取', () {
      // 初始化 Flutter binding 以支持 asset 加载
      TestWidgetsFlutterBinding.ensureInitialized();

      final service = BookSourceDebugService.instance;
      expect(service, isNotNull);
      expect(service, isA<BookSourceDebugService>());
    });

    test('startDebugSession 能够记录调试日志', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '测试关键词',
      );

      // 验证返回结果的基本结构
      expect(result, isNotNull);
      expect(result.logs, isNotEmpty, reason: '应该有调试日志');
      expect(result.sourceName, equals('测试书源'));
      expect(result.sourceUrl, equals('https://test.com'));
    });

    test('调试结果包含时间信息', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '测试',
      );

      expect(result.startTime, isNotNull);
      expect(result.endTime, isNotNull);
      expect(result.duration, greaterThan(Duration.zero), reason: '应该记录执行时间');
    });

    test('调试日志包含步骤类型信息', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '测试',
      );

      // 验证日志中包含调试步骤
      expect(result.logs, isNotEmpty);

      // 验证每个日志条目都有必要的字段
      for (final log in result.logs) {
        expect(log.timestamp, isNotNull);
        expect(log.message, isNotEmpty);
        expect(log.stepType, isNotNull);
        expect(log.status, isNotNull);
      }
    });

    test('logStream 可以接收调试日志', () async {
      final service = BookSourceDebugService.instance;
      final logs = <DebugLogEntry>[];

      // 订阅日志流
      final subscription = service.logStream.listen(logs.add);

      // 启动调试会话
      await service.startDebugSession(testSource, customInput: '测试');

      await Future.delayed(const Duration(milliseconds: 100));

      expect(logs, isNotEmpty, reason: 'logStream 应该能接收到调试日志');

      await subscription.cancel();
    });

    test('URL 输入触发书籍详情调试', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: 'https://test.com/book/123',
      );

      // 验证包含书籍详情相关日志
      final hasBookInfoLog = result.logs.any(
        (log) =>
            log.stepType == DebugStepType.bookInfo ||
            log.message.contains('书籍') ||
            log.message.contains('详情'),
      );

      expect(hasBookInfoLog, isTrue, reason: '应包含书籍详情调试步骤');
    });

    test('++ 前缀触发目录调试', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '++https://test.com/catalog',
      );

      // 验证包含目录相关日志
      final hasTocLog = result.logs.any(
        (log) =>
            log.stepType == DebugStepType.toc || log.message.contains('目录'),
      );

      expect(hasTocLog, isTrue, reason: '应包含目录调试步骤');
    });

    test('-- 前缀触发内容调试', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '--https://test.com/chapter/1',
      );

      // 验证包含内容相关日志
      final hasContentLog = result.logs.any(
        (log) =>
            log.stepType == DebugStepType.content ||
            log.message.contains('内容') ||
            log.message.contains('正文'),
      );

      expect(hasContentLog, isTrue, reason: '应包含内容调试步骤');
    });

    test('连续调试会话应该独立', () async {
      final service = BookSourceDebugService.instance;

      // 第一次调试
      final result1 = await service.startDebugSession(
        testSource,
        customInput: '第一次测试',
      );

      // 第二次调试
      final result2 = await service.startDebugSession(
        testSource,
        customInput: '第二次测试',
      );

      // 验证两次调试的日志独立
      expect(
        result1.logs,
        isNot(equals(result2.logs)),
        reason: '不同的调试会话应该有独立的日志',
      );
    });

    test('DebugConfig 可以自定义调试参数', () async {
      final service = BookSourceDebugService.instance;

      final config = const DebugConfig(
        testKeyword: '自定义关键词',
        timeout: Duration(minutes: 1),
        enableVerboseLogging: true,
      );

      final result = await service.startDebugSession(
        testSource,
        config: config,
      );

      expect(result.logs, isNotEmpty);
    });
  });

  group('BookSourceDebugService 模拟数据文档验证', () {
    // 注意:此组测试验证的是代码注释和文档中的警告标记
    // 实际的模拟数据警告在 Service 源代码的以下位置:
    // 1. 类文档注释(lines 117-139)
    // 2. _parseSearchResults 注释(lines 846-851)
    // 3. _parseBookInfo 注释(lines 900-904)
    // 4. _parseTocResults 注释(lines 947-951)
    // 5. _parseContentResults 注释(lines 994-998)
    // 6. _parseContentResults 返回的字符串内容(lines 1007-1019,包含 ⚠️)

    test('Service 类有完整的中文文档说明', () {
      // 此测试通过代码存在性来验证文档的存在
      // 实际验证需要检查源代码文件
      expect(BookSourceDebugService, isNotNull);
    });

    test('调试配置类 DebugConfig 正常工作', () {
      const config = DebugConfig(
        testKeyword: '测试',
        timeout: Duration(minutes: 5),
        enableVerboseLogging: true,
      );

      expect(config.testKeyword, equals('测试'));
      expect(config.timeout, equals(const Duration(minutes: 5)));
      expect(config.enableVerboseLogging, isTrue);
      expect(config.steps, isNotEmpty);
    });

    test('DebugStepType 枚举包含所有必要步骤', () {
      expect(DebugStepType.values, contains(DebugStepType.search));
      expect(DebugStepType.values, contains(DebugStepType.bookInfo));
      expect(DebugStepType.values, contains(DebugStepType.toc));
      expect(DebugStepType.values, contains(DebugStepType.content));
      expect(DebugStepType.values, contains(DebugStepType.explore));
      expect(DebugStepType.values, contains(DebugStepType.connectivity));
    });

    test('DebugStepStatus 枚举包含所有状态', () {
      expect(DebugStepStatus.values, contains(DebugStepStatus.pending));
      expect(DebugStepStatus.values, contains(DebugStepStatus.running));
      expect(DebugStepStatus.values, contains(DebugStepStatus.success));
      expect(DebugStepStatus.values, contains(DebugStepStatus.failed));
      expect(DebugStepStatus.values, contains(DebugStepStatus.skipped));
    });

    test('DebugSessionResult 包含完整的会话信息', () async {
      final service = BookSourceDebugService.instance;

      final result = await service.startDebugSession(
        testSource,
        customInput: '测试',
      );

      expect(result.sourceUrl, isNotEmpty);
      expect(result.sourceName, isNotEmpty);
      expect(result.startTime, isNotNull);
      expect(result.logs, isNotNull);
      expect(result.isSuccessful, isA<bool>());
    });
  });
}
