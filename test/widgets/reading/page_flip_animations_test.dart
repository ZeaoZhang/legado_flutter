import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';

class _PagePainter extends CustomPainter {
  int paints = 0;

  @override
  void paint(Canvas canvas, Size size) {
    paints++;
    canvas.drawRect(Offset.zero & size, Paint());
  }

  @override
  bool shouldRepaint(_PagePainter oldDelegate) => false;
}

void main() {
  for (final type in PageFlipAnimation.values) {
    testWidgets(
      '$type keeps static page paint independent of animation frames',
      (tester) async {
        final animation = AnimationController(vsync: tester);
        addTearDown(animation.dispose);
        final painter = _PagePainter();
        await tester.pumpWidget(
          MaterialApp(
            home: PageFlipAnimationController(animationType: type)
                .buildTransition(
                  child: CustomPaint(painter: painter),
                  animation: animation,
                  direction: PageFlipDirection.forward,
                ),
          ),
        );
        for (var i = 1; i <= 10; i++) {
          animation.value = i / 10;
          await tester.pump(const Duration(milliseconds: 16));
        }
        expect(painter.paints, 1);
      },
    );
  }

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
