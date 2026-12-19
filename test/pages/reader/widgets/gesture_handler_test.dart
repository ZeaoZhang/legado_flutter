import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/reading/gesture_config.dart';
import 'package:legado_ios/pages/reader/widgets/gesture_handler.dart';

void main() {
  group('GestureConfig', () {
    test('default config maps left, center, and right zones', () {
      final config = GestureConfig.defaultConfig();

      expect(config.getAction(ClickArea.topLeft), ClickAction.previousPage);
      expect(config.getAction(ClickArea.middleLeft), ClickAction.previousPage);
      expect(config.getAction(ClickArea.bottomLeft), ClickAction.previousPage);

      expect(config.getAction(ClickArea.topCenter), ClickAction.none);
      expect(config.getAction(ClickArea.middleCenter), ClickAction.showMenu);
      expect(config.getAction(ClickArea.bottomCenter), ClickAction.none);

      expect(config.getAction(ClickArea.topRight), ClickAction.nextPage);
      expect(config.getAction(ClickArea.middleRight), ClickAction.nextPage);
      expect(config.getAction(ClickArea.bottomRight), ClickAction.nextPage);
    });

    test('position lookup maps all nine zones and boundary separators', () {
      const width = 300.0;
      const height = 600.0;

      final cases = <Offset, ClickArea>{
        const Offset(50, 50): ClickArea.topLeft,
        const Offset(150, 50): ClickArea.topCenter,
        const Offset(250, 50): ClickArea.topRight,
        const Offset(50, 300): ClickArea.middleLeft,
        const Offset(150, 300): ClickArea.middleCenter,
        const Offset(250, 300): ClickArea.middleRight,
        const Offset(50, 500): ClickArea.bottomLeft,
        const Offset(150, 500): ClickArea.bottomCenter,
        const Offset(250, 500): ClickArea.bottomRight,
        const Offset(100, 0): ClickArea.topCenter,
        const Offset(200, 0): ClickArea.topRight,
        const Offset(0, 200): ClickArea.middleLeft,
        const Offset(0, 400): ClickArea.bottomLeft,
      };

      for (final entry in cases.entries) {
        expect(
          GestureConfig.getAreaFromPosition(
            entry.key.dx,
            entry.key.dy,
            width,
            height,
          ),
          entry.value,
          reason: 'position ${entry.key} should map to ${entry.value}',
        );
      }
    });

    test('json round trips valid entries and skips corrupt entries', () {
      const config = GestureConfig(
        areaActionMap: {
          ClickArea.topLeft: ClickAction.search,
          ClickArea.middleCenter: ClickAction.brightness,
        },
      );

      final decoded = GestureConfig.fromJson(config.toJson());

      expect(decoded.getAction(ClickArea.topLeft), ClickAction.search);
      expect(decoded.getAction(ClickArea.middleCenter), ClickAction.brightness);

      final partiallyCorrupt = GestureConfig.fromJson({
        'areaActionMap': {
          '-1': ClickAction.nextPage.index,
          '0': -1,
          'bad-key': ClickAction.previousPage.index,
          '2': 'bad-action',
          '${ClickArea.bottomRight.index}': ClickAction.autoScroll.index,
        },
      });

      expect(
        partiallyCorrupt.getAction(ClickArea.bottomRight),
        ClickAction.autoScroll,
      );
      expect(partiallyCorrupt.getAction(ClickArea.topLeft), ClickAction.none);

      final fullyCorrupt = GestureConfig.fromJson({
        'areaActionMap': {
          '-1': ClickAction.nextPage.index,
          'bad-key': ClickAction.previousPage.index,
          '${ClickArea.topRight.index}': 'bad-action',
        },
      });

      expect(
        fullyCorrupt.areaActionMap,
        equals(GestureConfig.defaultConfig().areaActionMap),
      );
    });
  });

  group('GestureHandler', () {
    test(
      'default tap zones dispatch previous, menu, next, and none actions',
      () {
        final calls = <String>[];
        final handler = _handler(
          GestureConfig.defaultConfig(),
          onPreviousPage: () => calls.add('previousPage'),
          onToggleMenu: () => calls.add('showMenu'),
          onNextPage: () => calls.add('nextPage'),
        );

        handler.handleTap(_tapAt(const Offset(50, 300)));
        handler.handleTap(_tapAt(const Offset(150, 300)));
        handler.handleTap(_tapAt(const Offset(250, 300)));
        handler.handleTap(_tapAt(const Offset(150, 50)));

        expect(calls, equals(['previousPage', 'showMenu', 'nextPage']));
      },
    );

    test('custom tap actions dispatch their matching callbacks', () {
      final calls = <String>[];
      final handler = _handler(
        const GestureConfig(
          areaActionMap: {
            ClickArea.topLeft: ClickAction.nextChapter,
            ClickArea.topCenter: ClickAction.previousChapter,
            ClickArea.topRight: ClickAction.addBookmark,
            ClickArea.middleLeft: ClickAction.search,
            ClickArea.middleCenter: ClickAction.brightness,
            ClickArea.middleRight: ClickAction.autoScroll,
            ClickArea.bottomLeft: ClickAction.none,
            ClickArea.bottomCenter: ClickAction.nextPage,
            ClickArea.bottomRight: ClickAction.previousPage,
          },
        ),
        onNextChapter: () => calls.add('nextChapter'),
        onPreviousChapter: () => calls.add('previousChapter'),
        onAddBookmark: () => calls.add('addBookmark'),
        onSearch: () => calls.add('search'),
        onBrightness: () => calls.add('brightness'),
        onAutoScroll: () => calls.add('autoScroll'),
        onNextPage: () => calls.add('nextPage'),
        onPreviousPage: () => calls.add('previousPage'),
      );

      for (final position in _zoneCenters) {
        handler.handleTap(_tapAt(position));
      }

      expect(
        calls,
        equals([
          'nextChapter',
          'previousChapter',
          'addBookmark',
          'search',
          'brightness',
          'autoScroll',
          'nextPage',
          'previousPage',
        ]),
      );
    });

    test('drag direction follows the dominant axis and ignores ties', () {
      final handler = _handler(GestureConfig.defaultConfig());

      expect(
        handler.calculateDragDirection(_dragUpdate(const Offset(-12, 2))),
        PageDirection.next,
      );
      expect(
        handler.calculateDragDirection(_dragUpdate(const Offset(12, -2))),
        PageDirection.previous,
      );
      expect(
        handler.calculateDragDirection(_dragUpdate(const Offset(1, -12))),
        PageDirection.next,
      );
      expect(
        handler.calculateDragDirection(_dragUpdate(const Offset(-1, 12))),
        PageDirection.previous,
      );
      expect(
        handler.calculateDragDirection(_dragUpdate(const Offset(8, 8))),
        isNull,
      );
      expect(handler.calculateDragDirection(_dragUpdate(Offset.zero)), isNull);
    });
  });
}

