import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/pages/book/audio/widgets/audio_progress_bar.dart';
import 'package:legado_ios/pages/book/manga/config/manga_config.dart';
import 'package:legado_ios/pages/book/manga/widgets/manga_settings_panel.dart';
import 'package:legado_ios/pages/book/video/video_fullscreen_page.dart';
import 'package:legado_ios/pages/book/video/video_play_state.dart';
import 'package:legado_ios/pages/book/video/video_reader_page.dart';
import 'package:legado_ios/pages/book/video/widgets/video_progress_bar.dart';
import 'package:legado_ios/providers/video_player_provider.dart';
import 'package:video_player/video_player.dart';

void main() {
  testWidgets(
    'fullscreen follows the existing orientation and system UI policy',
    (tester) async {
      final platformCalls = <MethodCall>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        platformCalls.add(call);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      final provider = _PlayingVideo();
      addTearDown(provider.dispose);

      // A caller that has chosen a particular orientation and overlay policy must
      // not have these preferences replaced by entering or leaving fullscreen.
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
      ]);
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: [SystemUiOverlay.top],
      );
      platformCalls.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => VideoFullscreenButton(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => VideoFullscreenPage(provider: provider),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byTooltip('全屏'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoFullscreenPage), findsOneWidget);
      expect(find.byTooltip('退出全屏'), findsOneWidget);
      await tester.tap(find.byTooltip('退出全屏'));
      await tester.pumpAndSettle();
      expect(find.byType(VideoFullscreenPage), findsNothing);
      expect(find.byTooltip('全屏'), findsOneWidget);
      expect(
        platformCalls.where(
          (call) =>
              call.method == 'SystemChrome.setPreferredOrientations' ||
              call.method == 'SystemChrome.setEnabledSystemUIMode' ||
              call.method == 'SystemChrome.setEnabledSystemUIOverlays',
        ),
        isEmpty,
      );
      expect(provider.isPlaying, isTrue);
      expect(provider.playbackChanges, 0);
    },
  );

  testWidgets('video controls keep accessible targets in a narrow fullscreen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(260, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final provider = _PlayingVideo();
    addTearDown(provider.dispose);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: VideoFullscreenPage(provider: provider),
      ),
    );
    for (final label in ['退出全屏', '快退 15 秒', '暂停', '快进 15 秒']) {
      final target = find.byTooltip(label);
      expect(target, findsOneWidget);
      expect(tester.getSize(target).shortestSide, greaterThanOrEqualTo(44));
    }
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('快进 15 秒'));
    expect(provider.playbackChanges, 1);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('audio durations fit narrow large-text progress controls', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(3)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 180,
              child: AudioProgressBarView(
                position: const Duration(minutes: 120),
                duration: const Duration(minutes: 360),
                bufferedPosition: const Duration(minutes: 200),
                onSeek: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('120:00'), findsOneWidget);
    expect(find.text('360:00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('manga preload controls can be operated at large text size', (
    tester,
  ) async {
    MangaConfig? updated;
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 280,
              child: MangaSettingsPanel(
                config: MangaConfig(preloadCount: 5),
                onConfigChanged: (config) => updated = config,
              ),
            ),
          ),
        ),
      ),
    );
    final increase = find.byTooltip('增加预加载页数');
    await tester.ensureVisible(increase);
    expect(tester.getSize(increase).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(increase);
    expect(updated?.preloadCount, 6);
    expect(tester.takeException(), isNull);
  });
}

class _PlayingVideo extends ChangeNotifier implements VideoPlayerProvider {
  int playbackChanges = 0;

  @override
  bool get isPlaying => true;
  @override
  VideoPlayState get playState => VideoPlayState.playing;
  @override
  VideoPlayerController? get controller => null;
  @override
  BookChapter? get currentChapter => null;
  @override
  bool get canPlayPrevious => false;
  @override
  bool get canPlayNext => false;
  @override
  Duration get position => const Duration(minutes: 1);
  @override
  Duration get duration => const Duration(minutes: 2);
  @override
  double get progress => 0.5;
  @override
  String formatDuration(Duration duration) => formatVideoDuration(duration);
  @override
  Future<void> togglePlayPause() async {
    playbackChanges++;
  }

  @override
  Future<void> pause() async {
    playbackChanges++;
  }

  @override
  Future<void> playPrevious() async {
    playbackChanges++;
  }

  @override
  Future<void> playNext() async {
    playbackChanges++;
  }

  @override
  Future<void> rewind([Duration duration = const Duration(seconds: 15)]) async {
    playbackChanges++;
  }

  @override
  Future<void> fastForward([
    Duration duration = const Duration(seconds: 15),
  ]) async {
    playbackChanges++;
  }

  @override
  Future<void> seekTo(Duration position) async {
    playbackChanges++;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
