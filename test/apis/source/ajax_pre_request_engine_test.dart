@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:test/test.dart' show Tags;
import 'package:legado_ios/apis/source/ajax_pre_request_engine.dart';
import 'package:legado_ios/apis/source/ajax_fetcher.dart';
import 'package:legado_ios/apis/source/ajax_request_batch.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';

class _FakeAjaxFetcher implements AjaxFetcher {
  List<AjaxRequest> lastRequests = [];

  @override
  Future<Map<String, String>> executeBatch(List<AjaxRequest> requests) async {
    lastRequests = requests;
    final results = <String, String>{};
    for (final request in requests) {
      results[request.cacheKey] = 'OK';
    }
    return results;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AjaxPreRequestEngine 应正确处理 pendingUrls(List) 并解析 options cacheKey',
    () async {
      final jsEngine = JsEngine.create();
      final fetcher = _FakeAjaxFetcher();
      final engine = AjaxPreRequestEngine.withFetcher(
        maxIterations: 3,
        fetcher: fetcher,
      );

      try {
        await jsEngine.initialize();

        const jsCode = r'''
var r = java.ajax("https://example.com/api, {method: 'POST', body: 'x=1'}");
r;
''';

        final result = await engine.executeWithPreRequest(
          jsCode: jsCode,
          jsEngine: jsEngine,
          variableStorage: {},
        );

        // 第 1 次迭代收集待请求 URL，第 2 次迭代命中缓存返回
        expect(engine.currentIteration, equals(2));
        expect(fetcher.lastRequests.length, equals(1));
        expect(fetcher.lastRequests.first.method, equals('POST'));
        expect(
          fetcher.lastRequests.first.url,
          equals('https://example.com/api'),
        );
        expect(fetcher.lastRequests.first.body, equals('x=1'));

        expect(result, equals('OK'));
        expect(
          engine.ajaxCache.containsKey('POST:https://example.com/api:x=1'),
          isTrue,
        );
      } catch (e) {
        // CI/无原生库环境下 flutter_js 可能不可用，保持与现有 js 测试一致的降级策略
        if (e.toString().contains('libquickjs') ||
            e.toString().contains('DynamicLibrary')) {
          print('⚠️  跳过 AjaxPreRequestEngine JS 测试 (原生库不可用): $e');
          return;
        }
        rethrow;
      } finally {
        jsEngine.dispose();
      }
    },
  );
}
