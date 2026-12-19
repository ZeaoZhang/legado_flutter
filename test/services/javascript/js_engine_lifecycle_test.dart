@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/network/network_response.dart';
import 'package:legado_ios/apis/network/network_service_interface.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';

class _SlowNetworkService implements INetworkService {
  final Duration delay;
  final String body;
  bool requestStarted = false;

  _SlowNetworkService({required this.delay, required this.body});

  @override
  Future<NetworkResponse> request(
    String url, {
    String method = 'GET',
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
    String? encoding,
    CancelToken? cancelToken,
  }) async {
    requestStarted = true;
    await Future<void>.delayed(delay);
    return NetworkResponse.mock(data: body, statusCode: 200);
  }

  @override
  Future<NetworkResponse> get(
    String url, {
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'GET',
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> post(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'POST',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> put(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'PUT',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }

  @override
  Future<NetworkResponse> delete(
    String url, {
    dynamic data,
    Map<String, dynamic>? queryParameters,
    Map<String, dynamic>? headers,
    Duration? timeout,
  }) {
    return request(
      url,
      method: 'DELETE',
      data: data,
      queryParameters: queryParameters,
      headers: headers,
      timeout: timeout,
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JsEngine lifecycle', () {
    late JsEngine engine;

    setUp(() async {
      engine = JsEngine.create();
      await engine.initialize();
    });

    tearDown(() {
      engine.dispose();
    });

    test('recovers on the next evaluation after a JS parse error', () async {
      expect(
        () => engine.evaluateWithContext("JSON.parse('{')"),
        throwsA(isA<JavaScriptEvaluationException>()),
      );

      final result = await engine.evaluateWithContext('21 + 21');

      expect(result, 42);
    });

    test('captured JS errors keep the runtime usable', () async {
      await expectLater(
        engine.evaluateWithContext(
          "JSON.parse('{')",
          isolate: true,
          captureErrors: true,
        ),
        throwsA(isA<JavaScriptEvaluationException>()),
      );

      final result = await engine.evaluateWithContext(
        '21 + 21',
        isolate: true,
        captureErrors: true,
      );

      expect(result, 42);
    });

    test(
      'honors a deferred recycle request without disposing mid-call',
      () async {
        final first = await engine.evaluateWithContext('1 + 1');
        expect(first, 2);

        engine.requestRuntimeRecycle('unit-test');

        final second = await engine.evaluateWithContext('2 + 2');
        expect(second, 4);
      },
    );

    test('does not recycle by evaluation count by default', () async {
      await engine.evaluateWithContext(
        'globalThis.__legadoThresholdMarker = 7',
        globalScope: true,
      );

      for (var i = 0; i < 85; i++) {
        expect(await engine.evaluateWithContext('1 + 1'), 2);
      }

      expect(
        await engine.evaluateWithContext('globalThis.__legadoThresholdMarker'),
        7,
      );
    });

    test('ignores dispose on shared singleton', () async {
      engine.dispose();
      engine = JsEngine.create();
      await engine.initialize();

      final shared = JsEngine.instance;
      await shared.initialize();
      expect(await shared.evaluateWithContext('20 + 22'), 42);

      shared.dispose();

      expect(await JsEngine.instance.evaluateWithContext('21 + 21'), 42);
      await JsEngine.resetInstance();
    });

    test(
      'preserves recycle suspension before shared singleton exists',
      () async {
        engine.dispose();
        engine = JsEngine.create();
        await engine.initialize();
        await JsEngine.resetInstance();

        JsEngine.suspendRecycle();
        final shared = JsEngine.instance;
        await shared.initialize();
        shared.requestRuntimeRecycle('unit-test');

        await shared.evaluateWithContext(
          'globalThis.__legadoSuspendMarker = 42',
          globalScope: true,
        );
        expect(
          await shared.evaluateWithContext('globalThis.__legadoSuspendMarker'),
          42,
        );

        JsEngine.resumeRecycle();
        await JsEngine.resetInstance();
      },
    );

    test(
      'concurrent callers are serialized and leave the engine usable',
      () async {
        final futures = <Future<bool>>[];

        for (var caller = 0; caller < 16; caller++) {
          for (var iteration = 0; iteration < 50; iteration++) {
            futures.add(() async {
              if ((caller + iteration) % 17 == 0) {
                await expectLater(
                  engine.evaluateWithContext(
                    "JSON.parse('{')",
                    isolate: true,
                    captureErrors: true,
                  ),
                  throwsA(isA<JavaScriptEvaluationException>()),
                );
                return true;
              }

              final result = await engine.evaluateWithContext(
                '$caller + $iteration',
                isolate: true,
              );
              return result == caller + iteration;
            }());
          }
        }

        expect(await Future.wait(futures), everyElement(isTrue));
        expect(await engine.evaluateWithContext('21 + 21'), 42);
      },
    );

    test(
      'recycle request is quarantined when native runtime replacement is disabled',
      () async {
        engine.dispose();
        engine = JsEngine.create(allowRuntimeReplacement: false);
        await engine.initialize();

        await engine.evaluateWithContext(
          'globalThis.__legadoRecycleMarker = 99',
          globalScope: true,
        );
        final generation = engine.runtimeGeneration;
        final suppressedBefore = engine.recycleSuppressedCount;

        engine.requestRuntimeRecycle('unit-test-disabled-policy');

        expect(
          await engine.evaluateWithContext('globalThis.__legadoRecycleMarker'),
          99,
        );
        expect(engine.runtimeGeneration, generation);
        expect(engine.recycleSuppressedCount, suppressedBefore + 1);
      },
    );

    test('defers dispose until the active evaluation finishes', () async {
      engine.dispose();

      final slowNetwork = _SlowNetworkService(
        delay: const Duration(milliseconds: 50),
        body: "var slowValue = 'ok';",
      );
      engine = JsEngine.create(networkService: slowNetwork);
      await engine.initialize();

      final pending = engine.evaluateWithContext('''
var scriptUrl = 'https://example.com/slow.js';
eval(java.importScript(scriptUrl));
slowValue;
''');

      while (!slowNetwork.requestStarted) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }

      engine.dispose();

      await expectLater(pending, completion('ok'));
      expect(
        () => engine.evaluateWithContext('1 + 1'),
        throwsA(isA<JavaScriptEngineInitException>()),
      );
    });
  });
}
