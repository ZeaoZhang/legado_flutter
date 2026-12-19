import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/page_animation.dart';
import 'package:legado_ios/models/text_line.dart';
import 'package:legado_ios/models/text_page.dart';
import 'package:legado_ios/services/reading/delegates/cover_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/fade_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/none_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/rotation3d_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/scale_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/scroll_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/simulation_page_delegate.dart';
import 'package:legado_ios/services/reading/delegates/slide_page_delegate.dart';
import 'package:legado_ios/services/reading/page_animation_manager.dart';

void main() {
  group('PageAnimationManager delegate selection', () {
    testWidgets('initial type and type switching create expected delegates', (
      tester,
    ) async {
      final manager = PageAnimationManager(
        vsync: tester,
        initialType: PageAnimationType.cover,
      );
      addTearDown(manager.dispose);

      final cases = <_DelegateCase>[
        _DelegateCase(PageAnimationType.cover, isA<CoverPageDelegate>()),
        _DelegateCase(PageAnimationType.slide, isA<SlidePageDelegate>()),
        _DelegateCase(
          PageAnimationType.simulation,
          isA<SimulationPageDelegate>(),
        ),
        _DelegateCase(PageAnimationType.scroll, isA<ScrollPageDelegate>()),
        _DelegateCase(PageAnimationType.none, isA<NonePageDelegate>()),
        _DelegateCase(PageAnimationType.fade, isA<FadePageDelegate>()),
        _DelegateCase(PageAnimationType.scale, isA<ScalePageDelegate>()),
        _DelegateCase(
          PageAnimationType.rotation3D,
          isA<Rotation3DPageDelegate>(),
        ),
      ];

      for (final entry in cases) {
        manager.setAnimationType(entry.type);

        expect(manager.animationType, equals(entry.type));
        expect(manager.currentDelegateForTesting, entry.matcher);
        expect(
          manager.currentDelegateForTesting?.animationType,
          equals(entry.type),
        );
      }
    });

    testWidgets('setting the same animation type keeps the current delegate', (
      tester,
    ) async {
      final manager = PageAnimationManager(
        vsync: tester,
        initialType: PageAnimationType.slide,
      );
      addTearDown(manager.dispose);

      final originalDelegate = manager.currentDelegateForTesting;
      manager.setAnimationType(PageAnimationType.slide);

      expect(
        identical(manager.currentDelegateForTesting, originalDelegate),
        isTrue,
      );
    });
  });

  group('PageAnimationManager direction and page bounds', () {
    testWidgets('horizontal delegates calculate forward and backward drags', (
      tester,
    ) async {
      final manager = PageAnimationManager(vsync: tester);
      addTearDown(manager.dispose);

      final horizontalTypes = <PageAnimationType>[
        PageAnimationType.cover,
        PageAnimationType.slide,
        PageAnimationType.simulation,
        PageAnimationType.none,
        PageAnimationType.fade,
        PageAnimationType.scale,
        PageAnimationType.rotation3D,
      ];

      for (final type in horizontalTypes) {
        manager.setAnimationType(type);
        manager.onPanStart(_dragStart(const Offset(100, 20)));

        expect(
          manager.calculateDirection(_dragUpdate(const Offset(94, 20))),
          isNull,
          reason: '$type should ignore tiny horizontal drags',
        );
        expect(
          manager.calculateDirection(_dragUpdate(const Offset(70, 20))),
          equals(PageDirection.forward),
          reason: '$type should treat left drag as forward page turn',
        );
        expect(
          manager.calculateDirection(_dragUpdate(const Offset(130, 20))),
          equals(PageDirection.backward),
          reason: '$type should treat right drag as backward page turn',
        );
      }
    });

    testWidgets('scroll delegate calculates vertical direction', (
      tester,
    ) async {
      final manager = PageAnimationManager(
        vsync: tester,
        initialType: PageAnimationType.scroll,
      );
      addTearDown(manager.dispose);

      expect(
        manager.calculateDirection(
          _dragUpdate(const Offset(0, 0), delta: const Offset(0, -8)),
        ),
        equals(PageDirection.forward),
      );
      expect(
        manager.calculateDirection(
          _dragUpdate(const Offset(0, 0), delta: const Offset(0, 8)),
        ),
        equals(PageDirection.backward),
      );
      expect(
        manager.calculateDirection(
          _dragUpdate(const Offset(0, 0), delta: Offset.zero),
        ),
        isNull,
      );
    });

    testWidgets('all delegates apply the same first and last page bounds', (
      tester,
    ) async {
      final manager = PageAnimationManager(vsync: tester);
      addTearDown(manager.dispose);

      for (final type in PageAnimationType.values) {
        manager.setAnimationType(type);

        expect(
          manager.canTurnPage(PageDirection.forward, 0, 2),
          isTrue,
          reason: '$type should allow forward turns before the last page',
        );
        expect(
          manager.canTurnPage(PageDirection.forward, 1, 2),
          isFalse,
          reason: '$type should block forward turns on the last page',
        );
        expect(
          manager.canTurnPage(PageDirection.backward, 1, 2),
          isTrue,
          reason: '$type should allow backward turns after the first page',
        );
        expect(
          manager.canTurnPage(PageDirection.backward, 0, 2),
          isFalse,
          reason: '$type should block backward turns on the first page',
        );
      }
    });
  });

  group('PageAnimationManager callbacks and drawing', () {
    testWidgets('turnPage emits turning and changed callbacks then resets', (
      tester,
    ) async {
      final manager = PageAnimationManager(
        vsync: tester,
        initialType: PageAnimationType.slide,
      );
      addTearDown(manager.dispose);

      final turning = <PageDirection>[];
      var changedCount = 0;
      manager.onPageTurning = turning.add;
      manager.onPageChanged = () => changedCount++;

      final turnFuture = manager.turnPage(PageDirection.forward);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await turnFuture;

      expect(turning, equals([PageDirection.forward]));
      expect(changedCount, equals(1));
      expect(manager.animationController.value, equals(0.0));
    });

    testWidgets('jumpToPage resets animation and emits changed callback', (
      tester,
    ) async {
      final manager = PageAnimationManager(vsync: tester);
      addTearDown(manager.dispose);

      var changedCount = 0;
      manager.onPageChanged = () => changedCount++;
      manager.animationController.value = 0.6;

      await manager.jumpToPage(12);

      expect(changedCount, equals(1));
      expect(manager.animationController.value, equals(0.0));
    });

    testWidgets(
      'all delegates accept drawPage with current and adjacent pages',
      (tester) async {
        final manager = PageAnimationManager(vsync: tester);
        addTearDown(manager.dispose);

        for (final type in PageAnimationType.values) {
          manager.setAnimationType(type);

          final recorder = ui.PictureRecorder();
          final canvas = ui.Canvas(recorder);

          manager.drawPage(
            canvas,
            const Size(320, 480),
            _textPage('current page', pageIndex: 0),
            _textPage('next page', pageIndex: 1),
            _textPage('previous page', pageIndex: 0),
            const PagePosition(dx: 0, dy: 0, width: 320, height: 480),
          );

          recorder.endRecording().dispose();
        }
      },
    );
  });
}

class _DelegateCase {
  _DelegateCase(this.type, this.matcher);

  final PageAnimationType type;
  final Matcher matcher;
}

DragStartDetails _dragStart(Offset position) {
  return DragStartDetails(globalPosition: position, localPosition: position);
}

DragUpdateDetails _dragUpdate(Offset position, {Offset delta = Offset.zero}) {
  return DragUpdateDetails(
    globalPosition: position,
    localPosition: position,
    delta: delta,
  );
}

TextPage _textPage(String text, {required int pageIndex}) {
  return TextPage(
    lines: <TextLine>[
      TextLine(
        textSpan: TextSpan(
          text: text,
          style: const TextStyle(color: Colors.black, fontSize: 16),
        ),
        textLayout: const <TextBox>[
          TextBox.fromLTRBD(0, 0, 120, 20, TextDirection.ltr),
        ],
        lineTop: 0,
        lineBottom: 20,
        lineStart: 0,
        lineEnd: text.length - 1,
        height: 20,
      ),
    ],
    title: 'Test',
    pageIndex: pageIndex,
    totalPages: 2,
    chapterIndex: 0,
    chapterTitle: 'Chapter',
    width: 320,
    height: 480,
    textStart: 0,
    textEnd: text.length - 1,
  );
}
