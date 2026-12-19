// 并发压测：验证 BookSourceRequestContext 的变量隔离
//
// 测试目标：
// - 16 个并发请求，每个请求使用独立的 RuleContext
// - 50 次重复执行，结果必须一致
// - 验证变量不会在并发请求间泄露

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';

void main() {
  group('BookSourceRequestContext 并发隔离测试', () {
    test('16 并发 50 次重复：变量隔离验证', () async {
      const concurrency = 16;
      const repetitions = 50;

      // 执行多轮测试
      for (var rep = 0; rep < repetitions; rep++) {
        // 创建 16 个并发任务
        final futures = <Future<Map<String, dynamic>>>[];

        for (var i = 0; i < concurrency; i++) {
          futures.add(_simulateRequest(i));
        }

        // 等待所有任务完成
        final results = await Future.wait(futures);

        // 验证每个请求的结果
        for (var i = 0; i < concurrency; i++) {
          final result = results[i];
          final requestId = result['requestId'] as int;
          final storedValue = result['storedValue'] as String?;
          final expectedValue = 'value_$requestId';

          // 验证：每个请求存储的变量值应该是自己设置的值
          expect(
            storedValue,
            equals(expectedValue),
            reason:
                '第 $rep 轮第 $requestId 号请求的变量值不正确: '
                '期望 $expectedValue, 实际 $storedValue',
          );
        }
      }
    });

    test('RuleContext 变量隔离：并发写入不串台', () async {
      const concurrency = 16;
      const repetitions = 50;

      for (var rep = 0; rep < repetitions; rep++) {
        final futures = <Future<Map<String, dynamic>>>[];

        for (var i = 0; i < concurrency; i++) {
          futures.add(_simulateRuleContextUsage(i));
        }

        final results = await Future.wait(futures);

        for (var i = 0; i < concurrency; i++) {
          final result = results[i];
          final requestId = result['requestId'] as int;
          final bidValue = result['bid'] as String?;
          final keyValue = result['key'] as String?;
          final expectedBid = 'book_$requestId';
          final expectedKey = 'keyword_$requestId';

          expect(
            bidValue,
            equals(expectedBid),
            reason: '第 $rep 轮第 $requestId 号请求的 bid 变量值不正确',
          );
          expect(
            keyValue,
            equals(expectedKey),
            reason: '第 $rep 轮第 $requestId 号请求的 key 变量值不正确',
          );
        }
      }
    });

    test('子上下文继承父上下文变量', () async {
      final parent = BookSourceRequestContext.create(
        requestType: 'search',
        bookSourceUrl: 'https://example.com',
      );

      // 父上下文设置变量
      parent.ruleContext.setVariable('bid', '12345');
      parent.ruleContext.setVariable('key', 'test_keyword');

      // 创建子上下文
      final child = parent.createChildContext(requestType: 'bookInfo');

      // 验证子上下文继承了父上下文的变量
      expect(child.ruleContext.getVariable('bid'), equals('12345'));
      expect(child.ruleContext.getVariable('key'), equals('test_keyword'));

      // 子上下文修改变量不影响父上下文
      child.ruleContext.setVariable('bid', '67890');
      expect(parent.ruleContext.getVariable('bid'), equals('12345'));
      expect(child.ruleContext.getVariable('bid'), equals('67890'));
    });

    test('variableStore 隔离：并发更新不串台', () async {
      const concurrency = 16;
      const repetitions = 50;

      for (var rep = 0; rep < repetitions; rep++) {
        final futures = <Future<Map<String, dynamic>>>[];

        for (var i = 0; i < concurrency; i++) {
          futures.add(_simulateVariableStoreUsage(i));
        }

        final results = await Future.wait(futures);

        for (var i = 0; i < concurrency; i++) {
          final result = results[i];
          final requestId = result['requestId'] as int;
          final tokenValue = result['token'] as String?;
          final expectedToken = 'token_$requestId';

          expect(
            tokenValue,
            equals(expectedToken),
            reason: '第 $rep 轮第 $requestId 号请求的 token 值不正确',
          );
          expect(
            result['isUpdated'],
            isTrue,
            reason: '第 $rep 轮第 $requestId 号请求的 variableStore 应该标记为已更新',
          );
        }
      }
    });

    test('cancelToken 共享：父子上下文取消联动', () async {
      final parent = BookSourceRequestContext.create(
        requestType: 'search',
        bookSourceUrl: 'https://example.com',
      );

      final child1 = parent.createChildContext(requestType: 'bookInfo');
      final child2 = parent.createChildContext(requestType: 'toc');

      // 验证初始状态
      expect(parent.isCancelled, isFalse);
      expect(child1.isCancelled, isFalse);
      expect(child2.isCancelled, isFalse);

      // 取消父上下文
      parent.cancel('测试取消');

      // 验证所有上下文都被取消
      expect(parent.isCancelled, isTrue);
      expect(child1.isCancelled, isTrue);
      expect(child2.isCancelled, isTrue);
    });

    test('traceId 唯一性：并发创建不重复', () async {
      const concurrency = 100;
      final traceIds = <String>{};

      final futures = <Future<String>>[];
      for (var i = 0; i < concurrency; i++) {
        futures.add(
          Future.value(
            BookSourceRequestContext.create(
              requestType: 'search',
              bookSourceUrl: 'https://example.com',
            ).traceId,
          ),
        );
      }

      final results = await Future.wait(futures);
      traceIds.addAll(results);

      // 验证所有 traceId 都是唯一的
      expect(traceIds.length, equals(concurrency));
    });
  });
}

