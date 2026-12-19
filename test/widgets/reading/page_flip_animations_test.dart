import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';

void main() {
  testWidgets('completed curl does not dim the reading page', (tester) async {
    final transition = PageFlipAnimationController(
      animationType: PageFlipAnimation.curl,
    );
    await tester.pumpWidget(
      transition.buildTransition(
        child: const ColoredBox(color: Colors.white),
        animation: const AlwaysStoppedAnimation(1.0),
        direction: PageFlipDirection.forward,
      ),
    );
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 1.0);
  });
}
