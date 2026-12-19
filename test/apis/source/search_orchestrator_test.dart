// 搜索编排器单元测试
//
// 验证 Quick/Background Pass 双阶段搜索策略

import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/apis/source/search_orchestrator.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_book.dart';

void main() {
  group('SearchOrchestrator 基础功能测试', () {
    test('空书源列表返回空结果', () async {
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(),
        searchSource: (source, keyword, cancelToken, context) async {
          return [];
        },
      );

      final results = await orchestrator.search('test', []);
      expect(results, isEmpty);
    });

    test('单书源搜索正常返回', () async {
      final source = _createMockSource('source1');
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(),
        searchSource: (source, keyword, cancelToken, context) async {
          return [_createSearchBook('Book1', 'Author1', source.bookSourceUrl)];
        },
      );

      final results = await orchestrator.search('test', [source]);

      expect(results.length, 1);
      expect(results[0].name, 'Book1');
      expect(orchestrator.phase, SearchPhase.completed);
    });

    test('多书源搜索结果合并', () async {
      final sources = List.generate(3, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(),
        searchSource: (source, keyword, cancelToken, context) async {
          final index = sources.indexOf(source);
          return [
            _createSearchBook(
              'Book$index',
              'Author$index',
              source.bookSourceUrl,
            ),
          ];
        },
      );

      final results = await orchestrator.search('test', sources);

      expect(results.length, 3);
    });

    test('相同书籍去重并合并书源', () async {
      final sources = List.generate(3, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(),
        searchSource: (source, keyword, cancelToken, context) async {
          // 所有书源返回相同的书
          return [
            _createSearchBook('SameBook', 'SameAuthor', source.bookSourceUrl),
          ];
        },
      );

      final results = await orchestrator.search('test', sources);

      // 应该只有一本书，但 origins 包含所有书源
      expect(results.length, 1);
      expect(results[0].origins.length, 3);
    });
  });

  group('SearchOrchestrator 并发控制测试', () {
    test('并发数不超过 maxConcurrency', () async {
      int maxConcurrent = 0;
      int currentConcurrent = 0;

      final sources = List.generate(20, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 5,
          quickPassMaxSources: 20,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          currentConcurrent++;
          if (currentConcurrent > maxConcurrent) {
            maxConcurrent = currentConcurrent;
          }
          await Future.delayed(const Duration(milliseconds: 50));
          currentConcurrent--;
          return [];
        },
      );

      await orchestrator.search('test', sources);

      expect(maxConcurrent, lessThanOrEqualTo(5));
    });

    test('单源超时触发取消', () async {
      final source = _createMockSource('slow_source');
      bool wasCancelled = false;

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          sourceTimeout: Duration(milliseconds: 100),
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          try {
            // 模拟慢速请求
            await Future.delayed(const Duration(seconds: 5));
            return [];
          } on DioException catch (e) {
            if (e.type == DioExceptionType.cancel) {
              wasCancelled = true;
            }
            rethrow;
          }
        },
      );

      await orchestrator.search('test', [source]);

      // 由于超时机制，搜索应该在 100ms 左右完成
      final state = orchestrator.sourceStates[source.bookSourceUrl];
      expect(state?.isCompleted, isTrue);
      expect(state?.isSuccess, isFalse);
    });
  });

  group('SearchOrchestrator Quick/Background Pass 测试', () {
    test('Quick Pass 达到目标书籍数后提前结束', () async {
      final sources = List.generate(20, (i) => _createMockSource('source$i'));
      int searchedCount = 0;

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 2,
          quickPassTargetBooks: 5,
          quickPassMaxSources: 20,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          searchedCount++;
          await Future.delayed(const Duration(milliseconds: 10));
          // 每个书源返回 2 本不同的书
          final index = sources.indexOf(source);
          return [
            _createSearchBook(
              'Book${index}a',
              'Author$index',
              source.bookSourceUrl,
            ),
            _createSearchBook(
              'Book${index}b',
              'Author$index',
              source.bookSourceUrl,
            ),
          ];
        },
      );

      await orchestrator.search('test', sources);

      // 由于并发限制和提前结束，不应该搜索所有 20 个书源
      expect(searchedCount, lessThan(20));
      expect(orchestrator.results.length, greaterThanOrEqualTo(5));
    });

    test('Quick Pass 书源数限制', () async {
      final sources = List.generate(30, (i) => _createMockSource('source$i'));
      final searchedSources = <String>[];
      final phasePerSource = <String, SearchPhase>{};

      // 使用 late 延迟初始化
      late final SearchOrchestrator orchestrator;

      orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 16,
          quickPassMaxSources: 10,
          quickPassTargetBooks: 1000, // 设置很高，不会提前结束
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          searchedSources.add(source.bookSourceUrl);
          phasePerSource[source.bookSourceUrl] = orchestrator.phase;
          return [];
        },
      );

      await orchestrator.search('test', sources);

      // 统计各阶段处理的书源数
      final quickPassCount = phasePerSource.values
          .where((p) => p == SearchPhase.quick)
          .length;
      final backgroundCount = phasePerSource.values
          .where((p) => p == SearchPhase.background)
          .length;

      // Quick Pass 应该处理前 10 个书源
      expect(quickPassCount, 10);
      // Background Pass 应该处理剩余 20 个书源
      expect(backgroundCount, 20);
    });

    test('onQuickPassComplete 回调触发', () async {
      final sources = List.generate(15, (i) => _createMockSource('source$i'));
      List<SearchBook>? quickPassResults;

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(quickPassMaxSources: 5),
        searchSource: (source, keyword, cancelToken, context) async {
          return [_createSearchBook('Book', 'Author', source.bookSourceUrl)];
        },
        onQuickPassComplete: (books) {
          quickPassResults = books;
        },
      );

      await orchestrator.search('test', sources);

      expect(quickPassResults, isNotNull);
      expect(quickPassResults!.length, greaterThan(0));
    });
  });

  group('SearchOrchestrator 取消测试', () {
    test('取消后停止搜索', () async {
      final sources = List.generate(10, (i) => _createMockSource('source$i'));
      int completedSearches = 0;

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 2,
          quickPassMaxSources: 10,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          await Future.delayed(const Duration(milliseconds: 50));
          if (!cancelToken.isCancelled) {
            completedSearches++;
          }
          return [];
        },
      );

      // 延迟后取消
      Future.delayed(const Duration(milliseconds: 80), () {
        orchestrator.cancel('测试取消');
      });

      await orchestrator.search('test', sources);

      expect(orchestrator.phase, SearchPhase.cancelled);
      expect(completedSearches, lessThan(10));
    });
  });

  group('SearchOrchestrator 进度回调测试', () {
    test('进度回调正确触发', () async {
      final sources = List.generate(5, (i) => _createMockSource('source$i'));
      final progressUpdates = <SearchProgress>[];

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(quickPassMaxSources: 5),
        searchSource: (source, keyword, cancelToken, context) async {
          return [];
        },
        onProgress: (progress) {
          progressUpdates.add(progress);
        },
      );

      await orchestrator.search('test', sources);

      // 应该有 5 次进度更新（每完成一个书源）
      expect(progressUpdates.length, 5);
      expect(progressUpdates.last.completedSources, 5);
    });

    test('增量结果回调正确触发', () async {
      final sources = List.generate(3, (i) => _createMockSource('source$i'));
      final resultUpdates = <List<SearchBook>>[];

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(quickPassMaxSources: 3),
        searchSource: (source, keyword, cancelToken, context) async {
          final index = sources.indexOf(source);
          return [
            _createSearchBook(
              'Book$index',
              'Author$index',
              source.bookSourceUrl,
            ),
          ];
        },
        onResults: (books, phase) {
          resultUpdates.add(books);
        },
      );

      await orchestrator.search('test', sources);

      // 每个书源返回结果时都应该触发回调
      expect(resultUpdates.length, 3);
    });
  });

  group('SearchOrchestrator 精确搜索测试', () {
    test('精确搜索过滤非匹配结果', () async {
      final source = _createMockSource('source1');
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(precisionSearch: true),
        searchSource: (source, keyword, cancelToken, context) async {
          return [
            _createSearchBook('测试书籍', 'Author', source.bookSourceUrl),
            _createSearchBook('其他书籍', 'Author', source.bookSourceUrl),
            _createSearchBook('测试其他', 'Author', source.bookSourceUrl),
          ];
        },
      );

      final results = await orchestrator.search('测试', [source]);

      // 精确搜索只保留以关键词开头的结果
      expect(results.length, 2); // "测试书籍" 和 "测试其他"
      expect(results.every((b) => b.name.startsWith('测试')), isTrue);
    });
  });

  group('SearchOrchestrator 请求上下文测试', () {
    test('每个书源使用独立的请求上下文', () async {
      final sources = List.generate(5, (i) => _createMockSource('source$i'));
      final traceIds = <String>{};

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(quickPassMaxSources: 5),
        searchSource: (source, keyword, cancelToken, context) async {
          traceIds.add(context.traceId);
          return [];
        },
      );

      await orchestrator.search('test', sources);

      // 每个书源应该有唯一的 traceId
      expect(traceIds.length, 5);
    });
  });

  group('SearchOrchestrator 指标测试', () {
    test('搜索完成后指标正确记录', () async {
      final sources = List.generate(5, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(quickPassMaxSources: 5),
        searchSource: (source, keyword, cancelToken, context) async {
          await Future.delayed(const Duration(milliseconds: 10));
          final index = sources.indexOf(source);
          return [
            _createSearchBook(
              'Book$index',
              'Author$index',
              source.bookSourceUrl,
            ),
          ];
        },
      );

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      expect(metrics!.totalSources, 5);
      expect(metrics.quickPassSources, 5);
      expect(metrics.backgroundPassSources, 0);
      expect(metrics.successfulSources, 5);
      expect(metrics.failedSources, 0);
      expect(metrics.finalResultCount, 5);
      expect(metrics.ttfrMs, isNotNull);
      expect(metrics.ttfrMs!, greaterThan(0));
      expect(metrics.totalDurationMs, greaterThan(0));
      expect(metrics.wasCancelled, isFalse);
    });

    test('TTFR 记录首个结果时间', () async {
      final sources = List.generate(3, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          quickPassMaxSources: 3,
          maxConcurrency: 1, // 串行执行
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          final index = sources.indexOf(source);
          if (index == 0) {
            // 第一个书源延迟 50ms
            await Future.delayed(const Duration(milliseconds: 50));
            return [_createSearchBook('Book0', 'Author', source.bookSourceUrl)];
          }
          return [];
        },
      );

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      expect(metrics!.ttfrMs, isNotNull);
      expect(metrics.ttfrMs!, greaterThanOrEqualTo(50));
    });

    test('Quick Pass 提前达标记录指标', () async {
      final sources = List.generate(20, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 2,
          quickPassTargetBooks: 5,
          quickPassMaxSources: 20,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          await Future.delayed(const Duration(milliseconds: 10));
          // 每个书源返回 2 本不同的书
          final index = sources.indexOf(source);
          return [
            _createSearchBook(
              'Book${index}a',
              'Author$index',
              source.bookSourceUrl,
            ),
            _createSearchBook(
              'Book${index}b',
              'Author$index',
              source.bookSourceUrl,
            ),
          ];
        },
      );

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      expect(metrics!.quickPassEarlyExit, isTrue);
      expect(metrics.timeToTargetMs, isNotNull);
      expect(metrics.finalResultCount, greaterThanOrEqualTo(5));
    });

    test('取消搜索正确记录指标', () async {
      final sources = List.generate(10, (i) => _createMockSource('source$i'));
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          maxConcurrency: 2,
          quickPassMaxSources: 10,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          await Future.delayed(const Duration(milliseconds: 50));
          return [];
        },
      );

      // 延迟后取消
      Future.delayed(const Duration(milliseconds: 80), () {
        orchestrator.cancel('测试取消');
      });

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      expect(metrics!.wasCancelled, isTrue);
    });

    test('指标可序列化为 Map', () async {
      final source = _createMockSource('source1');
      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(),
        searchSource: (source, keyword, cancelToken, context) async {
          return [_createSearchBook('Book1', 'Author1', source.bookSourceUrl)];
        },
      );

      await orchestrator.search('test', [source]);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);

      final map = metrics!.toMap();
      expect(map, isA<Map<String, dynamic>>());
      expect(map['total_sources'], 1);
      expect(map['final_result_count'], 1);
      expect(map.containsKey('ttfr_ms'), isTrue);
      expect(map.containsKey('success_rate'), isTrue);
      expect(map.containsKey('cancel_hit_rate'), isTrue);
    });
  });

  group('SearchOrchestrator 模式切换测试', () {
    test('Legacy 模式：所有书源并发搜索', () async {
      final sources = List.generate(15, (i) => _createMockSource('source$i'));
      final searchedSources = <String>[];

      final orchestrator = SearchOrchestrator(
        config: SearchOrchestratorConfig.legacy(),
        searchSource: (source, keyword, cancelToken, context) async {
          searchedSources.add(source.bookSourceUrl);
          return [_createSearchBook('Book', 'Author', source.bookSourceUrl)];
        },
      );

      await orchestrator.search('test', sources);

      // Legacy 模式应该搜索所有书源
      expect(searchedSources.length, 15);
      expect(orchestrator.phase, SearchPhase.completed);
    });

    test('Legacy 模式：不区分 Quick/Background Pass', () async {
      final sources = List.generate(20, (i) => _createMockSource('source$i'));

      final orchestrator = SearchOrchestrator(
        config: SearchOrchestratorConfig.legacy(),
        searchSource: (source, keyword, cancelToken, context) async {
          return [_createSearchBook('Book', 'Author', source.bookSourceUrl)];
        },
      );

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      // Legacy 模式：所有书源都算 Quick Pass
      expect(metrics!.quickPassSources, 20);
      expect(metrics.backgroundPassSources, 0);
    });

    test('DualPass 模式：正常分阶段', () async {
      final sources = List.generate(20, (i) => _createMockSource('source$i'));

      final orchestrator = SearchOrchestrator(
        config: const SearchOrchestratorConfig(
          quickPassMaxSources: 10,
          mode: SearchOrchestratorMode.dualPass,
        ),
        searchSource: (source, keyword, cancelToken, context) async {
          return [_createSearchBook('Book', 'Author', source.bookSourceUrl)];
        },
      );

      await orchestrator.search('test', sources);

      final metrics = orchestrator.metrics;
      expect(metrics, isNotNull);
      // DualPass 模式：正常分阶段
      expect(metrics!.quickPassSources, 10);
      expect(metrics.backgroundPassSources, 10);
    });

    test('Legacy 配置工厂方法正确创建', () {
      final config = SearchOrchestratorConfig.legacy(
        maxConcurrency: 8,
        sourceTimeout: const Duration(seconds: 20),
        precisionSearch: true,
      );

      expect(config.mode, SearchOrchestratorMode.legacy);
      expect(config.maxConcurrency, 8);
      expect(config.sourceTimeout, const Duration(seconds: 20));
      expect(config.precisionSearch, true);
      expect(config.enableHealthSort, false);
      expect(config.enableDegradedFilter, false);
    });
  });
}

/// 创建模拟书源
BookSource _createMockSource(String name) {
  return BookSource(
    bookSourceUrl: 'https://$name.example.com',
    bookSourceName: name,
    bookSourceType: 0,
    enabled: true,
    searchUrl: '/search?q={{key}}',
    weight: 0,
    bookSourceGroup: 'test',
  );
}

/// 创建搜索结果
SearchBook _createSearchBook(String name, String author, String origin) {
  return SearchBook(
    bookUrl: 'https://example.com/book/$name',
    name: name,
    author: author,
    origin: origin,
    originName: 'TestSource',
    origins: {origin},
  );
}
