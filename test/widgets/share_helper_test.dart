import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';

void main() {
  const channel = MethodChannel('dev.fluttercommunity.plus/share');
  testWidgets('文件和文本分享采用实时窗口，裁剪部分可见控件；取消不算成功', (tester) async {
    final calls = <Map>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.arguments as Map);
      return '';
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: WebViewOverlayManager.navigatorKey,
        home: const Scaffold(
          body: Stack(
            children: [
              Positioned(
                right: -22,
                top: 22,
                child: SizedBox.square(key: Key('button'), dimension: 48),
              ),
            ],
          ),
        ),
      ),
    );
    final owner = tester.element(find.byKey(const Key('button')));
    for (final size in [
      const Size(1024, 1366),
      const Size(364, 640),
      const Size(375, 667),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(
        await ShareHelper.shareFile('/tmp/example.png', context: owner),
        isFalse,
      );
      expect(calls.last['originWidth'], 26);
      expect(await ShareHelper.shareText('文字', context: owner), isFalse);
      expect(
        await ShareHelper.shareFiles(['/tmp/1.json', '/tmp/2.json']),
        isFalse,
      );
      for (final m in calls.reversed.take(3)) {
        final rect = Rect.fromLTWH(
          m['originX'],
          m['originY'],
          m['originWidth'],
          m['originHeight'],
        );
        expect(rect.isEmpty, isFalse);
        expect(rect.intersect(Offset.zero & size), rect);
      }
    }
    expect(calls, hasLength(9));
    await tester.pumpWidget(const SizedBox.shrink());
    expect(
      await ShareHelper.shareFile('/tmp/ignored.png', context: owner),
      isFalse,
    );
    expect(calls, hasLength(9));
  });

  testWidgets('系统分享等待时退出页面，失败不在下一页提示', (tester) async {
    final pending = Completer<String>();
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) => pending.future);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('原页'))),
    );
    final future = ShareHelper.shareText(
      '内容',
      context: tester.element(find.text('原页')),
    );
    await tester.pump();
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: Center(child: Text('新页'))),
      ),
    );
    pending.completeError(PlatformException(code: 'cancelled'));
    expect(await future, isFalse);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
  });
}
