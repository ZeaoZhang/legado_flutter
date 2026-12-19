import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';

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
    _speechRate = (prefs.getDouble(_keySpeechRate) ?? 1)
        .clamp(.1, 3)
        .toDouble();
    _pitch = (prefs.getDouble(_keyPitch) ?? 1).clamp(.5, 2).toDouble();
    await _ttsService.setSpeechRate(_speechRate);
    await _ttsService.setPitch(_pitch);
  }

  Future<void> _loadConfiguration(bool defaultAutoPlayNext) async {
    if (_prefs == null) return;

    // Load engine
    final engineIndex = _prefs!.getInt(_keyTTSEngine) ?? 0;
    _engine =
        TTSEngine.values[engineIndex.clamp(0, TTSEngine.values.length - 1)];

    // Load speech settings
    _speechRate = _prefs!.getDouble(_keySpeechRate) ?? 1.0;
    _volume = _prefs!.getDouble(_keyVolume) ?? 1.0;
    _pitch = _prefs!.getDouble(_keyPitch) ?? 1.0;

    // Load voice settings
    _language = _prefs!.getString(_keyLanguage);
    _voice = _prefs!.getString(_keyVoice);

    // Load HTTP TTS selection
    final httpTTSId = _prefs!.getInt(_keySelectedHttpTTS);
    _selectedHttpTTS = httpTTSId == null || _engine != TTSEngine.http
        ? null
        : await _databaseService.getHttpTTSById(httpTTSId);
    if (_engine == TTSEngine.http && _selectedHttpTTS == null) {
      final engines = await _databaseService.getAllHttpTTS();
      if (engines.isNotEmpty) _selectedHttpTTS = engines.first;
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
    await _ttsService.setEngine(_engine, httpTts: _selectedHttpTTS);
  }

  // Configuration methods
  Future<void> setEngine(TTSEngine engine) async {
    if (_engine != engine) {
      _engine = engine;
      await _prefs?.setInt(_keyTTSEngine, engine.index);
      await _ttsService.setEngine(engine, httpTts: _selectedHttpTTS);
      notifyListeners();
    }
  }

  Future<void> setSpeechRate(double rate) async {
    _prefs ??= await SharedPreferences.getInstance();
    final clampedRate = rate.clamp(0.1, 3.0);
    _speechRate = clampedRate;
    await _prefs!.setDouble(_keySpeechRate, _speechRate);
    await _ttsService.setSpeechRate(_speechRate);
    if (!_disposed) notifyListeners();
  }

  Future<void> setVolume(double volume) async {
    final clampedVolume = volume.clamp(0.0, 1.0);
    if (_volume != clampedVolume) {
      _volume = clampedVolume;
      await _prefs?.setDouble(_keyVolume, _volume);
      await _ttsService.setVolume(_volume);
      notifyListeners();
    }
  }

  Future<void> setPitch(double pitch) async {
    _prefs ??= await SharedPreferences.getInstance();
    final clampedPitch = pitch.clamp(0.5, 2.0);
    _pitch = clampedPitch;
    await _prefs!.setDouble(_keyPitch, _pitch);
    await _ttsService.setPitch(_pitch);
    if (!_disposed) notifyListeners();
  }

  Future<void> setLanguage(String? language) async {
    if (_language != language) {
      _language = language;
      if (language != null) {
        await _prefs?.setString(_keyLanguage, language);
      } else {
        await _prefs?.remove(_keyLanguage);
      }
      await _ttsService.setLanguage(language);
      await setVoice(null);
      _availableVoices = await _ttsService.getVoices();
      notifyListeners();
    }
  }

  Future<void> setVoice(String? voice) async {
    if (_voice != voice) {
      _voice = voice;
      if (voice != null) {
        await _prefs?.setString(_keyVoice, voice);
      } else {
        await _prefs?.remove(_keyVoice);
      }
      await _ttsService.setVoice(voice);
      notifyListeners();
    }
  }

  Future<void> setSelectedHttpTTS(HttpTTS? httpTTS) async {
    if (_selectedHttpTTS != httpTTS) {
      _selectedHttpTTS = httpTTS;
      if (httpTTS != null) {
        await _prefs?.setInt(_keySelectedHttpTTS, httpTTS.id);
      } else {
        await _prefs?.remove(_keySelectedHttpTTS);
      }

      if (_engine == TTSEngine.http) {
        await _ttsService.setEngine(_engine, httpTts: httpTTS);
      }
      notifyListeners();
    }
  }

  Future<void> setAutoPlayNext(bool autoPlay) async {
    if (_autoPlayNext != autoPlay) {
      _autoPlayNext = autoPlay;
      await _prefs?.setBool(_keyAutoPlayNext, autoPlay);
      notifyListeners();
    }
  }

  Future<void> setWakeLock(bool wakeLock) async {
    if (_wakeLock != wakeLock) {
      _wakeLock = wakeLock;
      _ttsService.setKeepAwake(wakeLock);
      await _prefs?.setBool(_keyWakeLock, wakeLock);
      notifyListeners();
    }
  }

  // HTTP TTS management
  Future<void> addHttpTTS(HttpTTS httpTTS) async {
    await _databaseService.insertHttpTTS(httpTTS);
    _httpTTSList = await _databaseService.getAllHttpTTS();
    _normalizeSelectedHttpTTS();
    notifyListeners();
  }

  Future<void> updateHttpTTS(HttpTTS httpTTS) async {
    await _databaseService.updateHttpTTS(httpTTS);
    _httpTTSList = await _databaseService.getAllHttpTTS();
    _normalizeSelectedHttpTTS();

    // Update selected HTTP TTS if it was modified
    if (_selectedHttpTTS?.id == httpTTS.id) {
      _selectedHttpTTS = httpTTS;
      if (_engine == TTSEngine.http) {
        await _ttsService.setEngine(_engine, httpTts: httpTTS);
      }
    }
    notifyListeners();
  }

  Future<void> deleteHttpTTS(int httpTTSId) async {
    await _databaseService.deleteHttpTTS(httpTTSId);
    _httpTTSList = await _databaseService.getAllHttpTTS();

    // Clear selection if the deleted HTTP TTS was selected
    if (_selectedHttpTTS?.id == httpTTSId) {
      await setSelectedHttpTTS(null);
      if (_engine == TTSEngine.http) {
        await setEngine(TTSEngine.system);
      }
    }
    notifyListeners();
  }

  // Import/Export methods
  Future<void> importHttpTTSList(List<HttpTTS> httpTTSList) async {
    for (final httpTTS in httpTTSList) {
      await _databaseService.insertOrUpdateHttpTTS(httpTTS);
    }
    _httpTTSList = await _databaseService.getAllHttpTTS();
    _normalizeSelectedHttpTTS();
    notifyListeners();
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
    ]) {
      await _prefs?.remove(key);
    }

    _engine = TTSEngine.system;
    _speechRate = 1.0;
    _volume = 1.0;
    _pitch = 1.0;
    _language = null;
    _voice = null;
    _selectedHttpTTS = null;
    _autoPlayNext = true;
    _wakeLock = false;

    await _applyConfiguration();
    notifyListeners();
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
      final text =
          testText ?? 'This is a test of text-to-speech functionality.';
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
    await _loadHttpTTSList();
    notifyListeners();
  }

  void _normalizeSelectedHttpTTS() {
    if (_httpTTSList.isEmpty) {
      _selectedHttpTTS = null;
      return;
    }

    if (_selectedHttpTTS == null) {
      _selectedHttpTTS = _httpTTSList.first;
      return;
    }

    for (final tts in _httpTTSList) {
      if (tts.id == _selectedHttpTTS!.id) {
        _selectedHttpTTS = tts;
        return;
      }
    }

    _selectedHttpTTS = _httpTTSList.first;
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
