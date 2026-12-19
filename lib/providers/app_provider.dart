import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/app_state.dart';
import 'package:legado_ios/services/app_lifecycle_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// App-level state management provider
///
/// Manages global application state including:
/// - App lifecycle states
/// - Theme configuration
/// - Locale settings
/// - App-wide preferences
/// - Loading states
///
/// This provider should be the root of the provider tree and
/// is responsible for coordinating app-wide state transitions.
class AppProvider extends ChangeNotifier {
  static const String _tag = 'AppProvider';
  static const String _keyThemeMode = 'app_theme_mode';
  static const String _keyLocale = 'app_locale';
  static const String _keyIsFirstLaunch = 'app_is_first_launch';
  static const String _keyLastLaunchTime = 'app_last_launch_time';

  final AppLifecycleService _lifecycleService;

  // App state
  AppState _appState = AppState.initializing;
  bool _isInitialized = false;
  ThemeMode _themeMode = ThemeMode.system;
  Locale? _locale;
  bool _isFirstLaunch = true;
  DateTime? _lastLaunchTime;

  // Main shell state
  int _currentMainTabIndex = 0;

  // Loading state
  bool _isLoading = false;
  String? _loadingMessage;

  // Error state
  String? _error;

  // Lifecycle subscriptions
  StreamSubscription<AppLifecycleState>? _lifecycleSubscription;

  AppProvider({AppLifecycleService? lifecycleService})
    : _lifecycleService = lifecycleService ?? AppLifecycleService();

  // Getters
  AppState get appState => _appState;
  ThemeMode get themeMode => _themeMode;
  Locale? get locale => _locale;
  bool get isFirstLaunch => _isFirstLaunch;
  DateTime? get lastLaunchTime => _lastLaunchTime;
  bool get isLoading => _isLoading;
  String? get loadingMessage => _loadingMessage;
  String? get error => _error;
  bool get isInitialized => _isInitialized;
  int get currentMainTabIndex => _currentMainTabIndex;

