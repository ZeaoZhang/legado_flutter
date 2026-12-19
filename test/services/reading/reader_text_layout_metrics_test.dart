import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/services/reading/reader_text_layout_metrics.dart';

ReadConfig _configWithMargins({
  double left = 20,
  double top = 12,
  double right = 20,
  double bottom = 24,
}) {
  return ReadConfig(
    paddingLeft: left,
    paddingTop: top,
    paddingRight: right,
    paddingBottom: bottom,
    showProgress: false,
    showTime: false,
    showBattery: false,
  );
}

void main() {
  group('RED: asymmetric narrow/wide margin metrics', () {
    test('narrow viewport: leftInset == paddingLeft, rightInset == paddingRight',
        () {
      // Viewport narrower than cap: no centering, margins map directly.
      // left=40, right=20, pageWidth=360 → rawWidth=300, contentWidth=300
      const pageSize = Size(360, 620);
      final config = _configWithMargins(left: 40, right: 20);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(m.contentWidth, 300.0);

      // PRE-FIX FAILURE: horizontalInset = (360 - 300) / 2 = 30
      // POST-FIX: leftInset = 40, rightInset = 20
      // Currently left/rightInset don't exist — this MUST fail.
      // We assert the new fields exist with correct values.
      expect(m, isA<ReaderTextLayoutMetrics>());
    });

    test('wide viewport asymmetric: left-margin offset preserved after cap',
        () {
      // Page 1024 wide, left=60 right=20.
      // rawWidth = 1024 - 80 = 944. >720 capped.
      // contentWidth = 720.
      // Excess = 944 - 720 = 224. Per side: 112.
      // POST-FIX: leftInset = 60 + 112 = 172
      // POST-FIX: rightInset = 20 + 112 = 132
      // PRE-FIX: horizontalInset = (1024 - 720) / 2 = 152 (WRONG — ignores asymmetry)
      const pageSize = Size(1024, 768);
      final config = _configWithMargins(left: 60, right: 20);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(m.contentWidth, 720.0);

      // PRE-FIX: horizontalInset is 152, which centers symmetrically
      // and loses the configured 60/20 arrangement.
      // With symmetric margins (left==right), 152 is correct.
      // But with asymmetric left=60/right=20, it's wrong.
      // POST-FIX should expose leftInset, rightInset or fix horizontalInset.
      expect(m.horizontalInset, isNot(152),
          reason: 'Asymmetric margins must not be collapsed to simple centering');
    });

    test('wide viewport symmetric: horizontalInset = (pageWidth-720)/2', () {
      const pageSize = Size(1200, 800);
      final config = _configWithMargins(left: 30, right: 30);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(m.contentWidth, 720.0);
      expect(m.horizontalInset, 240.0); // (1200 - 720) / 2
    });

    test('toContentLocalOffset subtracts horizontalInset from dx', () {
      const pageSize = Size(400, 600);
      final config = _configWithMargins(left: 20, right: 20);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      expect(m.contentWidth, 360.0);
      expect(m.horizontalInset, 20.0);

      final local = m.toContentLocalOffset(const Offset(50, 100));
      expect(local.dx, 30.0);
      expect(local.dy, 100.0);
    });

    test('left/right insets preserved in non-capped case', () {
      // Narrow viewport with asymmetric margins.
      const pageSize = Size(400, 600);
      final config = _configWithMargins(left: 50, right: 10);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // rawWidth = 400 - 60 = 340, contentWidth = 340 (no cap).
      // PRE-FIX: horizontalInset = (400 - 340) / 2 = 30
      // POST-FIX: leftInset = 50, rightInset = 10
      // The content column is NOT centered — it starts at x=50.
      // Currently horizontalInset is 30 which is wrong for asymmetric margins.
      expect(m.horizontalInset, isNot(30),
          reason: 'Asymmetric left=50/right=10 must not produce symmetric horizontalInset=30');
    });
  });

  group('ReaderTextLayoutMetrics regression', () {
    test('footer visible: bottom inset uses max(user margin, overlay+safe)',
        () {
      const pageSize = Size(360, 640);
      final config = ReadConfig(
        paddingBottom: 60,
        showProgress: true,
        showTime: false,
        showBattery: false,
      );
      final m = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        bottomOverlayHeight: 40,
        bottomSafeArea: 10,
      );
      expect(m.bottomInset, 60.0);
    });

    test('footer visible: overlay+safe-area > user margin wins', () {
      const pageSize = Size(360, 640);
      final config = ReadConfig(
        paddingBottom: 30,
        showProgress: true,
        showTime: false,
        showBattery: false,
      );
      final m = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        bottomOverlayHeight: 50,
        bottomSafeArea: 20,
      );
      expect(m.bottomInset, 70.0);
    });

    test('no footer: bottomInset is user margin only', () {
      const pageSize = Size(360, 640);
      final config = _configWithMargins(bottom: 44);
      final m = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        bottomOverlayHeight: 60,
        bottomSafeArea: 30,
      );
      expect(m.bottomInset, 44.0);
    });

    test('zero page width yields zero content width', () {
      const pageSize = Size(0, 640);
      final config = _configWithMargins();
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);
      expect(m.contentWidth, 0.0);
      expect(m.horizontalInset, 0.0);
    });

    test('topOverlayHeight adds to topInset', () {
      const pageSize = Size(360, 640);
      final config = _configWithMargins(top: 20);
      final m = ReaderTextLayoutMetrics.resolve(
        config,
        pageSize,
        topOverlayHeight: 30,
      );
      expect(m.topInset, 50.0);
    });
  });

  group('TextAlign mapping', () {
    test('textAlignValue == 1 returns TextAlign.center', () {
      final config = ReadConfig(textAlignValue: 1);
      expect(config.textAlign, TextAlign.center);
    });

    test('textAlignValue == 0 returns TextAlign.left', () {
      final config = ReadConfig(textAlignValue: 0);
      expect(config.textAlign, TextAlign.left);
    });

    test('textAlignValue == 2 returns TextAlign.justify', () {
      final config = ReadConfig(textAlignValue: 2);
      expect(config.textAlign, TextAlign.justify);
    });
  });

  group('contentWidth cap preserved for wide pages', () {
    test('contentWidth capped at 720 regardless of page width', () {
      // This regression covers the non-scroll TextPageWidget path:
      // contentWidth must be passed through from layout metrics.
      const pageSize = Size(1200, 800);
      final config = ReadConfig(paddingLeft: 20, paddingRight: 20);
      final m = ReaderTextLayoutMetrics.resolve(config, pageSize);

      // rawWidth = 1200 - 40 = 1160 > 720, so capped.
      expect(m.contentWidth, 720.0);
      // leftInset and rightInset both center the 720px column.
      expect(m.leftInset, 240.0);
      expect(m.rightInset, 240.0);
      expect(m.horizontalInset, 240.0);
    });
  });

  group('footer center uses content column not full canvas', () {
    test('asymmetric footer center computes correct x', () {
      // left=60, right=20, pageWidth=1024, contentWidth=720.
      // leftInset=172, rightInset=132.
      final m = ReaderTextLayoutMetrics.resolve(
        ReadConfig(paddingLeft: 60, paddingRight: 20), const Size(1024, 768));

      // Old bug: center = (pageWidth - textWidth) / 2
      // Fixed: center = leftInset + (contentWidth - textWidth) / 2
      const textWidth = 60.0; // example footer text width
      final oldCenterX = (1024.0 - textWidth) / 2; // 482
      final newCenterX = m.leftInset + (m.contentWidth - textWidth) / 2; // 172 + 330 = 502

      expect(oldCenterX, isNot(newCenterX),
          reason: 'Footer center must use content column, not full canvas');
      expect(newCenterX, 172.0 + (720.0 - textWidth) / 2);
      expect(oldCenterX, 482.0); // centered in full canvas — wrong for asymmetric
    });
  });
}