const _pageSize = Size(300, 600);

const _zoneCenters = <Offset>[
  Offset(50, 50),
  Offset(150, 50),
  Offset(250, 50),
  Offset(50, 300),
  Offset(150, 300),
  Offset(250, 300),
  Offset(50, 500),
  Offset(150, 500),
  Offset(250, 500),
];

GestureHandler _handler(
  GestureConfig config, {
  VoidCallback? onNextPage,
  VoidCallback? onPreviousPage,
  VoidCallback? onNextChapter,
  VoidCallback? onPreviousChapter,
  VoidCallback? onToggleMenu,
  VoidCallback? onAddBookmark,
  VoidCallback? onSearch,
  VoidCallback? onBrightness,
  VoidCallback? onAutoScroll,
}) {
  return GestureHandler(
    config: config,
    pageSize: _pageSize,
    onNextPage: onNextPage,
    onPreviousPage: onPreviousPage,
    onNextChapter: onNextChapter,
    onPreviousChapter: onPreviousChapter,
    onToggleMenu: onToggleMenu,
    onAddBookmark: onAddBookmark,
    onSearch: onSearch,
    onBrightness: onBrightness,
    onAutoScroll: onAutoScroll,
  );
}

TapDownDetails _tapAt(Offset position) {
  return TapDownDetails(globalPosition: position, localPosition: position);
}

DragUpdateDetails _dragUpdate(Offset delta) {
  return DragUpdateDetails(globalPosition: Offset.zero, delta: delta);
}
