@Tags(['js'])
library;

import 'dart:async';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/network/network_response.dart';
import 'package:legado_ios/apis/network/network_service.dart';
import 'package:legado_ios/services/javascript/javascript_exceptions.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/javascript/js_lib_cache.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late JsEngine engine;
  setUp(() => engine = JsEngine.create());
  tearDown(() {
    engine.dispose();
    JsLibCache();
  });

  test(
    'Apple source libraries retain lexical state and rule completion',
    () async {
      const library = '''
let count = 0;
const result = 'library';
const next = () => ++count;
const libraryResult = () => result;
const initialSource = source.key;
''';
      const rule = '''
let actual = () => [next(), result, libraryResult(), initialSource, source.key];
if (true) { actual(); }
''';
      final first = _source('first', library, result: 'one');
      final second = _source('second', library, result: 'two');
      await engine.evaluate(
        'globalThis.eval = () => { throw Error("eval reached"); };',
      );

      expect(await engine.evaluate(rule, jsContext: first, isolate: true), [
        1,
        'one',
        'library',
        'first',
        'first',
      ]);
      expect(await engine.evaluate(rule, jsContext: second, isolate: true), [
        1,
        'two',
        'library',
        'second',
        'second',
      ]);
      expect(await engine.evaluate(rule, jsContext: first, isolate: true), [
        2,
        'one',
        'library',
        'first',
        'first',
      ]);
      expect(
        await engine.evaluate(
          '''org.jsoup.Jsoup.parse('<p>chapter</p>').select('p').text();''',
          jsContext: first,
        ),
        'chapter',
      );
      expect(await engine.evaluate('typeof next'), 'undefined');
    },
    skip: !Platform.isMacOS && !Platform.isIOS,
  );

  test(
    'a cold library does not block the runtime and cancellation reaches Dio',
    () async {
      final network = _PendingLibraryRequest();
      JsLibCache(networkService: network);
      final cancel = CancelToken();
      final evaluation = engine.evaluate(
        'remoteValue',
        jsContext: _source('remote', 'https://example.invalid/library.js'),
        cancelToken: cancel,
      );
      final failed = expectLater(evaluation, throwsA(isA<DioException>()));
      final downloadToken = await network.started.future;
      try {
        expect(
          await engine.evaluate('6 * 7').timeout(const Duration(seconds: 2)),
          42,
        );
      } finally {
        cancel.cancel();
        network.reply.complete(
          NetworkResponse.mock(data: 'const remoteValue = 1;', statusCode: 200),
        );
      }
      await failed;
      expect(downloadToken.isCancelled, isTrue);
    },
  );

  test('a cold library times out and cancels the network request', () async {
    final network = _PendingLibraryRequest();
    JsLibCache(networkService: network);
    final evaluation = engine.evaluate(
      'remoteValue',
      jsContext: _source('remote', 'https://example.invalid/library.js'),
      timeout: Duration.zero,
    );
    final failed = expectLater(
      evaluation,
      throwsA(isA<JavaScriptTimeoutException>()),
    );
    final downloadToken = await network.started.future;
    try {
      await failed;
      expect(downloadToken.isCancelled, isTrue);
    } finally {
      network.reply.complete(
        NetworkResponse.mock(data: 'const remoteValue = 1;', statusCode: 200),
      );
    }
  });
}

JSContext _source(String key, String library, {String? result}) => JSContext(
  result: result,
  initialVariables: {
    'source': {'key': key, 'jsLib': library},
  },
);

class _PendingLibraryRequest implements NetworkService {
  final started = Completer<CancelToken>();
  final reply = Completer<NetworkResponse>();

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
  }) {
    started.complete(cancelToken!);
    return reply.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
