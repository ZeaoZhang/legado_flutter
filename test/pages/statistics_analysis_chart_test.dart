import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/statistics/statistics_analysis_screen.dart';

void main() {
  testWidgets('reading chart preserves date and value at large text scale', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 320,
              child: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
                child: const DailyReadingTimeChart(
                  dailyReadingTime: {'2026-12-17': 123456789, '2026-12-18': 0},
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final chart = find.byType(DailyReadingTimeChart);
    final date = find.text('2026-12-17');
    final value = find.text('123456789');
    expect(
      tester.renderObject<RenderParagraph>(date).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.renderObject<RenderParagraph>(value).didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.getRect(chart).contains(tester.getRect(value).topLeft),
      isTrue,
    );
    expect(
      tester.getRect(date).right,
      lessThanOrEqualTo(tester.getRect(chart).right),
    );
    expect(
      find.bySemanticsLabel('2026-12-17，阅读时间 123456789 分钟'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.scrollUntilVisible(
      find.text('2026-12-18'),
      160,
      scrollable: find.descendant(of: chart, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('2026-12-18，阅读时间 0 分钟'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
