import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

void main() {
  group('ReaderChromePalette contrast', () {
    final configs = <ReadConfig>[
      ...availableReaderThemes().map((theme) => theme.config),
      ReadConfig.defaultConfig.copyWith(
        theme: 'custom_mid_luminance',
        bgColorHex: '#FF777777',
        textColorHex: '#FF7A7A7A',
      ),
      ReadConfig.defaultConfig.copyWith(
        theme: 'custom_mid_warm',
        bgColorHex: '#FF8A7768',
        textColorHex: '#FF89796D',
      ),
      ReadConfig.defaultConfig.copyWith(
        theme: 'custom_mid_cool',
        bgColorHex: '#FF657C89',
        textColorHex: '#FF687D88',
      ),
    ];

    for (final config in configs) {
      test('${config.theme} keeps text and controls readable', () {
        final palette = ReaderChromePalette.fromConfig(config);

        final textBackgrounds = <String, Color>{
          'reading canvas': palette.backgroundColor,
          'reader surface': palette.surfaceColor,
          'elevated settings surface': palette.elevatedSurfaceColor,
          'muted control fill': palette.mutedFillColor,
          'soft accent fill': palette.accentSoftColor,
        };
        for (final MapEntry(key: name, value: background)
            in textBackgrounds.entries) {
          _expectContrast(
            palette.textColor,
            background,
            ReaderChromePalette.minimumTextContrast,
            reason: 'primary text on $name',
          );
          _expectContrast(
            palette.secondaryTextColor,
            background,
            ReaderChromePalette.minimumTextContrast,
            reason: 'small secondary text on $name',
          );
          _expectContrast(
            palette.destructiveColor,
            background,
            ReaderChromePalette.minimumTextContrast,
            reason: 'small destructive label on $name',
          );
        }

        final accentTextBackgrounds = <String, Color>{
          'reading canvas': palette.backgroundColor,
          'reader surface': palette.surfaceColor,
          'elevated settings surface': palette.elevatedSurfaceColor,
          'muted control fill': palette.mutedFillColor,
        };
        for (final MapEntry(key: name, value: background)
            in accentTextBackgrounds.entries) {
          _expectContrast(
            palette.accentColor,
            background,
            ReaderChromePalette.minimumTextContrast,
            reason: 'accent label or icon on $name',
          );
        }

        final borderedBackgrounds = <String, Color>{
          'reading canvas': palette.backgroundColor,
          'reader surface': palette.surfaceColor,
          'elevated settings surface': palette.elevatedSurfaceColor,
          'muted control fill': palette.mutedFillColor,
          'soft accent fill': palette.accentSoftColor,
        };
        for (final MapEntry(key: name, value: background)
            in borderedBackgrounds.entries) {
          _expectContrast(
            palette.borderColor,
            background,
            ReaderChromePalette.minimumControlContrast,
            reason: 'control boundary on $name',
          );
        }
        _expectContrast(
          palette.onAccentColor,
          palette.accentColor,
          ReaderChromePalette.minimumTextContrast,
          reason: 'icon or label on an accent fill',
        );
        _expectContrast(
          palette.onAccentSoftColor,
          palette.accentSoftColor,
          ReaderChromePalette.minimumTextContrast,
          reason: 'text on a soft accent fill',
        );
        _expectContrast(
          palette.accentColor,
          palette.accentSoftColor,
          ReaderChromePalette.minimumControlContrast,
          reason: 'active control boundary on a soft accent fill',
        );
        _expectContrast(
          palette.onDestructiveSoftColor,
          palette.destructiveSoftColor,
          ReaderChromePalette.minimumControlContrast,
          reason: 'destructive icon on a soft destructive fill',
        );
        expect(
          palette.destructiveColor.r,
          greaterThan(palette.destructiveColor.g * 1.35),
          reason: 'destructive role must remain recognizably red',
        );
        expect(
          palette.destructiveColor.r,
          greaterThan(palette.destructiveColor.b * 1.18),
          reason: 'destructive role must remain recognizably red',
        );
      });
    }

    test('on-accent foreground is selected from contrast, not fixed white', () {
      final palettes = configs.map(ReaderChromePalette.fromConfig).toList();

      expect(
        palettes.any((palette) => palette.onAccentColor == Colors.black),
        isTrue,
      );
      expect(
        palettes.every((palette) => palette.onAccentColor == Colors.white),
        isFalse,
      );
    });
  });
}

void _expectContrast(
  Color foreground,
  Color background,
  double minimum, {
  required String reason,
}) {
  expect(
    ReaderChromePalette.contrastRatio(foreground, background),
    greaterThanOrEqualTo(minimum),
    reason: reason,
  );
}