/// 模拟一个请求，使用 BookSourceRequestContext 存储和读取变量
Future<Map<String, dynamic>> _simulateRequest(int requestId) async {
  // 创建独立的请求上下文
  final context = BookSourceRequestContext.create(
    requestType: 'search',
    bookSourceUrl: 'https://source$requestId.example.com',
  );

  // 模拟异步操作（如网络请求）
  await Future.delayed(Duration(microseconds: requestId * 10));

  // 在 ruleContext 中存储变量
  context.ruleContext.setVariable('testKey', 'value_$requestId');

  // 模拟更多异步操作
  await Future.delayed(Duration(microseconds: (16 - requestId) * 10));

  // 读取变量
  final storedValue = context.ruleContext.getVariable('testKey');

  return {
    'requestId': requestId,
    'storedValue': storedValue,
    'traceId': context.traceId,
  };
}

/// 模拟 RuleContext 的使用场景
Future<Map<String, dynamic>> _simulateRuleContextUsage(int requestId) async {
  final context = BookSourceRequestContext.create(
    requestType: 'search',
    bookSourceUrl: 'https://source$requestId.example.com',
  );

  // 模拟规则解析中的变量存储
  await Future.delayed(Duration(microseconds: requestId * 5));

  context.ruleContext.setVariable('bid', 'book_$requestId');

  await Future.delayed(Duration(microseconds: (16 - requestId) * 5));

  context.ruleContext.setVariable('key', 'keyword_$requestId');

  await Future.delayed(Duration(microseconds: requestId * 3));

  // 读取变量
  return {
    'requestId': requestId,
    'bid': context.ruleContext.getVariable('bid'),
    'key': context.ruleContext.getVariable('key'),
  };
}

/// 模拟 variableStore 的使用场景
Future<Map<String, dynamic>> _simulateVariableStoreUsage(int requestId) async {
  // 模拟从 BookSource.variableStore 加载的初始数据
  final initialStore = '{"existingKey": "existingValue"}';

  final context = BookSourceRequestContext.create(
    variableStoreJson: initialStore,
    requestType: 'search',
    bookSourceUrl: 'https://source$requestId.example.com',
  );

  await Future.delayed(Duration(microseconds: requestId * 5));

  // 模拟 JS 中调用 source.setVariable()
  context.setStoreVariable('token', 'token_$requestId');

  await Future.delayed(Duration(microseconds: (16 - requestId) * 5));

  return {
    'requestId': requestId,
    'token': context.getStoreVariable('token'),
    'isUpdated': context.isVariableStoreUpdated,
    'updatedJson': context.updatedVariableStoreJson,
  };
}
