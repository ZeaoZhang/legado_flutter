import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/tts/tts_config_screen.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('窄屏双倍字下长语音名称不会撑出下拉框', (tester) async {
    await tester.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final config = _SyntheticVoiceConfig();
    addTearDown(config.dispose);
    await tester.pumpWidget(
      ChangeNotifierProvider<TTSConfigProvider>.value(
        value: config,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: const TTSConfigScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('语音设置'), 180);
    final voiceField = find.byType(DropdownButtonFormField<String>).last;
    await tester.ensureVisible(voiceField);
    await tester.pumpAndSettle();
    await tester.tap(voiceField);
    await tester.pumpAndSettle();
    await tester.tap(find.text(config.availableVoices.last).hitTestable().last);
    await tester.pumpAndSettle();
    expect(config.voice, config.availableVoices.last);
    await tester.tap(voiceField);
    await tester.pumpAndSettle();
    await tester.tap(find.text('系统默认').hitTestable().last);
    await tester.pumpAndSettle();
    expect(config.voice, isNull);
    expect(tester.takeException(), isNull);
  });
}

class _SyntheticVoiceConfig extends TTSConfigProvider {
  String? _voice;
  @override
  String? get voice => _voice;
  @override
  List<String> get availableLanguages => ['zh-CN', 'en-GB'];
  @override
  List<String> get availableVoices => [
    'Long British English narration voice on compact screens',
    'Long alternate English narration voice on compact screens',
  ];
  @override
  Future<void> initialize() async {}
  @override
  Future<void> setVoice(String? voice) async {
    _voice = voice;
    notifyListeners();
  }
}
