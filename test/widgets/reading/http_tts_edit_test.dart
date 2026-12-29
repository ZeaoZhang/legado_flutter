import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/pages/tts/http_tts_edit_screen.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/services/tts/http_speech_session.dart';
import 'package:provider/provider.dart';

class _Edits extends TTSConfigProvider {
  HttpTTS? saved;
  @override
  Future<void> updateHttpTTS(HttpTTS httpTTS) async => saved = httpTTS;
}

void main() {
  test('导入服务的地址无效时不创建登录入口', () {
    for (final url in ['relative', 'https://[', 'file:///bad']) {
      final item = HttpTTS.create(
        name: '待修复',
        url: url,
        loginUrl: 'https://example.test/login',
      );
      expect(item.loginSource, isNull);
    }
  });

  testWidgets('从表单底部保存时也检查上方的必填项', (tester) async {
    final edits = _Edits();
    addTearDown(edits.dispose);
    final original = HttpTTS.create(name: '待修复', url: '未设置');
    await tester.pumpWidget(
      ChangeNotifierProvider<TTSConfigProvider>.value(
        value: edits,
        child: MaterialApp(home: HttpTTSEditScreen(httpTTS: original)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2100));
    await tester.pumpAndSettle();
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(edits.saved, isNull);
    expect(find.textContaining('请输入有效的HTTP').hitTestable(), findsOneWidget);
  });

  testWidgets('编辑网络朗读服务可以清除请求头和登录配置', (tester) async {
    final original = HttpTTS.create(
      name: '本机',
      url: 'https://example.test/audio?text={text}',
      header: 'X-Voice: old',
      loginUrl: 'https://example.test/login',
      contentType: 'audio/mpeg',
    );
    final edits = _Edits();
    addTearDown(edits.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<TTSConfigProvider>.value(
        value: edits,
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute<bool>(
                  builder: (_) => HttpTTSEditScreen(httpTTS: original),
                ),
              ),
              child: const Text('编辑'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    for (final value in [
      original.contentType!,
      original.header!,
      original.loginUrl!,
    ]) {
      final field = find.widgetWithText(TextFormField, value);
      await tester.scrollUntilVisible(
        field,
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(field, '');
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(edits.saved?.id, original.id);
    expect(edits.saved?.header, isNull);
    expect(edits.saved?.loginUrl, isNull);
    expect(edits.saved?.contentType, isNull);
  });
}
