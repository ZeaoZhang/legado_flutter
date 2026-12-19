import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/reader_page.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'closing the source sheet during a switch keeps the reader open',
    (tester) async {
      final navigator = GlobalKey<NavigatorState>();
      final finishSwitch = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: const Text('Bookshelf')),
      );
      navigator.currentState!.push<void>(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showReaderSourceRecoverySheet(
                context: context,
                backgroundColor: Colors.white,
                onSourceChanged: (_) => finishSwitch.future,
                builder: (context, changeSource) => TextButton(
                  onPressed: () => changeSource(Book(bookUrl: 'replacement')),
                  child: const Text('Choose source'),
                ),
              ),
              child: const Text('Reader'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose source'));
      await tester.pump();

      navigator.currentState!.pop();
      await tester
          .pump(); // The sheet is still mounted during its exit animation.
      expect(find.text('Choose source', skipOffstage: false), findsOneWidget);
      finishSwitch.complete();
      await tester.pumpAndSettle();

      expect(find.text('Choose source'), findsNothing);
      expect(find.text('Reader'), findsOneWidget);
      expect(find.text('Bookshelf'), findsNothing);
    },
  );

  testWidgets(
    'failed source open keeps candidates available for another switch',
    (tester) async {
      final attempted = <String>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showReaderSourceRecoverySheet(
                  context: context,
                  backgroundColor: Colors.white,
                  onSourceChanged: (book) async {
                    attempted.add(book.bookUrl);
                    if (book.bookUrl == 'broken') {
                      throw StateError('No chapter body');
                    }
                  },
                  builder: (context, changeSource) => Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: () async {
                          await expectLater(
                            changeSource(Book(bookUrl: 'broken')),
                            throwsStateError,
                          );
                        },
                        child: const Text('Broken source'),
                      ),
                      TextButton(
                        onPressed: () => changeSource(Book(bookUrl: 'working')),
                        child: const Text('Working source'),
                      ),
                    ],
                  ),
                ),
                child: const Text('Reader'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Reader'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Broken source'));
      await tester.pumpAndSettle();
      expect(find.text('Working source'), findsOneWidget);
      await tester.tap(find.text('Working source'));
      await tester.pumpAndSettle();
      expect(attempted, ['broken', 'working']);
      expect(find.text('Working source'), findsNothing);
      expect(find.text('Reader'), findsOneWidget);
    },
  );

  testWidgets(
    'login and previous readable chapter are direct recovery actions',
    (tester) async {
      var logins = 0;
      var sourceChanges = 0;
      var previous = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReaderErrorRecoveryView(
              config: ReadConfig.defaultConfig,
              title: '需要登录书源',
              message: '登录后重新加载本章。',
              expanded: false,
              onRetry: () async {},
              onBack: () {},
              onToggleExpanded: () {},
              onClearCacheAndRetry: null,
              onRestart: () {},
              onChangeSource: () => sourceChanges++,
              onLogin: () async {
                logins++;
              },
              onPreviousReadable: () async {
                previous++;
              },
            ),
          ),
        ),
      );
      expect(find.text('需要登录书源'), findsOneWidget);
      await tester.tap(find.text('登录书源'));
      await tester.tap(find.text('换源阅读'));
      expect(sourceChanges, 1);
      await tester.tap(find.text('上一可读章'));
      expect(logins, 1);
      expect(previous, 1);
    },
  );

  testWidgets('retry and online refetch are separate recovery actions', (
    tester,
  ) async {
    var retries = 0;
    var refetches = 0;
    await _pumpRecoveryView(tester);
    expect(find.text('联网重取本章'), findsNothing);
    expect(find.text('换源阅读'), findsNothing);

    await _pumpRecoveryView(
      tester,
      onRetry: () async => retries++,
      onRefetchOnline: () async => refetches++,
    );
    await tester.tap(find.text('重试'));
    expect(retries, 1);
    expect(refetches, 0);
    await tester.tap(find.text('联网重取本章'));
    expect(retries, 1);
    expect(refetches, 1);
  });

  for (final size in <Size>[const Size(667, 375), const Size(844, 390)]) {
    testWidgets('long reader error remains scrollable at '
        '${size.width.toInt()}x${size.height.toInt()}', (tester) async {
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await _pumpRecoveryView(
        tester,
        message: List<String>.filled(24, '章节内容加载失败，请检查书源状态或稍后重试。').join(),
      );

      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const ValueKey('reader-error-recovery-scroll')),
        findsOneWidget,
      );

      final disclosure = find.byKey(
        const ValueKey('reader-error-more-solutions'),
      );
      await tester.ensureVisible(disclosure);
      await tester.pumpAndSettle();
      final disclosureSize = tester.getSize(disclosure);
      expect(disclosureSize.width, greaterThanOrEqualTo(48));
      expect(disclosureSize.height, greaterThanOrEqualTo(48));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('disclosure exposes one button with expanded state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      var expanded = false;

      await _pumpRecoveryView(
        tester,
        expanded: expanded,
        onToggleExpanded: () {
          expanded = !expanded;
        },
      );

      final semanticsFinder = find.byKey(
        const ValueKey('reader-error-more-solutions-semantics'),
      );
      var node = tester.getSemantics(semanticsFinder);
      expect(node.label, '更多解决方式');
      expect(node.flagsCollection.isButton, isTrue);
      expect(node.flagsCollection.isExpanded, Tristate.isFalse);
      expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(find.semantics.byLabel('更多解决方式'), findsOne);

      await tester.tap(
        find.byKey(const ValueKey('reader-error-more-solutions')),
      );
      await tester.pump();
      await _pumpRecoveryView(tester, expanded: expanded);

      node = tester.getSemantics(semanticsFinder);
      expect(expanded, isTrue);
      expect(node.flagsCollection.isExpanded, Tristate.isTrue);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('expanded recovery actions remain reachable and callable', (
    tester,
  ) async {
    var clearCacheCalls = 0;
    var restartCalls = 0;
    await tester.binding.setSurfaceSize(const Size(667, 375));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await _pumpRecoveryView(
      tester,
      expanded: true,
      message: List<String>.filled(8, '较长错误信息。').join(),
      onClearCacheAndRetry: () async {
        clearCacheCalls += 1;
      },
      onRestart: () {
        restartCalls += 1;
      },
    );

    for (final key in <String>[
      'reader-error-clear-cache',
      'reader-error-restart',
    ]) {
      final action = find.byKey(ValueKey(key));
      expect(action, findsOneWidget);
      await tester.ensureVisible(action);
      await tester.pumpAndSettle();
      expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
      await tester.tap(action);
      await tester.pumpAndSettle();
      if (key == 'reader-error-clear-cache') {
        expect(clearCacheCalls, 0);
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();
        expect(clearCacheCalls, 0);
        await tester.tap(action);
        await tester.pumpAndSettle();
        await tester.tap(find.text('清理并重试'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    }

    expect(clearCacheCalls, 1);
    expect(restartCalls, 1);
  });

  for (final primary in ['source', 'login', 'cached', 'retry', 'reimport']) {
    testWidgets('single recovery action for $primary', (tester) async {
      await tester.binding.setSurfaceSize(const Size(568, 320));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final config = ReadConfig.darkConfig;
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: Scaffold(
              body: ReaderErrorRecoveryView(
                config: config,
                message: '请检查后重试',
                expanded: false,
                onRetry: () async {},
                onRestart: () {},
                onBack: () {},
                onToggleExpanded: () {},
                onClearCacheAndRetry: null,
                missingBody: primary == 'source' || primary == 'login',
                offline: primary == 'cached' || primary == 'retry',
                onChangeSource: primary == 'reimport' ? null : () {},
                onLogin: primary == 'login' ? () async {} : null,
                onPreviousReadable: primary == 'cached' ? () async {} : null,
                onReimport: primary == 'reimport' ? () {} : null,
              ),
            ),
          ),
        ),
      );
      final highlighted = tester
          .widgetList<CupertinoButton>(find.byType(CupertinoButton))
          .where(
            (button) =>
                button.color ==
                ReaderChromePalette.fromConfig(config).accentColor,
          );
      expect(highlighted.single.key, ValueKey('reader-error-$primary'));
      if (primary == 'reimport') expect(find.text('换源阅读'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('recovery actions use reader chrome palette roles', (
    tester,
  ) async {
    final config = ReadConfig.darkConfig;
    final palette = ReaderChromePalette.fromConfig(config);
    await _pumpRecoveryView(tester, config: config, expanded: true);

    final retry = tester.widget<CupertinoButton>(
      find.byKey(const ValueKey('reader-error-retry')),
    );
    final back = tester.widget<CupertinoButton>(
      find.byKey(const ValueKey('reader-error-back')),
    );
    final disclosure = tester.widget<CupertinoButton>(
      find.byKey(const ValueKey('reader-error-more-solutions')),
    );
    final restart = tester.widget<CupertinoButton>(
      find.byKey(const ValueKey('reader-error-restart')),
    );

    expect(retry.color, palette.accentColor);
    expect(retry.foregroundColor, palette.onAccentColor);
    expect(back.color, palette.accentSoftColor);
    expect(back.foregroundColor, palette.onAccentSoftColor);
    expect(disclosure.color, palette.accentSoftColor);
    expect(disclosure.foregroundColor, palette.onAccentSoftColor);
    expect(restart.color, palette.mutedFillColor);
    expect(restart.foregroundColor, palette.textColor);
  });
}

Future<void> _pumpRecoveryView(
  WidgetTester tester, {
  ReadConfig? config,
  String message = '加载章节时发生错误。',
  bool expanded = false,
  Future<void> Function()? onRetry,
  Future<void> Function()? onRefetchOnline,
  VoidCallback? onBack,
  VoidCallback? onToggleExpanded,
  Future<void> Function()? onClearCacheAndRetry,
  VoidCallback? onRestart,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ReaderErrorRecoveryView(
          config: config ?? ReadConfig.defaultConfig,
          message: message,
          expanded: expanded,
          onRetry: onRetry ?? () async {},
          onRefetchOnline: onRefetchOnline,
          onBack: onBack ?? () {},
          onToggleExpanded: onToggleExpanded ?? () {},
          onClearCacheAndRetry: onClearCacheAndRetry ?? () async {},
          onRestart: onRestart ?? () {},
        ),
      ),
    ),
  );
  await tester.pump();
}