  /// Initialize the app provider
  ///
  /// This should be called once at app startup before the UI is rendered.
  /// It loads persisted state and sets up lifecycle listeners.
  Future<void> initialize() async {
    try {
      _isInitialized = false;
      _setAppState(AppState.initializing);
      _setLoading(true, 'Initializing application...');

      // Load persisted state
      await _loadPersistedState();

      // Register the observer before listening so lifecycle callbacks can
      // actually flow into the provider.
      _lifecycleService.initialize();
      _setupLifecycleListener();
      await _syncKeyboardState(reason: 'startup');

      // Update launch state
      await _updateLaunchState();

      _setAppState(AppState.running);
      _isInitialized = true;
      notifyListeners();
      _clearError();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to initialize app',
        e,
        stackTrace,
      );
      _setError('Failed to initialize: $e');
      _setAppState(AppState.error);
    } finally {
      _setLoading(false);
    }
  }

  /// Load persisted state from SharedPreferences
  Future<void> _loadPersistedState() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      // Load theme mode
      final themeModeIndex = prefs.getInt(_keyThemeMode);
      if (themeModeIndex != null && themeModeIndex < ThemeMode.values.length) {
        _themeMode = ThemeMode.values[themeModeIndex];
      }

      // Load locale
      final localeCode = prefs.getString(_keyLocale);
      if (localeCode != null && localeCode.isNotEmpty) {
        final parts = localeCode.split('_').where((p) => p.isNotEmpty).toList();
        if (parts.isNotEmpty) {
          try {
            _locale = Locale(parts[0], parts.length > 1 ? parts[1] : null);
            AppLogger.instance.debug('[$_tag] Loaded locale: $_locale');
          } catch (e) {
            AppLogger.instance.warning(
              '[$_tag] Invalid locale code "$localeCode", using default',
            );
            _locale = null; // Use system default
          }
        }
      }

      // Load first launch flag
      _isFirstLaunch = prefs.getBool(_keyIsFirstLaunch) ?? true;

      // Load last launch time
      final lastLaunchMillis = prefs.getInt(_keyLastLaunchTime);
      if (lastLaunchMillis != null) {
        _lastLaunchTime = DateTime.fromMillisecondsSinceEpoch(lastLaunchMillis);
      }

      AppLogger.instance.debug(
        '[$_tag] Loaded persisted state - Theme: $_themeMode, Locale: $_locale, FirstLaunch: $_isFirstLaunch',
      );
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to load persisted state',
        e,
        stackTrace,
      );
      // Don't rethrow - use defaults if loading fails
    }
  }

  /// Persist current state to SharedPreferences
  Future<void> _persistState() async {
    try {
      final prefs = await SharedPreferences.getInstance();

      await prefs.setInt(_keyThemeMode, _themeMode.index);

      if (_locale != null) {
        final localeCode = _locale!.countryCode != null
            ? '${_locale!.languageCode}_${_locale!.countryCode}'
            : _locale!.languageCode;
        await prefs.setString(_keyLocale, localeCode);
      }

      await prefs.setBool(_keyIsFirstLaunch, _isFirstLaunch);

      if (_lastLaunchTime != null) {
        await prefs.setInt(
          _keyLastLaunchTime,
          _lastLaunchTime!.millisecondsSinceEpoch,
        );
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to persist state',
        e,
        stackTrace,
      );
    }
  }

  /// Setup lifecycle listener
  void _setupLifecycleListener() {
    _lifecycleSubscription = _lifecycleService.lifecycleStream.listen(
      (state) async {
        AppLogger.instance.debug('[$_tag] Lifecycle state changed: $state');

        switch (state) {
          case AppLifecycleState.resumed:
            await _handleAppResumed();
            break;
          case AppLifecycleState.paused:
            await _handleAppPaused();
            break;
          case AppLifecycleState.inactive:
            await _handleAppInactive();
            break;
          case AppLifecycleState.detached:
          case AppLifecycleState.hidden:
            await _handleAppTerminating();
            break;
        }
      },
      onError: (error, stackTrace) {
        AppLogger.instance.error(
          '[$_tag] Lifecycle listener error',
          error,
          stackTrace,
        );
      },
    );
  }

  /// Handle app resumed
  Future<void> _handleAppResumed() async {
    await _syncKeyboardState(reason: 'resumed');
    if (_appState == AppState.background || _appState == AppState.inactive) {
      _setAppState(AppState.running);
    }
  }

  /// Handle app paused
  Future<void> _handleAppPaused() async {
    _setAppState(AppState.background);
    await _persistState();
  }

  /// Handle app inactive
  Future<void> _handleAppInactive() async {
    _setAppState(AppState.inactive);
  }

  /// Handle app terminating
  Future<void> _handleAppTerminating() async {
    _setAppState(AppState.terminating);
    await _persistState();
  }

  /// Update launch state
  Future<void> _updateLaunchState() async {
    try {
      final now = DateTime.now();
      _lastLaunchTime = now;

      if (_isFirstLaunch) {
        AppLogger.instance.info('[$_tag] First app launch detected');
        _isFirstLaunch = false;
      }

      await _persistState();
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to update launch state',
        e,
        stackTrace,
      );
    }
  }

  /// Set theme mode
  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;

    _themeMode = mode;
    await _persistState();
    notifyListeners();

    AppLogger.instance.debug('[$_tag] Theme mode changed to: $mode');
  }

  /// Toggle between light and dark theme
  Future<void> toggleTheme() async {
    final newMode = _themeMode == ThemeMode.light
        ? ThemeMode.dark
        : ThemeMode.light;
    await setThemeMode(newMode);
  }

  /// Set locale
  Future<void> setLocale(Locale locale) async {
    if (_locale == locale) return;

    _locale = locale;
    await _persistState();
    notifyListeners();

    AppLogger.instance.debug('[$_tag] Locale changed to: $locale');
  }

  /// Clear locale (use system default)
  Future<void> clearLocale() async {
    _locale = null;
    await _persistState();
    notifyListeners();

    AppLogger.instance.debug('[$_tag] Locale cleared, using system default');
  }

  /// Set the selected tab in the main shell.
  void setCurrentMainTabIndex(int index) {
    if (index < 0 || index > 3 || _currentMainTabIndex == index) return;
    _currentMainTabIndex = index;
    notifyListeners();
  }

  /// Reset first launch flag (for testing)
  Future<void> resetFirstLaunch() async {
    _isFirstLaunch = true;
    await _persistState();
    notifyListeners();
  }

  /// Reset all app state to defaults
  Future<void> resetToDefaults() async {
    try {
      _setLoading(true, 'Resetting to defaults...');

      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_keyThemeMode);
      await prefs.remove(_keyLocale);
      await prefs.remove(_keyIsFirstLaunch);

      _themeMode = ThemeMode.system;
      _locale = null;
      _isFirstLaunch = true;

      _clearError();
      notifyListeners();

      AppLogger.instance.info('[$_tag] App state reset to defaults');
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[$_tag] Failed to reset app state',
        e,
        stackTrace,
      );
      _setError('Failed to reset: $e');
    } finally {
      _setLoading(false);
    }
  }

  // Private helper methods
  void _setAppState(AppState state) {
    if (_appState == state) return;
    _appState = state;
    notifyListeners();
  }

  void _setLoading(bool loading, [String? message]) {
    _isLoading = loading;
    _loadingMessage = message;
    if (!loading) {
      _loadingMessage = null;
    }
    notifyListeners();
  }

  void _setError(String error) {
    _error = error;
    notifyListeners();
  }

  void _clearError() {
    _error = null;
  }

  /// Clear error state
  void clearError() {
    _clearError();
    notifyListeners();
  }

  Future<void> _syncKeyboardState({required String reason}) async {
    try {
      await HardwareKeyboard.instance.syncKeyboardState();
      AppLogger.instance.debug('[$_tag] Keyboard state synchronized ($reason)');
    } catch (e, stackTrace) {
      AppLogger.instance.warning(
        '[$_tag] Failed to synchronize keyboard state ($reason): $e',
      );
      AppLogger.instance.debug(
        '[$_tag] Keyboard sync stack trace: $stackTrace',
      );
    }
  }

  @override
  void dispose() {
    _lifecycleSubscription?.cancel();
    _lifecycleService.dispose();
    super.dispose();
  }
}
