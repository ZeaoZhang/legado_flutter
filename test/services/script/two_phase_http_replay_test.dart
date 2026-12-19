@Tags(['js'])
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_engine.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RuleAnalyzer two-phase HTTP replay', () {
    late RuleAnalyzer analyzer;

    setUp(() async {
      await JsEngine.resetSharedInstance();
      analyzer = RuleAnalyzer();
    });

    tearDown(() async {
      await JsEngine.resetSharedInstance();
    });

    test(
      'captures and replays java.ajax, HTTP java.get, and java.post in order',
      () async {
        final calls = <Map<String, dynamic>>[];

        final result = await analyzer.analyzeWithTwoPhaseExecution(
          r'''
@js:
java.put('token', 'stored-token');
var ajaxBody = java.ajax('https://example.com/ajax');
var getBody = java.get('https://example.com/get').body();
var postBody = java.post('https://example.com/post', 'name=bob', {'X-Test': '1'}).body();
[java.get('token'), ajaxBody, getBody, postBody].join('|');
''',
          '',
          httpExecutor: (url, args) async {
            calls.add({'url': url, 'args': args});
            switch (url) {
              case 'https://example.com/ajax':
                return 'ajax-body';
              case 'https://example.com/get':
                return jsonEncode({'body': 'get-body', 'statusCode': 200});
              case 'https://example.com/post':
                return jsonEncode({'body': 'post-body', 'statusCode': 200});
            }
            return '';
          },
        );

        expect(result, equals('stored-token|ajax-body|get-body|post-body'));
        expect(
          calls.map((call) => call['url']),
          equals([
            'https://example.com/ajax',
            'https://example.com/get',
            'https://example.com/post',
          ]),
        );
        expect(calls[0]['args'], isNull);
        expect(calls[1]['args'], containsPair('method', 'GET'));
        expect(calls[2]['args'], containsPair('method', 'POST'));
        expect(calls[2]['args'], containsPair('body', 'name=bob'));
        expect(calls[2]['args'], containsPair('headers', {'X-Test': '1'}));
      },
    );

    test('cleans capture mode and replay cache after HTTP failures', () async {
      await expectLater(
        analyzer.analyzeWithTwoPhaseExecution(
          r'''
@js:
java.ajax('https://example.com/fails-before-replay');
''',
          '',
          httpExecutor: (url, args) async => throw StateError('network down'),
        ),
        throwsA(anything),
      );

      expect(JsEngine.instance.isHttpCaptureMode, isFalse);
      expect(analyzer.pendingHttpRequests, isEmpty);
      expect(
        JsEngine.instance.getCachedHttpResponse(
          'https://example.com/fails-before-replay',
        ),
        isNull,
      );
    });
  });
}
