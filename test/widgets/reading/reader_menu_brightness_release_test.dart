import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/widgets/reading/reader_menu_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late ReadBookProvider provider;
  late _FakeBrightnessControlService brightnessService;
  final dbService = DatabaseService.instance;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final prefs = await SharedPreferences.getInstance();
    brightnessService = _FakeBrightnessControlService(initialBrightness: 0.42);
    provider = ReadBookProvider(
      readingStatsRepository: ReadingStatsRepository(
        databaseService: dbService,
      ),
      effectiveReplaceService: EffectiveReplaceService.instance,
      bookmarkService: BookmarkService(
        bookmarkRepository: BookmarkRepository(databaseService: dbService),
      ),
      configService: ReadConfigManager(sharedPreferences: prefs),
      brightnessService: brightnessService,
      ttsService: TTSService(),
      readingService: BookReadingService(),
    );
    provider.toggleMenu();
  });

  Future<void> openBrightness(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<ReadBookProvider>.value(value: provider),
          Provider<FontLoaderService>(create: (_) => FontLoaderService()),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: ReaderMenuWidget(
              onClose: () {},
              onShowChapterList: () {},
              onConfigChanged: (_) {},
              onAddBookmark: () {},
              onSourceLogin: () async {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('排版'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('reader-settings-open-brightness')),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('阅读器显示设置提供亮度滑块并可调整亮度', (tester) async {
    addTearDown(provider.dispose);
    await openBrightness(tester);
    final brightnessControls = find.byKey(
      const ValueKey('reader-brightness-controls'),
    );
    expect(brightnessControls, findsOneWidget);
    expect(find.text('亮度'), findsOneWidget);

    final brightnessSlider = find.descendant(
      of: find.byKey(const ValueKey('reader-brightness-slider-row')),
      matching: find.byType(Slider),
    );
    expect(brightnessSlider, findsOneWidget);

    final initial = provider.readerBrightness;
    expect(initial, 0.42);
    expect(brightnessService.setCalls, isEmpty);
    await tester.tap(find.byTooltip('增大屏幕'));
    await tester.pumpAndSettle();
    expect(provider.readerBrightness, closeTo(initial + 0.05, 0.001));
    await tester.tap(find.byTooltip('减小屏幕'));
    await tester.pumpAndSettle();
    expect(provider.readerBrightness, closeTo(initial, 0.001));
    final track = tester.getRect(brightnessSlider);
    await tester.tapAt(track.centerRight - const Offset(24, 0));
    await tester.pump();

    expect(brightnessService.setCalls, isNotEmpty);
    expect(provider.hasReaderBrightness, isTrue);

    final undo = find.byKey(const ValueKey('reader-settings-undo'));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(provider.hasReaderBrightness, isFalse);
    expect(
      provider.readerBrightness,
      await brightnessService.getSystemBrightness(),
    );
  });

  test('手动调整后退出，保留进入前已有的应用亮度', () async {
    brightnessService.hasApplicationBrightnessValue = true;
    try {
      await provider.loadReaderBrightness();
      await provider.updateReaderBrightness(0.8);
      await provider.updateReaderBrightness(0.6);
      expect(brightnessService.currentBrightness, 0.6);
    } finally {
      provider.dispose();
    }
    expect(brightnessService.currentBrightness, 0.42);
    expect(brightnessService.hasApplicationBrightnessValue, isTrue);
  });

  test('迟到的亮度查询不能覆盖刚手调的值，恢复系统后退出不再改动亮度', () async {
    try {
      final loading = provider.loadReaderBrightness();
      await provider.updateReaderBrightness(0.7);
      await loading;
      expect(provider.readerBrightness, 0.7);
      expect(provider.hasReaderBrightness, isTrue);
      await provider.resetReaderBrightness();
      brightnessService.currentBrightness = 0.28;
    } finally {
      provider.dispose();
    }
    expect(brightnessService.currentBrightness, 0.28);
  });

  testWidgets('撤销跟随系统后退出仍保留原应用亮度', (tester) async {
    brightnessService.hasApplicationBrightnessValue = true;
    try {
      await openBrightness(tester);
      await tester.tap(find.byKey(const ValueKey('reader-brightness-reset')));
      await tester.pumpAndSettle();
      expect(brightnessService.hasApplicationBrightnessValue, isFalse);
      await tester.tap(find.byKey(const ValueKey('reader-settings-undo')));
      await tester.pumpAndSettle();
      expect(provider.readerBrightness, 0.42);
      expect(provider.hasReaderBrightness, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    } finally {
      provider.dispose();
    }
    expect(brightnessService.currentBrightness, 0.42);
    expect(brightnessService.hasApplicationBrightnessValue, isTrue);
  });

  testWidgets('亮度重置按钮达到48pt触控区域', (tester) async {
    addTearDown(provider.dispose);
    await openBrightness(tester);
    final resetBtn = find.byKey(const ValueKey('reader-brightness-reset'));
    expect(resetBtn, findsOneWidget);
    final resetSize = tester.getSize(resetBtn);
    expect(resetSize.width, greaterThanOrEqualTo(48));
    expect(resetSize.height, greaterThanOrEqualTo(48));
    await tester.tap(find.byTooltip('减小屏幕'));
    await tester.pumpAndSettle();
    expect(provider.hasReaderBrightness, isTrue);
    await tester.tap(resetBtn);
    await tester.pumpAndSettle();
    expect(provider.hasReaderBrightness, isFalse);
    expect(brightnessService.hasApplicationBrightnessValue, isFalse);
    expect(
      provider.readerBrightness,
      await brightnessService.getSystemBrightness(),
    );
  });
}

class _FakeBrightnessControlService implements BrightnessControlService {
  _FakeBrightnessControlService({required double initialBrightness})
    : currentBrightness = initialBrightness;

  double currentBrightness;
  bool hasApplicationBrightnessValue = false;
  final List<double> setCalls = <double>[];

  @override
  Future<void> applyPreset(BrightnessPreset preset) async {
    await setBrightness(preset.value);
  }

  @override
  Future<double> getCurrentBrightness() async => currentBrightness;

  @override
  Future<double> getSystemBrightness() async => 0.5;

  @override
  Future<bool> hasApplicationBrightness() async =>
      hasApplicationBrightnessValue;

  @override
  Future<void> resetBrightness() async {
    hasApplicationBrightnessValue = false;
    currentBrightness = 0.5;
  }

  @override
  Future<void> setBrightness(double brightness) async {
    currentBrightness = brightness.clamp(0.0, 1.0);
    hasApplicationBrightnessValue = true;
    setCalls.add(currentBrightness);
  }

  @override
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  }) async {
    await setBrightness(targetBrightness);
  }
}
