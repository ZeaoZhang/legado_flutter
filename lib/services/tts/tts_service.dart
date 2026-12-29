import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:just_audio/just_audio.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/services/tts/http_speech_session.dart';
import 'package:legado_ios/utils/logger.dart';

enum TTSState { stopped, playing, paused, continued }

enum TTSEngine { system, http }

abstract class TTSServiceDelegate {
  void onTTSProgress(int currentParagraph, int totalParagraphs);
  void onTTSWordProgress(int start, int end);
  void onTTSStateChanged(TTSState state);
  void onTTSError(String error);
  void onChapterComplete();
}

// Apple terminal events carry no utterance ID. Keep the native terminal event
// separate from the queue result so stop can unblock Dart immediately without
// letting the next utterance consume the previous one's callback.
class _AppleUtterance {
  final result = Completer<bool>();
  final terminal = Completer<void>();
  final startedOrEnded = Completer<void>();

  void markStartedOrEnded() {
    if (!startedOrEnded.isCompleted) startedOrEnded.complete();
  }

  void cancelQueue() {
    if (!result.isCompleted) result.complete(false);
  }
}

class TTSService {
  TTSService({FlutterTts? flutterTts, AudioPlayer? audioPlayer})
    : _flutterTts = flutterTts,
      _audioPlayer = audioPlayer;

  // The system plugin uses a single native method channel. Preview and book
  // playback must never issue concurrent speak calls.
  static TTSService? _active;
  static FlutterTts? _sharedSystemTts;
  static Future<void> _nativeStop = Future.value();
  static _AppleUtterance? _appleUtterance;
  static void _ignoreTerminal() {}
  static void _ignoreSpeechError(dynamic _) {}
  static void _ignoreProgress(String text, int start, int end, String word) {}
  static const _readingSession = MethodChannel('legado/reading_session');
  static bool _keepAwakeEnabled = false;
  bool _keepAwake = false;
  FlutterTts? _flutterTts;
  AudioPlayer? _audioPlayer;
  HttpSpeechSession? _speechSession;
  Completer<bool>? _httpPlayback;
  AudioSession? _audioSession;
  StreamSubscription<void>? _noisy;
  StreamSubscription<AudioInterruptionEvent>? _interruption;
  Future<void>? _systemInit;
  Future<void>? _sessionInit;
  Future<void> _halt = Future.value();
  _AppleUtterance? _currentAppleUtterance;
  bool _disposed = false;
  bool _starting = false;
  String? _playbackError;
  int _generation = 0;
  TTSState _state = TTSState.stopped;
  TTSEngine _engine = TTSEngine.system;
  HttpTTS? _currentHttpTts;
  bool _systemTtsAvailable = false;
  List<String> _contentList = [];
  int _currentParagraph = 0;
  double _speechRate = 1.0;
  double _volume = 1.0;
  double _pitch = 1.0;
  String? _language;
  String? _voice;
  final Set<TTSServiceDelegate> _delegates = {};

  TTSState get state => _state;
  TTSEngine get engine => _engine;
  HttpTTS? get currentHttpTts => _currentHttpTts;
  bool get isPlaying => _state == TTSState.playing;
  bool get isPaused => _state == TTSState.paused;
  bool get isStopped => _state == TTSState.stopped;
  int get currentParagraph => _currentParagraph;
  int get totalParagraphs => _contentList.length;
  double get speechRate => _speechRate;
  double get volume => _volume;
  double get pitch => _pitch;
  String? get language => _language;
  String? get voice => _voice;
  bool get isSystemTtsAvailable => _systemTtsAvailable;
  String? get playbackError => _playbackError;

