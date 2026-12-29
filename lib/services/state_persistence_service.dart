import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/logger.dart';

/// Service for persisting and hydrating provider state
///
/// This service provides a centralized way to persist provider state
/// to SharedPreferences and restore it on app startup.
///
/// Usage:
/// ```dart
/// // Save state
/// await StatePersistenceService.instance.saveState('my_provider', myState);
///
/// // Load state
/// final state = await StatePersistenceService.instance.loadState<Map<String, dynamic>>('my_provider');
/// ```
class StatePersistenceService {
  static const String _tag = 'StatePersistenceService';
  static const String _keyPrefix = 'provider_state_';

  // Singleton
  StatePersistenceService._();
  static final StatePersistenceService instance = StatePersistenceService._();

  /// Save state to SharedPreferences
  ///
  /// [key] - Unique identifier for the state (usually provider name)
  /// [state] - State object to persist (must be JSON serializable)
  Future<bool> saveState(String key, dynamic state) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stateKey = _keyPrefix + key;

      String? jsonString;
      if (state is Map || state is List) {
        jsonString = jsonEncode(state);
      } else if (state is String) {
        jsonString = state;
      } else if (state != null) {
        AppLogger.instance.warning(
          '[$_tag] Cannot persist state of type ${state.runtimeType} for key $key',
        );
        return false;
      }

      final result = await SettingsService(
        prefs,
      ).savePreferences({stateKey: jsonString});
      final success = result == SettingsSaveResult.saved;

      if (success) {
        AppLogger.instance.debug(
          '[$_tag] State saved successfully for key: $key',
        );
      } else {
        AppLogger.instance.warning(
          '[$_tag] Failed to save state for key: $key',
        );
      }

      return success;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        'Error saving state for key: $key',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// Load state from SharedPreferences
  ///
  /// [key] - Unique identifier for the state
  /// Returns the persisted state or null if not found
  Future<T?> loadState<T>(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stateKey = _keyPrefix + key;

      final jsonString = prefs.getString(stateKey);
      if (jsonString == null) {
        AppLogger.instance.debug(
          '[$_tag] No persisted state found for key: $key',
        );
        return null;
      }

      // Try to decode as JSON
      try {
        final decoded = jsonDecode(jsonString);
        AppLogger.instance.debug(
          '[$_tag] State loaded successfully for key: $key',
        );
        return decoded as T;
      } catch (e) {
        // If JSON decode fails, return as string if T is String
        if (T == String) {
          return jsonString as T;
        }
        rethrow;
      }
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        'Error loading state for key: $key',
        e,
        stackTrace,
      );
      return null;
    }
  }

  /// Remove persisted state
  ///
  /// [key] - Unique identifier for the state to remove
  Future<bool> removeState(String key) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final stateKey = _keyPrefix + key;

      final success = await prefs.remove(stateKey);

      if (success) {
        AppLogger.instance.debug(
          '[$_tag] State removed successfully for key: $key',
        );
      }

      return success;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        'Error removing state for key: $key',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// Clear all persisted provider states
  Future<bool> clearAllStates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();

      int removedCount = 0;
      for (final key in keys) {
        if (key.startsWith(_keyPrefix)) {
          if (await prefs.remove(key)) {
            removedCount++;
          }
        }
      }

      AppLogger.instance.info('[$_tag] Cleared $removedCount persisted states');

      return true;
    } catch (e, stackTrace) {
      AppLogger.instance.error('Error clearing all states', e, stackTrace);
      return false;
    }
  }

  /// Get all persisted state keys
  Future<List<String>> getAllStateKeys() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = prefs.getKeys();

      return keys
          .where((key) => key.startsWith(_keyPrefix))
          .map((key) => key.substring(_keyPrefix.length))
          .toList();
    } catch (e, stackTrace) {
      AppLogger.instance.error('Error getting state keys', e, stackTrace);
      return [];
    }
  }

  /// Save state with expiration
  ///
  /// [key] - Unique identifier for the state
  /// [state] - State object to persist
  /// [expirationDuration] - Duration after which the state should be considered expired
  Future<bool> saveStateWithExpiration(
    String key,
    dynamic state,
    Duration expirationDuration,
  ) async {
    try {
      final expirationTime = DateTime.now().add(expirationDuration);
      final stateWithMeta = {
        'data': state,
        'expiresAt': expirationTime.millisecondsSinceEpoch,
      };

      return await saveState(key, stateWithMeta);
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        'Error saving state with expiration for key: $key',
        e,
        stackTrace,
      );
      return false;
    }
  }

  /// Load state with expiration check
  ///
  /// Returns null if the state has expired
  Future<T?> loadStateWithExpiration<T>(String key) async {
    try {
      final stateWithMeta = await loadState<Map<String, dynamic>>(key);
      if (stateWithMeta == null) return null;

      final expiresAt = stateWithMeta['expiresAt'] as int?;
      if (expiresAt == null) {
        // No expiration metadata, treat as regular state
        return stateWithMeta['data'] as T?;
      }

      final expirationTime = DateTime.fromMillisecondsSinceEpoch(expiresAt);
      if (DateTime.now().isAfter(expirationTime)) {
        AppLogger.instance.debug(
          '[$_tag] State expired for key: $key, removing',
        );
        await removeState(key);
        return null;
      }

      return stateWithMeta['data'] as T?;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        'Error loading state with expiration for key: $key',
        e,
        stackTrace,
      );
      return null;
    }
  }

  /// Batch save multiple states
  Future<bool> batchSaveStates(Map<String, dynamic> states) async {
    try {
      bool allSuccess = true;
      for (final entry in states.entries) {
        final success = await saveState(entry.key, entry.value);
        if (!success) allSuccess = false;
      }
      return allSuccess;
    } catch (e, stackTrace) {
      AppLogger.instance.error('Error batch saving states', e, stackTrace);
      return false;
    }
  }

  /// Batch load multiple states
  Future<Map<String, dynamic>> batchLoadStates(List<String> keys) async {
    try {
      final states = <String, dynamic>{};
      for (final key in keys) {
        final state = await loadState<dynamic>(key);
        if (state != null) {
          states[key] = state;
        }
      }
      return states;
    } catch (e, stackTrace) {
      AppLogger.instance.error('Error batch loading states', e, stackTrace);
      return {};
    }
  }
}
