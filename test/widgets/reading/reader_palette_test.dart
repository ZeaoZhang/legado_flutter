import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/widgets/reading/reader_palette.dart';

void main() {
  test('阅读场景强调色在常用主题下保持文字对比度', () {
    final configs = <ReadConfig>[
      ReadConfig.defaultConfig,
      ReadConfig.darkConfig,
      ReadConfig.eyeCareConfig,
      ReadConfig.parchmentConfig,
      ReadConfig.amoledConfig,
    ];

    for (final config in configs) {
      final palette = ReaderPalette.fromConfig(config);
      expect(
        ReaderPalette.contrastRatio(palette.accentColor, palette.onAccentColor),
        greaterThanOrEqualTo(4.5),
        reason: '${config.theme} 强调控件前景色对比不足',
      );
      expect(
        ReaderPalette.contrastRatio(palette.accentColor, palette.surfaceColor),
        greaterThanOrEqualTo(4.5),
        reason: '${config.theme} 强调文字与面板对比不足',
      );
    }
  });

  test('默认阅读排版与标准预设一致', () {
    final config = ReadConfig.defaultConfig;

    expect(config.textSize, 20);
    expect(config.lineSpacing, 1.6);
    expect(config.paragraphSpacing, 6);
    expect(config.letterSpacing, 0.2);
    expect(config.paddingLeft, 20);
    expect(config.paddingRight, 20);
    expect(config.paddingTop, 12);
    expect(config.paddingBottom, 34);
  });
}
