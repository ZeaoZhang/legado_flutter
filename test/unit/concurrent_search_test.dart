/// 并发搜索状态隔离测试
///
/// 验证并发搜索时 variableStore 不会发生跨书源污染
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';

void main() {
  group('BookSourceRequestContext 状态隔离', () {
    test('每个 RequestContext 应有独立的 RuleContext', () {
      final ctx1 = BookSourceRequestContext.create(
        requestType: 'search',
        bookSourceUrl: 'https://source1.com',
      );
      final ctx2 = BookSourceRequestContext.create(
        requestType: 'search',
        bookSourceUrl: 'https://source2.com',
      );

      // 设置不同的变量
      ctx1.ruleContext.setVariable('key', 'value1');
      ctx2.ruleContext.setVariable('key', 'value2');

      // 验证隔离
      expect(ctx1.ruleContext.getVariable('key'), equals('value1'));
      expect(ctx2.ruleContext.getVariable('key'), equals('value2'));
    });

    test('每个 RequestContext 应有独立的 variableStore', () {
      final ctx1 = BookSourceRequestContext.create(
        variableStoreJson: '{"token": "abc"}',
        requestType: 'search',
        bookSourceUrl: 'https://source1.com',
      );
      final ctx2 = BookSourceRequestContext.create(
        variableStoreJson: '{"token": "xyz"}',
        requestType: 'search',
        bookSourceUrl: 'https://source2.com',
      );

      // 修改 ctx1 的 store
      ctx1.setStoreVariable('token', 'modified1');

      // 验证 ctx2 不受影响
      expect(ctx1.getStoreVariable('token'), equals('modified1'));
      expect(ctx2.getStoreVariable('token'), equals('xyz'));
    });

    test('setStoreVariable 应正确标记更新状态', () {
      final ctx = BookSourceRequestContext.create(
        variableStoreJson: '{"key": "original"}',
        requestType: 'search',
      );

      expect(ctx.isVariableStoreUpdated, isFalse);

      ctx.setStoreVariable('key', 'modified');

      expect(ctx.isVariableStoreUpdated, isTrue);
      expect(ctx.updatedVariableStoreJson, contains('modified'));
    });

    test('updatedVariableStoreJson 应返回正确的 JSON', () {
      final ctx = BookSourceRequestContext.create(
        variableStoreJson: '{"existing": "value"}',
        requestType: 'search',
      );

      ctx.setStoreVariable('new_key', 'new_value');

      final json = ctx.updatedVariableStoreJson;
      expect(json, isNotNull);
      expect(json, contains('existing'));
      expect(json, contains('new_key'));
    });

    test('子上下文应继承父上下文的变量但保持隔离', () {
      final parent = BookSourceRequestContext.create(
        variableStoreJson: '{"token": "parent_token"}',
        requestType: 'search',
      );
      parent.ruleContext.setVariable('rule_var', 'parent_value');

      final child = parent.createChildContext(requestType: 'bookInfo');

      // 子上下文应继承父变量
      expect(child.ruleContext.getVariable('rule_var'), equals('parent_value'));
      expect(child.getStoreVariable('token'), equals('parent_token'));

      // 修改子上下文不应影响父上下文
      child.ruleContext.setVariable('rule_var', 'child_value');
      child.setStoreVariable('token', 'child_token');

      expect(
        parent.ruleContext.getVariable('rule_var'),
        equals('parent_value'),
      );
      expect(parent.getStoreVariable('token'), equals('parent_token'));
    });

    test('traceId 应唯一标识每个请求', () {
      final ctx1 = BookSourceRequestContext.create(requestType: 'search');
      final ctx2 = BookSourceRequestContext.create(requestType: 'search');

      expect(ctx1.traceId, isNotEmpty);
      expect(ctx2.traceId, isNotEmpty);
      expect(ctx1.traceId, isNot(equals(ctx2.traceId)));
    });

    test('子上下文的 traceId 应包含父 traceId 前缀', () {
      final parent = BookSourceRequestContext.create(requestType: 'search');
      final child = parent.createChildContext(requestType: 'bookInfo');

      expect(child.traceId, startsWith(parent.traceId));
    });
  });

  group('RuleContext 变量操作', () {
    test('setVariable 和 getVariable 应正确工作', () {
      final ctx = RuleContext();

      ctx.setVariable('key1', 'value1');
      ctx.setVariable('key2', 'value2');

      expect(ctx.getVariable('key1'), equals('value1'));
      expect(ctx.getVariable('key2'), equals('value2'));
      expect(ctx.getVariable('nonexistent'), isNull);
    });

    test('setVariables 应批量设置变量', () {
      final ctx = RuleContext();

      ctx.setVariables({'a': '1', 'b': '2', 'c': '3'});

      expect(ctx.getVariable('a'), equals('1'));
      expect(ctx.getVariable('b'), equals('2'));
      expect(ctx.getVariable('c'), equals('3'));
    });

    test('clearVariables 应清空所有变量', () {
      final ctx = RuleContext();

      ctx.setVariable('key', 'value');
      ctx.pendingPutRule = '@put:{test}';

      ctx.clearVariables();

      expect(ctx.getVariable('key'), isNull);
      expect(ctx.pendingPutRule, isNull);
    });

    test('copyWith 应创建独立副本', () {
      final original = RuleContext();
      original.setVariable('key', 'value');
      original.pendingPutRule = '@put:{test}';

      final copy = original.copyWith();

      // 副本应有相同的值
      expect(copy.getVariable('key'), equals('value'));
      expect(copy.pendingPutRule, equals('@put:{test}'));

      // 修改副本不应影响原始
      copy.setVariable('key', 'modified');
      expect(original.getVariable('key'), equals('value'));
    });

    test('variables 属性应返回不可修改的视图', () {
      final ctx = RuleContext();
      ctx.setVariable('key', 'value');

      final vars = ctx.variables;

      expect(vars['key'], equals('value'));
      expect(() => vars['new'] = 'value', throwsA(isA<UnsupportedError>()));
    });
  });

  group('并发场景模拟', () {
    test('模拟多个书源并发搜索时的变量隔离', () async {
      // 创建模拟的并发搜索场景
      final contexts = <BookSourceRequestContext>[];
      final results = <String, String>{};

      // 模拟 5 个书源并发搜索
      for (int i = 0; i < 5; i++) {
        final ctx = BookSourceRequestContext.create(
          variableStoreJson: '{"sourceId": "source_$i"}',
          requestType: 'search',
          bookSourceUrl: 'https://source$i.com',
        );
        contexts.add(ctx);
      }

      // 并发执行"搜索"（模拟）
      await Future.wait(
        contexts.map((ctx) async {
          // 模拟异步操作
          await Future.delayed(Duration(milliseconds: 10));

          // 每个上下文设置自己的变量
          final sourceId = ctx.getStoreVariable('sourceId') as String;
          ctx.setStoreVariable('searchResult', 'result_for_$sourceId');
          ctx.ruleContext.setVariable('tempVar', 'temp_$sourceId');

          results[sourceId] = ctx.getStoreVariable('searchResult') as String;
        }),
      );

      // 验证每个书源的结果正确
      for (int i = 0; i < 5; i++) {
        final sourceId = 'source_$i';
        expect(results[sourceId], equals('result_for_$sourceId'));

        // 验证各自的 ruleContext 变量
        expect(
          contexts[i].ruleContext.getVariable('tempVar'),
          equals('temp_$sourceId'),
        );
      }

      // 验证没有交叉污染
      for (int i = 0; i < 5; i++) {
        for (int j = 0; j < 5; j++) {
          if (i != j) {
            expect(
              contexts[i].getStoreVariable('searchResult'),
              isNot(equals(contexts[j].getStoreVariable('searchResult'))),
            );
          }
        }
      }
    });

    test('高并发场景下 variableStore 更新应正确记录', () async {
      final updateRecords = <String>[];
      final contexts = <BookSourceRequestContext>[];

      // 创建 20 个并发上下文
      for (int i = 0; i < 20; i++) {
        contexts.add(
          BookSourceRequestContext.create(
            variableStoreJson: '{}',
            requestType: 'search',
            bookSourceUrl: 'https://source$i.com',
          ),
        );
      }

      // 并发更新
      await Future.wait(
        contexts.asMap().entries.map((entry) async {
          final i = entry.key;
          final ctx = entry.value;

          await Future.delayed(Duration(milliseconds: i % 5)); // 随机延迟

          ctx.setStoreVariable('index', i);

          if (ctx.isVariableStoreUpdated) {
            updateRecords.add('source_$i: ${ctx.updatedVariableStoreJson}');
          }
        }),
      );

      // 所有上下文都应标记为已更新
      expect(updateRecords.length, equals(20));

      // 每个记录应包含正确的 index
      for (int i = 0; i < 20; i++) {
        expect(
          updateRecords.any((r) => r.contains('"index":$i')),
          isTrue,
          reason: 'Missing record for source_$i',
        );
      }
    });
  });

  group('RequestContextScope 管理', () {
    setUp(() {
      RequestContextScope.clear();
    });

    test('register 和 get 应正确工作', () {
      final ctx = BookSourceRequestContext.create(requestType: 'search');

      RequestContextScope.register(ctx);

      expect(RequestContextScope.get(ctx.traceId), equals(ctx));
    });

    test('remove 应移除上下文', () {
      final ctx = BookSourceRequestContext.create(requestType: 'search');

      RequestContextScope.register(ctx);
      RequestContextScope.remove(ctx.traceId);

      expect(RequestContextScope.get(ctx.traceId), isNull);
    });

    test('cleanup 应移除已取消的上下文', () {
      final ctx1 = BookSourceRequestContext.create(requestType: 'search');
      final ctx2 = BookSourceRequestContext.create(requestType: 'search');

      RequestContextScope.register(ctx1);
      RequestContextScope.register(ctx2);

      ctx1.cancel('test');

      RequestContextScope.cleanup();

      expect(RequestContextScope.get(ctx1.traceId), isNull);
      expect(RequestContextScope.get(ctx2.traceId), equals(ctx2));
    });
  });
}
