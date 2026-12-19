import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/tts/tts_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a stopped utterance cannot advance a replacement queue', () async {
    final engine = _SpeechEngine();
    final service = TTSService(flutterTts: engine);
    addTearDown(service.dispose);
    await service.setContent(['old']);
    await service.play();
    await Future<void>.delayed(Duration.zero);
    await service.stop();
    await service.setContent(['new', 'next']);
    await service.play();
    engine.results.first.complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(engine.spoken, ['old', 'new']);
    engine.results[1].complete(1);
    await Future<void>.delayed(Duration.zero);
    expect(engine.spoken, ['old', 'new', 'next']);
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.macOS]) {
    test('$platform drains a late cancellation before restarting', () async {
      debugDefaultTargetPlatformOverride = platform;
      final engine = _SpeechEngine();
      final service = TTSService(flutterTts: engine);
      addTearDown(() async {
        await service.dispose();
        debugDefaultTargetPlatformOverride = null;
      });

      await service.setContent(['same', 'next']);
      await service.play();
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['same']);
      expect(engine.results, isEmpty, reason: 'speak must reply immediately');
      final staleCompletion = engine.onComplete!;
      final pause = service.pause();
      await Future<void>.delayed(Duration.zero);
      expect(engine.stopCalls, 0, reason: 'unspoken utterances do not cancel');
      engine.onStart!();
      await pause;
      expect(engine.stopCalls, 1);
      expect(service.isPaused, isTrue);
      final resume = service.resume();
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['same']);
      engine.onCancel!();
      await resume;
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['same', 'same']);
      staleCompletion();
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['same', 'same']);
      engine.onComplete!();
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['same', 'same', 'next']);
      engine.onComplete!();
      await Future<void>.delayed(Duration.zero);
      expect(service.isStopped, isTrue);
    });
  }

  test(
    'iOS preview drains old reader speech and reports native errors',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      SharedPreferences.setMockInitialValues({});
      final engine = _SpeechEngine();
      final reader = TTSService(flutterTts: engine);
      final config = TTSConfigProvider(
        ttsService: TTSService(flutterTts: engine),
      );
      addTearDown(() async {
        config.dispose();
        await reader.dispose();
        debugDefaultTargetPlatformOverride = null;
      });

      await reader.setContent(['sample', 'reader next']);
      await reader.play();
      await Future<void>.delayed(Duration.zero);
      engine.onStart!();
      final errors = <String>[];
      await config.testTTS(testText: 'sample', onError: errors.add);
      expect(reader.isStopped, isTrue);
      expect(engine.spoken, ['sample']);
      engine.onComplete!(); // Native finish won the race with stop.
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['sample', 'sample']);
      expect(errors, isEmpty);
      engine.onError!('native speech failed');
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['Bad state: native speech failed']);
    },
  );

  test(
    'preview reports late errors only for the current live preview',
    () async {
      SharedPreferences.setMockInitialValues({});
      final engine = _SpeechEngine();
      final config = TTSConfigProvider(
        ttsService: TTSService(flutterTts: engine),
      );
      final errors = <String>[];
      await config.testTTS(testText: 'old', onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      await config.testTTS(testText: 'current', onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      engine.results[0].completeError(StateError('superseded'));
      engine.results[1].completeError(StateError('late preview failure'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['Bad state: late preview failure']);

      await config.testTTS(testText: 'stopped', onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      await config.stopPreview();
      engine.results[2].completeError(StateError('after stop'));
      await config.testTTS(testText: 'disposed', onError: errors.add);
      await Future<void>.delayed(Duration.zero);
      config.dispose();
      engine.results[3].completeError(StateError('after disposal'));
      await Future<void>.delayed(Duration.zero);
      expect(errors, ['Bad state: late preview failure']);
    },
  );

  test('blank content neither starts speech nor reports an error', () async {
    final engine = _SpeechEngine();
    final service = TTSService(flutterTts: engine);
    addTearDown(service.dispose);
    await service.setContent(['', '  ', '\n']);
    await service.play();
    expect(service.state, TTSState.stopped);
    expect(service.playbackError, isNull);
    expect(engine.spoken, isEmpty);
  });

  test(
    'preview uses persisted configuration and reset preserves other preferences',
    () async {
      SharedPreferences.setMockInitialValues({
        'tts_speech_rate': 0.65,
        'unrelated': true,
      });
      final engine = _SpeechEngine();
      final config = TTSConfigProvider(
        ttsService: TTSService(flutterTts: engine),
      );
      addTearDown(config.dispose);
      await config.testTTS(testText: 'preview');
      await Future<void>.delayed(Duration.zero);
      expect(engine.spoken, ['preview']);
      expect(engine.rate, 0.65);
      await config.resetToDefaults();
      final preferences = await SharedPreferences.getInstance();
      expect(preferences.getBool('unrelated'), isTrue);
      expect(preferences.getDouble('tts_speech_rate'), isNull);
    },
  );

  test(
    'iOS screen stays awake only while configured playback is active',
    () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      const channel = MethodChannel('legado/reading_session');
      final calls = <Object?>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'setKeepAwake') calls.add(call.arguments);
        return null;
      });
      final service = TTSService(flutterTts: _SpeechEngine());
      addTearDown(() async {
        await service.dispose();
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      });
      service.setKeepAwake(true);
      await service.setContent(['one line']);
      expect(calls, isEmpty);
      await service.play();
      await service.pause();
      await service.resume();
      await service.dispose();
      expect(calls, [true, false, true, false]);
    },
  );
}

class _SpeechEngine extends Fake implements FlutterTts {
  final spoken = <String>[];
  final results = <Completer<int>>[];

  bool _awaitCompletion = true;
  int stopCalls = 0;
  VoidCallback? onStart;
  VoidCallback? onComplete;
  VoidCallback? onCancel;
  ErrorHandler? onError;

  @override
  Future<dynamic> awaitSpeakCompletion(bool awaitCompletion) async {
    _awaitCompletion = awaitCompletion;
    return 1;
  }

  @override
  void setStartHandler(VoidCallback callback) => onStart = callback;
  @override
  void setCompletionHandler(VoidCallback callback) => onComplete = callback;
  @override
  void setCancelHandler(VoidCallback callback) => onCancel = callback;
  @override
  void setErrorHandler(ErrorHandler handler) => onError = handler;
  @override
  Future<dynamic> setSpeechRate(double rate) async {
    this.rate = rate;
    return 1;
  }

  double? rate;
  @override
  Future<dynamic> autoStopSharedSession(bool autoStop) async => 1;
  @override
  Future<dynamic> setPitch(double pitch) async => 1;
  @override
  Future<dynamic> clearVoice() async {
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      throw MissingPluginException('clearVoice');
    }
    return 1;
  }

  @override
  Future<dynamic> setLanguage(String language) async => 1;
  @override
  Future<dynamic> setVolume(double volume) async => 1;
  @override
  void setProgressHandler(ProgressHandler callback) {}
  @override
  Future<dynamic> speak(String text, {bool focus = false}) {
    spoken.add(text);
    if (!_awaitCompletion) return Future.value(1);
    final result = Completer<int>();
    results.add(result);
    return result.future;
  }

  @override
  Future<dynamic> stop() async {
    stopCalls++;
    return 1;
  }
}
