#!/usr/bin/env dart
// bin/test_specific_urls.dart
// 测试特定URL的连通性（用于验证SSL修复）

import 'dart:io';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

Future<void> main(List<String> args) async {
  print('=' * 60);
  print('📡 特定URL连通性测试');
  print('=' * 60);

  // 之前SSL失败的URL列表
  final urls = [
    ('小米阅读', 'https://reader.browser.miui.com/v2'),
    ('小米书城', 'https://reader.browser.miui.com'),
    ('爱优漫吧', 'https://m.iyouman.com'),
    ('爱优漫吧2', 'https://m.iyouman.com/'),
    ('榴莲影视', 'https://66yy.net'),
  ];

  // 创建配置了SSL忽略的Dio
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: true,
      validateStatus: (status) => status != null,
      headers: {
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
      },
    ),
  );

  // 配置SSL证书忽略
  if (dio.httpClientAdapter is IOHttpClientAdapter) {
    (dio.httpClientAdapter as IOHttpClientAdapter).createHttpClient = () {
      final client = HttpClient();
      client.badCertificateCallback = (cert, host, port) => true;
      client.connectionTimeout = const Duration(seconds: 15);
      return client;
    };
  }

  print('\n测试开始...\n');

  int successCount = 0;
  int failCount = 0;

  for (final (name, url) in urls) {
    print('📡 测试: $name');
    print('   URL: $url');

    try {
      final stopwatch = Stopwatch()..start();
      final response = await dio.get(url);
      stopwatch.stop();

      final status = response.statusCode;
      final bodyLength = response.data?.toString().length ?? 0;

      if (status != null && status < 400) {
        print(
          '   ✅ 成功 - 状态码: $status, 响应: $bodyLength 字节, 耗时: ${stopwatch.elapsedMilliseconds}ms',
        );
        successCount++;
      } else {
        print(
          '   ⚠️ HTTP错误 - 状态码: $status, 耗时: ${stopwatch.elapsedMilliseconds}ms',
        );
        failCount++;
      }
    } catch (e) {
      print('   ❌ 失败 - ${e.runtimeType}: ${e.toString().split('\n').first}');
      failCount++;
    }
    print('');
  }

  print('=' * 60);
  print('📊 测试结果: $successCount 成功, $failCount 失败');
  print('=' * 60);
}
