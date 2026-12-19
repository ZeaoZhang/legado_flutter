import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/widgets/reading_view.dart';

void main() {
  testWidgets('ReaderBackground uses a solid color without wallpaper', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderBackground(
          config: ReadConfig.defaultConfig.copyWith(bgColorHex: '#FF123456'),
          child: const SizedBox(key: ValueKey<String>('content')),
        ),
      ),
    );

    expect(find.byKey(const ValueKey<String>('content')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is ColoredBox && widget.color == const Color(0xFF123456),
      ),
      findsOneWidget,
    );
    expect(find.byType(Image), findsNothing);
  });

  testWidgets('ReaderBackground renders configured wallpaper image', (
    tester,
  ) async {
    String? receivedPath;

    await tester.pumpWidget(
      MaterialApp(
        home: ReaderBackground(
          config: ReadConfig.defaultConfig.copyWith(
            backgroundImage: '/tmp/reader-wallpaper.jpg',
            backgroundImageBlur: 0,
            backgroundImageOpacity: 0.7,
          ),
          imageBuilder: (context, imageFile) {
            receivedPath = imageFile.path;
            return const SizedBox(key: ValueKey<String>('wallpaper'));
          },
          child: const SizedBox(key: ValueKey<String>('content')),
        ),
      ),
    );

    expect(receivedPath, '/tmp/reader-wallpaper.jpg');
    expect(find.byKey(const ValueKey<String>('wallpaper')), findsOneWidget);
    final opacity = tester.widget<Opacity>(find.byType(Opacity));
    expect(opacity.opacity, 0.7);
    expect(find.byKey(const ValueKey<String>('content')), findsOneWidget);
  });

  testWidgets('ReaderBackground applies blur when configured', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ReaderBackground(
          config: ReadConfig.defaultConfig.copyWith(
            backgroundImage: '/tmp/reader-wallpaper.jpg',
            backgroundImageBlur: 4,
          ),
          imageBuilder: (context, imageFile) => const SizedBox.shrink(),
          child: const SizedBox(key: ValueKey<String>('content')),
        ),
      ),
    );

    expect(find.byType(ImageFiltered), findsOneWidget);
  });
}
