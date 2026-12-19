import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/custom_theme.dart';

void main() {
  test('ThemeEffects.copyWith can explicitly clear backgroundImage', () {
    const effects = ThemeEffects(backgroundImage: '/tmp/wallpaper.jpg');

    final cleared = effects.copyWith(backgroundImage: null);

    expect(cleared.backgroundImage, isNull);
  });
}
