import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:legado_ios/services/tts/http_speech_session.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:synchronized/synchronized.dart';

class TTSConfigProvider extends ChangeNotifier {
  static const String _keyTTSEngine = 'tts_engine';
  static const String _keySpeechRate = 'tts_speech_rate';
  static const String _keyVolume = 'tts_volume';
  static const String _keyPitch = 'tts_pitch';
  static const String _keyLanguage = 'tts_language';
  static const String _keyVoice = 'tts_voice';
  static const String _keySelectedHttpTTS = 'tts_selected_http_tts';
  static const String _keyAutoPlayNext = 'tts_auto_play_next';
  static const String _keyWakeLock = 'tts_wake_lock';

  final DatabaseService _databaseService;
  final TTSService _ttsService;
  SharedPreferences? _prefs;
  bool _disposed = false;
  final _writes = Lock();
  String? _saveError;
  String? get saveError => _saveError;
  int _previewRevision = 0;
  _PreviewErrorDelegate? _previewDelegate;

  // Configuration properties
  TTSEngine _engine = TTSEngine.system;
  double _speechRate = 1.0;
  double _volume = 1.0;
  double _pitch = 1.0;
  String? _language;
  String? _voice;
  HttpTTS? _selectedHttpTTS;
  bool _autoPlayNext = true;
  bool _wakeLock = false;

  // Available options
  List<String> _availableLanguages = [];
  List<String> _availableVoices = [];
  List<HttpTTS> _httpTTSList = [];

  TTSConfigProvider({DatabaseService? databaseService, TTSService? ttsService})
    : _databaseService = databaseService ?? DatabaseService(),
      _ttsService = ttsService ?? TTSService();

  // Getters
  TTSEngine get engine => _engine;
  double get speechRate => _speechRate;
  double get volume => _volume;
  double get pitch => _pitch;
  String? get language => _language;
  String? get voice => _voice;
  HttpTTS? get selectedHttpTTS => _selectedHttpTTS;
  bool get autoPlayNext => _autoPlayNext;
  bool get wakeLock => _wakeLock;

  List<String> get availableLanguages => List.unmodifiable(_availableLanguages);
  List<String> get availableVoices => List.unmodifiable(_availableVoices);
  List<HttpTTS> get httpTTSList => List.unmodifiable(_httpTTSList);

  // Initialize provider
  Future<void> initialize() async {
    await loadPlaybackSettings();
    await _loadHttpTTSList();
    await _loadAvailableOptions();
  }

  /// Load the same persisted settings for preview and for chapter playback,
  /// without creating an audio player or querying system voices.
  Future<void> loadPlaybackSettings({bool defaultAutoPlayNext = true}) async {
    _prefs = await SharedPreferences.getInstance();
    await _loadConfiguration(defaultAutoPlayNext);
    if (_disposed) return;
    await _applyConfiguration();
  }