  static bool get _usesAppleCallbacks =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS);

  Future<void> initialize() async {
    if (_disposed || _engine != TTSEngine.system) return;
    await (_systemInit ??= _initializeSystemTTS());
  }

  Future<void> _initializeSystemTTS() async {
    try {
      _flutterTts ??= _sharedSystemTts ??= FlutterTts();
      // didCancel does not settle a pending speak result on either Apple plugin.
      await _flutterTts!.awaitSpeakCompletion(!_usesAppleCallbacks);
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS) {
        await _flutterTts!.autoStopSharedSession(false);
      }
      _systemTtsAvailable = true;
    } catch (e) {
      AppLogger.instance.debug('[TTSService] 系统 TTS 初始化失败: $e');
    }
  }

  Future<void> _initializeAudioSession() async {
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      if (_disposed) return;
      _audioSession = session;
      _noisy = session.becomingNoisyEventStream.listen((_) => _interrupt());
      _interruption = session.interruptionEventStream.listen((event) {
        if (event.begin) _interrupt();
      });
    } catch (e) {
      AppLogger.instance.debug('[TTSService] 音频会话初始化失败: $e');
    }
  }

  void _interrupt() {
    // No automatic resume after unplugging headphones or losing audio focus.
    if (identical(_active, this)) {
      unawaited(pause().catchError((Object error) => _reportError(error)));
    }
  }

  Future<void> _applySystemConfiguration(FlutterTts tts, int generation) async {
    await tts.setSpeechRate(_speechRate);
    if (!_owns(generation)) return;
    await tts.setVolume(_volume);
    if (!_owns(generation)) return;
    await tts.setPitch(_pitch);
    if (!_owns(generation)) return;
    // macOS has no clearVoice; a successful setLanguage resets its voice.
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.macOS) {
      await tts.clearVoice();
      if (!_owns(generation)) return;
    }
    final language =
        _language ?? PlatformDispatcher.instance.locale.toLanguageTag();
    final languageResult = await tts.setLanguage(language);
    if (!_owns(generation)) return;
    if (!kIsWeb &&
        defaultTargetPlatform == TargetPlatform.macOS &&
        languageResult == 0) {
      // An unsupported locale leaves the preceding service's voice selected.
      final languages = await tts.getLanguages as List;
      if (!_owns(generation)) return;
      if (languages.isNotEmpty) {
        await tts.setLanguage(languages.first as String);
      }
    }
    if (!_owns(generation)) return;
    if (_voice case final voice?) {
      final locale = _language ?? await _findVoiceLocale(tts, voice);
      if (!_owns(generation)) return;
      if (locale != null) {
        await tts.setVoice({'name': voice, 'locale': locale});
      }
    }
  }

  void addDelegate(TTSServiceDelegate delegate) => _delegates.add(delegate);
  void removeDelegate(TTSServiceDelegate delegate) =>
      _delegates.remove(delegate);
  void clearDelegates() => _delegates.clear();

  Future<void> setSpeechRate(double rate) async {
    _speechRate = rate.clamp(0.1, 3.0);
  }

  Future<void> setVolume(double volume) async {
    _volume = volume.clamp(0.0, 1.0);
  }

  Future<void> setPitch(double pitch) async {
    _pitch = pitch.clamp(0.5, 2.0);
  }

  Future<void> setLanguage(String? language) async {
    _language = language;
  }

  Future<void> setVoice(String? voice) async {
    _voice = voice;
  }

  void setKeepAwake(bool enabled) {
    _keepAwake = enabled;
    if (identical(_active, this)) _syncKeepAwake();
  }

  static void _syncKeepAwake() {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return;
    final enabled = _active?.isPlaying == true && _active!._keepAwake;
    if (_keepAwakeEnabled == enabled) return;
    _keepAwakeEnabled = enabled;
    unawaited(_applyKeepAwake(enabled));
  }

  static Future<void> _applyKeepAwake(bool enabled) async {
    try {
      await _readingSession.invokeMethod<void>('setKeepAwake', enabled);
    } catch (error) {
      AppLogger.instance.debug('[TTSService] 屏幕常亮设置失败: $error');
    }
  }

  Future<void> setEngine(TTSEngine engine, {HttpTTS? httpTts}) async {
    if (_engine == engine && identical(_currentHttpTts, httpTts)) return;
    await stop();
    _engine = engine;
    _currentHttpTts = httpTts;
  }

  Future<void> setContent(List<String> content) async {
    if (!isStopped || _starting) await stop();
    _contentList = content.where((text) => text.trim().isNotEmpty).toList();
    _currentParagraph = 0;
    _playbackError = null;
  }

  Future<void> play() async {
    if (_disposed ||
        _starting ||
        isPlaying ||
        _currentParagraph >= _contentList.length) {
      return;
    }
    _playbackError = null;
    final generation = ++_generation;
    _starting = true;
    try {
      final previous = _active;
      _active = this;
      if (previous != null && !identical(previous, this)) {
        await previous.stop();
      }
      await _halt;
      await _nativeStop;
      if (!_owns(generation)) return;
      await (_sessionInit ??= _initializeAudioSession());
      if (!_owns(generation)) return;
      await initialize();
      if (!_owns(generation)) return;
      if (_engine == TTSEngine.system && !isSystemTtsAvailable) {
        throw StateError('当前平台暂不支持系统朗读');
      }
      if (_engine == TTSEngine.http && _currentHttpTts == null) {
        throw StateError('请先选择 HTTP 朗读引擎');
      }
      final activation = _audioSession?.setActive(true);
      if (activation != null) {
        _nativeStop = activation.then<void>((_) {}, onError: (Object _) {});
      }
      if (await activation == false) {
        throw StateError('无法获取音频焦点');
      }
      if (!_owns(generation)) return;
      _starting = false;
      _setState(TTSState.playing);
      unawaited(_readQueue(generation));
    } catch (error) {
      if (_owns(generation)) _fail(error);
    }
  }

  bool _owns(int generation) =>
      !_disposed && generation == _generation && identical(_active, this);

  Future<bool> _speakOnApple(FlutterTts tts, String text) async {
    final utterance = _AppleUtterance();
    _appleUtterance = _currentAppleUtterance = utterance;

    void finish({bool completed = false, Object? error}) {
      if (!identical(_appleUtterance, utterance)) return;
      _appleUtterance = null;
      if (identical(_currentAppleUtterance, utterance)) {
        _currentAppleUtterance = null;
      }
      tts.setStartHandler(_ignoreTerminal);
      tts.setCompletionHandler(_ignoreTerminal);
      tts.setCancelHandler(_ignoreTerminal);
      tts.setErrorHandler(_ignoreSpeechError);
      utterance.markStartedOrEnded();
      utterance.terminal.complete();
      if (!utterance.result.isCompleted) {
        if (error == null) {
          utterance.result.complete(completed);
        } else {
          utterance.result.completeError(error);
        }
      }
    }

    tts.setStartHandler(utterance.markStartedOrEnded);
    tts.setCompletionHandler(() => finish(completed: true));
    tts.setCancelHandler(() => finish());
    tts.setErrorHandler((message) => finish(error: StateError('$message')));
    // Observe both the immediate native acknowledgement and the terminal event.
    // The terminal callback may arrive before the acknowledgement.
    unawaited(() async {
      try {
        if (await tts.speak(text) != 1) finish();
      } catch (error) {
        finish(error: error);
      }
    }());
    return utterance.result.future;
  }

  Future<void> _playHttpParagraph(
    AudioPlayer player,
    AudioSource source,
    int generation,
  ) async {
    if (!_owns(generation)) return;
    final playback = _httpPlayback = Completer<bool>();
    var started = false;

    void fail(Object error, StackTrace stackTrace) {
      if (_owns(generation) && !playback.isCompleted) {
        playback.completeError(error, stackTrace);
      }
    }

    final errors = player.errorStream.listen((error) {
      fail(error, StackTrace.current);
    });
    final states = player.playerStateStream.listen((state) {
      if (started &&
          state.playing &&
          state.processingState == ProcessingState.completed &&
          player.processingState == ProcessingState.completed &&
          _owns(generation) &&
          !playback.isCompleted) {
        playback.complete(true);
      }
    });
    unawaited(() async {
      try {
        await player.setAudioSource(source);
        if (!_owns(generation) || playback.isCompleted) return;
        await player.setVolume(_volume);
        if (!_owns(generation) || playback.isCompleted) return;
        await player.setSpeed(_speechRate);
        if (!_owns(generation) || playback.isCompleted) return;
        started = true;
        // The native play future can resolve before completion or stay pending
        // after a decoder error. Only the state stream advances the queue.
        await player.play();
      } catch (error, stackTrace) {
        fail(error, stackTrace);
      }
    }());
    try {
      if (await playback.future && _owns(generation)) {
        // just_audio leaves `playing` true at the end of a source. Reset it
        // before loading another source and release decoders after the last.
        if (_currentParagraph + 1 == _contentList.length) {
          await player.stop();
        } else {
          await player.pause();
        }
      }
    } finally {
      if (identical(_httpPlayback, playback)) _httpPlayback = null;
      await Future.wait([errors.cancel(), states.cancel()]);
    }
  }

  Future<void> _readQueue(int generation) async {
    try {
      while (_owns(generation) && _currentParagraph < _contentList.length) {
        final text = _contentList[_currentParagraph];
        final paragraph = _currentParagraph;
        for (final delegate in _delegates.toList()) {
          delegate.onTTSProgress(_currentParagraph, _contentList.length);
        }
        if (!_owns(generation)) return;
        if (_engine == TTSEngine.system) {
          final tts = _flutterTts!;
          if (_usesAppleCallbacks) {
            await _appleUtterance?.terminal.future;
            if (!_owns(generation)) return;
          }
          await _applySystemConfiguration(tts, generation);
          if (!_owns(generation)) return;
          tts.setProgressHandler((spoken, start, end, _) {
            if (!_owns(generation) ||
                spoken != text ||
                _currentParagraph != paragraph) {
              return;
            }
            for (final delegate in _delegates.toList()) {
              delegate.onTTSWordProgress(start, end);
            }
          });
          final completed = _usesAppleCallbacks
              ? await _speakOnApple(tts, text)
              : await tts.speak(text) == 1;
          if (!_owns(generation)) return;
          if (!completed) throw StateError('系统朗读未完成');
        } else {
          final player = _audioPlayer ??= AudioPlayer(
            handleInterruptions: false,
            handleAudioSessionActivation: false,
          );
          final session = _speechSession ??= HttpSpeechSession(
            _currentHttpTts!,
          );
          await session.playParagraph(
            _contentList,
            paragraph,
            (source) => _playHttpParagraph(player, source, generation),
          );
          if (!_owns(generation)) return;
        }
        _currentParagraph++;
      }
      if (!_owns(generation)) return;
      _speechSession?.close();
      _speechSession = null;
      final completed = _delegates.toList();
      if (_engine == TTSEngine.system) {
        _flutterTts?.setProgressHandler(_ignoreProgress);
      }
      _setState(TTSState.stopped);
      if (!_owns(generation)) return;
      for (final delegate in completed) {
        if (!_owns(generation)) return;
        delegate.onChapterComplete();
      }
      // Completion callbacks may synchronously stop or replace this queue.
      if (_owns(generation)) {
        _nativeStop = _releaseAudioFocus();
        _active = null;
      }
    } catch (error) {
      if (_owns(generation)) _fail(error);
    }
  }

  Future<void> pause() async {
    if (!isPlaying && !_starting) return;
    await _cancel(TTSState.paused);
  }

  Future<void> resume() async {
    if (isPaused) await play();
  }

  Future<void> stop() => _cancel(TTSState.stopped);

  Future<void> _cancel(TTSState state) {
    final wasActive = isPlaying || _starting;
    _generation++;
    if (_httpPlayback case final playback? when !playback.isCompleted) {
      playback.complete(false);
    }
    _speechSession?.close();
    _speechSession = null;
    final utterance = _currentAppleUtterance;
    utterance?.cancelQueue();
    _currentAppleUtterance = null;
    _starting = false;
    if (state == TTSState.stopped) _currentParagraph = 0;
    if (wasActive) {
      final engine = _engine;
      _halt = _nativeStop
          .then<void>((_) async {
            if (engine == TTSEngine.system && _systemTtsAvailable) {
              _flutterTts?.setProgressHandler(_ignoreProgress);
              // Unspoken utterances can be dropped without didCancel. Once a
              // speak has been issued, let it start (or fail) before stopping
              // so its terminal callback can be drained before the next speak.
              await utterance?.startedOrEnded.future;
              await _flutterTts?.stop();
            } else if (engine == TTSEngine.http) {
              await _audioPlayer?.stop();
            }
            // Do not release focus underneath an incoming preview/reader.
            if (_active == null || identical(_active, this)) {
              await _releaseAudioFocus();
            }
          })
          .catchError((Object error) => _reportError(error));
      // A subsequent start waits for both any pending activation and this stop.
      _nativeStop = _halt;
    }
    if (state == TTSState.stopped && identical(_active, this)) _active = null;
    _setState(state);
    return _halt;
  }

  Future<void> _releaseAudioFocus() async {
    try {
      await _audioSession?.setActive(false);
    } catch (error) {
      _reportError(error);
    }
  }

  Future<void> skipToParagraph(int paragraphIndex) async {
    if (paragraphIndex < 0 || paragraphIndex >= _contentList.length) return;
    final wasPlaying = isPlaying;
    await stop();
    _currentParagraph = paragraphIndex;
    if (wasPlaying) await play();
  }

  Future<void> skipToNextParagraph() => skipToParagraph(_currentParagraph + 1);
  Future<void> skipToPreviousParagraph() =>
      skipToParagraph(_currentParagraph - 1);

  Future<List<String>> getLanguages() async {
    try {
      final tts = _flutterTts ??= _sharedSystemTts ??= FlutterTts();
      final languages = await tts.getLanguages;
      return List<String>.from(languages).toSet().toList();
    } catch (_) {
      return [];
    }
  }

  Future<List<String>> getVoices() async {
    try {
      final tts = _flutterTts ??= _sharedSystemTts ??= FlutterTts();
      final voices = await tts.getVoices as List;
      return voices
          .where((voice) => _language == null || voice['locale'] == _language)
          .map((voice) => voice['name'] as String)
          .toSet()
          .toList();
    } catch (_) {
      return [];
    }
  }

  final Map<String, String?> _voiceLocales = {};

  Future<String?> _findVoiceLocale(FlutterTts tts, String name) async {
    if (_voiceLocales.containsKey(name)) return _voiceLocales[name];
    final voices = await tts.getVoices;
    if (voices is List) {
      for (final voice in voices) {
        if (voice is Map &&
            voice['name'] == name &&
            voice['locale'] is String) {
          return _voiceLocales[name] = voice['locale'] as String;
        }
      }
    }
    _voiceLocales[name] = null;
    return null;
  }

  void _setState(TTSState state) {
    if (_state == state) return;
    _state = state;
    _syncKeepAwake();
    for (final delegate in _delegates.toList()) {
      delegate.onTTSStateChanged(state);
    }
  }

  void _fail(Object error) {
    final message = error.toString();
    _playbackError = message;
    final delegates = _delegates.toList();
    unawaited(stop());
    for (final delegate in delegates) {
      if (_delegates.contains(delegate)) delegate.onTTSError(message);
    }
  }

  void _reportError(Object error) {
    AppLogger.instance.debug('[TTSService] $error');
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    clearDelegates();
    await stop();
    await _noisy?.cancel();
    await _interruption?.cancel();
    await _audioPlayer?.dispose();
  }
}
