import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/reader_provider.dart';

void main() {
  group('ReadConfig theme and wallpaper', () {
    test('preserves saved ARGB and supports legacy RGB colors', () {
      final config = ReadConfig(
        bgColorHex: '#80FAFAFA',
        textColorHex: '333333',
      );
      expect(config.backgroundColor.toARGB32(), 0x80FAFAFA);
      expect(config.textColor.toARGB32(), 0xFF333333);
      expect(config.copyWith(textColorHex: '#broken').textColor, Colors.black);
    });

    test('classifies the same parsed background used for rendering', () {
      for (final hex in ['#000000', '000000', '#80000000', '80000000']) {
        final config = ReadConfig(bgColorHex: hex);
        expect(
          config.backgroundColor.toARGB32(),
          hex.endsWith('80000000') ? 0x80000000 : 0xFF000000,
          reason: hex,
        );
        expect(config.isDark, isTrue, reason: hex);
      }
      for (final hex in ['#FFFFFF', '80FFFFFF', null, '#broken', '#+00000']) {
        final config = ReadConfig(bgColorHex: hex);
        expect(
          config.backgroundColor.toARGB32(),
          hex == '80FFFFFF' ? 0x80FFFFFF : 0xFFFFFFFF,
          reason: '$hex',
        );
        expect(config.isDark, isFalse, reason: '$hex');
      }
    });

    test('keeps legacy defaults while adding wallpaper fields', () {
      final config = ReadConfig.fromJson(<String, dynamic>{});

      expect(config.paddingLeft, 16.0);
      expect(config.paddingTop, 10.0);
      expect(config.paddingRight, 16.0);
      expect(config.paddingBottom, 30.0);
      expect(config.backgroundImage, isNull);
      expect(config.backgroundImageBlur, 0.0);
      expect(config.backgroundImageOpacity, 1.0);
      expect(config.hasBackgroundImage, isFalse);
    });

    test('legacy JSON defaults showTopTitle to true', () {
      final config = ReadConfig.fromJson(<String, dynamic>{});

      expect(config.showTopTitle, isTrue);
    });

    test('showTopTitle false survives JSON round-trip', () {
      final original = ReadConfig.defaultConfig.copyWith(showTopTitle: false);

      final restored = ReadConfig.fromJson(original.toJson());

      expect(original.toJson()['show_top_title'], isFalse);
      expect(restored.showTopTitle, isFalse);
    });

    test('copyWith preserves and can mutate showTopTitle', () {
      final hidden = ReadConfig.defaultConfig.copyWith(showTopTitle: false);

      expect(hidden.copyWith().showTopTitle, isFalse);
      expect(hidden.copyWith(showTopTitle: true).showTopTitle, isTrue);
    });

    test('serializes wallpaper fields and detects configured image', () {
      final config = ReadConfig.defaultConfig.copyWith(
        theme: 'warm_paper',
        backgroundImage: '/tmp/wallpaper.jpg',
        backgroundImageBlur: 8,
        backgroundImageOpacity: 0.55,
      );

      final json = config.toJson();
      expect(json['theme'], 'warm_paper');
      expect(json['background_image'], '/tmp/wallpaper.jpg');
      expect(json['background_image_blur'], 8);
      expect(json['background_image_opacity'], 0.55);
      expect(config.hasBackgroundImage, isTrue);
    });

    test('copyWith can explicitly clear wallpaper image', () {
      final config = ReadConfig.defaultConfig.copyWith(
        backgroundImage: '/tmp/wallpaper.jpg',
        backgroundImageBlur: 8,
      );

      final cleared = config.copyWith(backgroundImage: null);

      expect(cleared.backgroundImage, isNull);
      expect(cleared.hasBackgroundImage, isFalse);
      expect(cleared.backgroundImageBlur, 8);
    });

    test('theme switching preserves wallpaper until explicitly removed', () {
      final withWallpaper = ReadConfig.defaultConfig.copyWith(
        backgroundImage: '/tmp/wallpaper.jpg',
        backgroundImageBlur: 6,
        backgroundImageOpacity: 0.6,
      );

      final switched = applyReaderThemeToConfig(withWallpaper, 'dark');

      expect(switched.theme, 'dark');
      expect(switched.backgroundImage, '/tmp/wallpaper.jpg');
      expect(switched.backgroundImageBlur, 6);
      expect(switched.backgroundImageOpacity, 0.6);
      expect(switched.backgroundColor, const Color(0xFF1C1C1E));
    });

    test('reader theme lookup keeps theme ids and aliases consistent', () {
      final eyeCare = readConfigForReaderTheme('eye_care');
      final legacyEyeCare = readConfigForReaderTheme('eyeCare');
      final quietNight = readConfigForReaderTheme('quiet_night');

      expect(eyeCare.theme, 'eyeCare');
      expect(legacyEyeCare.theme, eyeCare.theme);
      expect(quietNight.theme, 'quiet_night');
      expect(readerThemeNameForConfig(eyeCare), '护眼');
      expect(readerThemeNameForConfig(quietNight), '静谧夜');
      expect(
        availableReaderThemes().map((theme) => theme.id),
        containsAll(<String>[
          'light',
          'dark',
          'amoled',
          'quiet_night',
          'eye_care',
          'parchment',
          'warm_paper',
          'blue_eye_care',
        ]),
      );
    });
  });
}