  /// Refresh only quick controls after returning from the full voice screen.
  /// Do not query available voices, replace an engine, or start audio.
  Future<void> refreshReadingTuning({
    required bool Function() stillIdle,
  }) async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    if (_disposed || !stillIdle()) return;
    _engine = _configuredEngine(prefs);
    _speechRate = (prefs.getDouble(_keySpeechRate) ?? 1)
        .clamp(.1, 3)
        .toDouble();
    _volume = (prefs.getDouble(_keyVolume) ?? 1).clamp(0, 1);
    _pitch = (prefs.getDouble(_keyPitch) ?? 1).clamp(.5, 2).toDouble();
    await _ttsService.setSpeechRate(_speechRate);
    await _ttsService.setVolume(_volume);
    await _ttsService.setPitch(_pitch);
  }

  TTSEngine _configuredEngine(SharedPreferences prefs) =>
      prefs.getInt(_keyTTSEngine) == TTSEngine.http.index &&
          prefs.getInt(_keySelectedHttpTTS) != null
      ? TTSEngine.http
      : TTSEngine.system;

  Future<void> _loadConfiguration(bool defaultAutoPlayNext) async {
    if (_prefs == null) return;

    // Load engine
    _engine = _configuredEngine(_prefs!);

    // Load speech settings
    _speechRate = (_prefs!.getDouble(_keySpeechRate) ?? 1.0).clamp(.1, 3);
    _volume = (_prefs!.getDouble(_keyVolume) ?? 1.0).clamp(0, 1);
    _pitch = (_prefs!.getDouble(_keyPitch) ?? 1.0).clamp(.5, 2);

    // Load voice settings
    _language = _prefs!.getString(_keyLanguage);
    _voice = _prefs!.getString(_keyVoice);

    // Load HTTP TTS selection
    final httpTTSId = _prefs!.getInt(_keySelectedHttpTTS);
    _selectedHttpTTS = _engine == TTSEngine.http && httpTTSId != null
        ? await _databaseService.getHttpTTSById(httpTTSId)
        : _httpTTSList
              .where((voice) => voice.canPlay && voice.id == httpTTSId)
              .firstOrNull;
    if (_engine == TTSEngine.http && _selectedHttpTTS?.canPlay != true) {
      // Never send a chapter to a different server when the selected voice
      // was removed, disabled, or not included in a restored backup.
      _engine = TTSEngine.system;
      _selectedHttpTTS = null;
    }

    if (_engine == TTSEngine.system && _httpTTSList.isNotEmpty) {
      _normalizeSelectedHttpTTS();
    }

    // Load other settings
    _autoPlayNext = _prefs!.getBool(_keyAutoPlayNext) ?? defaultAutoPlayNext;
    _wakeLock = _prefs!.getBool(_keyWakeLock) ?? false;
  }

  Future<void> _loadAvailableOptions() async {
    _availableLanguages = await _ttsService.getLanguages();
    _availableVoices = await _ttsService.getVoices();
  }

  Future<void> _loadHttpTTSList() async {
    _httpTTSList = await _databaseService.getAllHttpTTS();
    final preferredId = _prefs?.getInt(_keySelectedHttpTTS);
    if (preferredId != null && _selectedHttpTTS == null) {
      for (final engine in _httpTTSList) {
        if (engine.id == preferredId) {
          _selectedHttpTTS = engine;
          break;
        }
      }
    }
    _normalizeSelectedHttpTTS();
  }

  Future<void> _applyConfiguration() async {
    await _ttsService.setSpeechRate(_speechRate);
    await _ttsService.setVolume(_volume);
    await _ttsService.setPitch(_pitch);

    _ttsService.setKeepAwake(_wakeLock);
    await _ttsService.setLanguage(_language);
    await _ttsService.setVoice(_voice);
    await _ttsService.setEngine(
      _engine,
      httpTts: _engine == TTSEngine.http ? _selectedHttpTTS : null,
    );
  }

  Future<void> _save(
    Map<String, Object?> values,
    FutureOr<void> Function() apply,
  ) => _writes.synchronized(() async {
    final prefs = _prefs ??= await SharedPreferences.getInstance();
    final result = await SettingsService(prefs).savePreferences(values);
    if (_disposed) return;
    if (result == SettingsSaveResult.saved) {
      _saveError = null;
      await apply();
    } else {
      _saveError = '朗读设置未保存，请重试';
    }
    if (!_disposed) notifyListeners();
  });

  Future<void> setEngine(TTSEngine engine) async {
    final selected = _selectedHttpTTS;
    if (engine == TTSEngine.http && selected?.canPlay != true) return;
    await _save(
      {
        _keyTTSEngine: engine.index,
        if (engine == TTSEngine.http) _keySelectedHttpTTS: selected!.id,
      },
      () async {
        _engine = engine;
        await _ttsService.setEngine(
          engine,
          httpTts: engine == TTSEngine.http ? selected : null,
        );
      },
    );
  }

  Future<void> setSpeechRate(double rate) {
    final speed = rate.clamp(.1, 3.0);
    return _save({_keySpeechRate: speed}, () async {
      _speechRate = speed;
      await _ttsService.setSpeechRate(speed);
    });
  }

  Future<void> setVolume(double volume) {
    final next = volume.clamp(0.0, 1.0);
    return _save({_keyVolume: next}, () async {
      _volume = next;
      await _ttsService.setVolume(next);
    });
  }

  Future<void> setPitch(double pitch) {
    final next = pitch.clamp(.5, 2.0);
    return _save({_keyPitch: next}, () async {
      _pitch = next;
      await _ttsService.setPitch(next);
    });
  }

  Future<void> setLanguage(String? language) =>
      _save({_keyLanguage: language, _keyVoice: null}, () async {
        _language = language;
        _voice = null;
        await _ttsService.setLanguage(language);
        await _ttsService.setVoice(null);
        _availableVoices = await _ttsService.getVoices();
      });

  Future<void> setVoice(String? voice) => _save({_keyVoice: voice}, () async {
    _voice = voice;
    await _ttsService.setVoice(voice);
  });

  Future<void> setSelectedHttpTTS(HttpTTS? httpTTS) async {
    if (httpTTS != null && !httpTTS.canPlay) return;
    await _save(
      {
        _keySelectedHttpTTS: httpTTS?.id,
        if (httpTTS == null) _keyTTSEngine: TTSEngine.system.index,
      },
      () async {
        _selectedHttpTTS = httpTTS;
        if (_engine == TTSEngine.http) {
          if (httpTTS == null) _engine = TTSEngine.system;
          await _ttsService.setEngine(_engine, httpTts: httpTTS);
        }
      },
    );
  }

  Future<void> setAutoPlayNext(bool autoPlay) =>
      _save({_keyAutoPlayNext: autoPlay}, () {
        _autoPlayNext = autoPlay;
      });

  Future<void> setWakeLock(bool wakeLock) =>
      _save({_keyWakeLock: wakeLock}, () {
        _wakeLock = wakeLock;
        _ttsService.setKeepAwake(wakeLock);
      });

  // HTTP TTS management
  Future<void> addHttpTTS(HttpTTS httpTTS) async {
    await _databaseService.insertHttpTTS(httpTTS);
    await refreshHttpTTSList();
  }

  Future<void> updateHttpTTS(HttpTTS httpTTS) async {
    await _databaseService.updateHttpTTS(httpTTS);
    await refreshHttpTTSList();
  }

  Future<void> deleteHttpTTS(int httpTTSId) async {
    await _databaseService.deleteHttpTTS(httpTTSId);
    await refreshHttpTTSList();
  }

  // Import/Export methods
  Future<void> importHttpTTSList(List<HttpTTS> httpTTSList) async {
    for (final httpTTS in httpTTSList) {
      await _databaseService.insertOrUpdateHttpTTS(httpTTS);
    }
    await refreshHttpTTSList();
  }

  String exportHttpTTSList() {
    return HttpTTS.listToJsonArray(_httpTTSList);
  }

  Future<void> importHttpTTSFromJson(String json) async {
    try {
      final httpTTSList = HttpTTS.fromJsonArray(json);
      await importHttpTTSList(httpTTSList);
    } catch (e) {
      throw Exception('Failed to import HTTP TTS: $e');
    }
  }

  // Reset methods
  Future<void> resetToDefaults() async {
    await stopPreview();
    await _save(
      {
        for (final key in [
          _keyTTSEngine,
          _keySpeechRate,
          _keyVolume,
          _keyPitch,
          _keyLanguage,
          _keyVoice,
          _keySelectedHttpTTS,
          _keyAutoPlayNext,
          _keyWakeLock,
        ])
          key: null,
      },
      () async {
        await _loadConfiguration(true);
        await _applyConfiguration();
        await _loadAvailableOptions();
      },
    );
  }

  // Test TTS with sample text
  Future<void> testTTS({
    String? testText,
    ValueChanged<String>? onError,
  }) async {
    if (_disposed) return;
    final stop = stopPreview();
    final revision = _previewRevision;
    bool isCurrent() => !_disposed && revision == _previewRevision;

    try {
      await stop;
      if (!isCurrent()) return;
      await loadPlaybackSettings();
      if (!isCurrent()) return;
      final text = testText ?? '这是朗读试听。风从窗前吹过，翻开了新的一页。';
      await _ttsService.setContent([text]);
      if (!isCurrent()) return;
      if (onError != null) {
        final delegate = _PreviewErrorDelegate(
          (error) {
            if (!isCurrent()) return;
            _removePreviewDelegate();
            onError(error);
          },
          () {
            if (isCurrent()) _removePreviewDelegate();
          },
        );
        _previewDelegate = delegate;
        _ttsService.addDelegate(delegate);
      }
      await _ttsService.play();
      final error = _ttsService.playbackError;
      if (onError == null && isCurrent() && error != null) {
        throw StateError(error);
      }
    } catch (error) {
      if (!isCurrent()) return;
      if (onError == null) rethrow;
      onError(error.toString());
    }
  }

  Future<void> stopPreview() {
    _previewRevision++;
    _removePreviewDelegate();
    return _ttsService.stop();
  }

  void _removePreviewDelegate() {
    if (_previewDelegate case final delegate?) {
      _ttsService.removeDelegate(delegate);
      _previewDelegate = null;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _removePreviewDelegate();
    unawaited(_ttsService.dispose());
    super.dispose();
  }

  // Refresh available options
  Future<void> refreshAvailableOptions() async {
    await _loadAvailableOptions();
    notifyListeners();
  }

  // Refresh HTTP TTS list
  Future<void> refreshHttpTTSList() async {
    final previous = _selectedHttpTTS;
    await _loadHttpTTSList();
    if (_disposed) return;
    if (_engine == TTSEngine.http) {
      if (_selectedHttpTTS?.id != previous?.id || _selectedHttpTTS == null) {
        // A deleted or disabled service must not redirect an active preview.
        await _ttsService.setEngine(TTSEngine.system);
        _engine = TTSEngine.system;
        await _save({
          _keyTTSEngine: _engine.index,
          _keySelectedHttpTTS: null,
        }, () {});
      } else {
        await _ttsService.setEngine(_engine, httpTts: _selectedHttpTTS);
      }
    }
    if (!_disposed) notifyListeners();
  }

  void _normalizeSelectedHttpTTS() {
    final available = _httpTTSList.where((voice) => voice.canPlay);
    _selectedHttpTTS =
        available
            .where((voice) => voice.id == _selectedHttpTTS?.id)
            .firstOrNull ??
        available.firstOrNull;
  }
}

class _PreviewErrorDelegate implements TTSServiceDelegate {
  _PreviewErrorDelegate(this.onTTSErrorCallback, this.onComplete);

  final ValueChanged<String> onTTSErrorCallback;
  final VoidCallback onComplete;

  @override
  void onTTSError(String error) => onTTSErrorCallback(error);

  @override
  void onChapterComplete() => onComplete();

  @override
  void onTTSProgress(int currentParagraph, int totalParagraphs) {}

  @override
  void onTTSStateChanged(TTSState state) {}

  @override
  void onTTSWordProgress(int start, int end) {}
}
