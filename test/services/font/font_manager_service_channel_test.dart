import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/services/font/font_manager_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('legado/fonts');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
  });

  group('FontManagerService platform channel', () {
    test('maps platform font families to system FontInfo entries', () async {
      final calls = <MethodCall>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return <String>['PingFang SC', 'System'];
      });

      final fonts = await FontManagerService.instance.getSystemFonts();

      expect(calls.map((call) => call.method), equals(['getSystemFonts']));
      expect(fonts, hasLength(2));
      expect(fonts.first.id, 'system_pingfang_sc');
      expect(fonts.first.name, 'PingFang SC');
      expect(fonts.first.family, 'PingFang SC');
      expect(fonts.first.type, FontType.system);
      expect(fonts.first.isDefault, isFalse);
      expect(fonts.last.id, 'system_system');
      expect(fonts.last.isDefault, isTrue);
    });

    test(
      'falls back to default system fonts for empty channel response',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async => <String>[]);

        final fonts = await FontManagerService.instance.getSystemFonts();

        expect(fonts.map((font) => font.id), contains('system_default'));
        expect(fonts.first.name, '系统默认');
        expect(fonts.first.family, 'System');
        expect(fonts.first.isDefault, isTrue);
      },
    );

    test('falls back to default system fonts when channel throws', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'fonts_unavailable');
      });

      final fonts = await FontManagerService.instance.getSystemFonts();

      expect(
        fonts.map((font) => font.family),
        containsAll(<String>['System', 'Serif', 'SansSerif', 'Monospace']),
      );
    });
  });
}
