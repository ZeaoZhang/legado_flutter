import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/user_friendly_error.dart';
import 'package:legado_ios/ui/widgets/error_state_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('断网错误显示明确提示和重试恢复入口', (tester) async {
    var retryCount = 0;
    var checkNetworkCount = 0;
    final error = UserFriendlyError.fromException(
      const SocketException('Connection refused'),
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorStateWidget(
            error: error,
            onRetry: () => retryCount += 1,
            actionHandlers: {
              ErrorAction.checkNetwork: () => checkNetworkCount += 1,
            },
          ),
        ),
      ),
    );

    expect(error.type, ErrorType.network);
    expect(find.text('网络连接失败'), findsOneWidget);
    expect(find.textContaining('请检查你的网络连接'), findsOneWidget);
    expect(find.textContaining('确保设备已连接到网络'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('检查网络'), findsOneWidget);

    await tester.tap(find.text('重试'));
    await tester.pump();
    expect(retryCount, 1);

    await tester.tap(find.text('检查网络'));
    await tester.pump();
    expect(checkNetworkCount, 1);
  });

  testWidgets('精确搜索和范围操作显示入口并触发处理器', (tester) async {
    var togglePrecisionCount = 0;
    var changeScopeCount = 0;

    const error = UserFriendlyError(
      type: ErrorType.unknown,
      title: '精确搜索无结果',
      message: '精确搜索模式下当前范围未找到匹配结果',
      suggestion: '尝试关闭精确搜索或切换到全部书源',
      actions: [ErrorAction.togglePrecision, ErrorAction.changeScope],
      icon: Icons.filter_alt,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorStateWidget(
            error: error,
            actionHandlers: {
              ErrorAction.togglePrecision: () => togglePrecisionCount += 1,
              ErrorAction.changeScope: () => changeScopeCount += 1,
            },
          ),
        ),
      ),
    );

    expect(find.text('切换精确搜索'), findsOneWidget);
    expect(find.text('更换搜索范围'), findsOneWidget);

    await tester.tap(find.text('切换精确搜索'));
    await tester.pump();
    expect(togglePrecisionCount, 1);

    await tester.tap(find.text('更换搜索范围'));
    await tester.pump();
    expect(changeScopeCount, 1);
  });
}
