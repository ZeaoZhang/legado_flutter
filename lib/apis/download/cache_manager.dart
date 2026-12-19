import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:crypto/crypto.dart';
import 'package:legado_ios/utils/logger.dart';

/// Memory LRU Cache implementation
class LruCache<K, V> {
  final int maxSize;
  final Map<K, V> _cache = <K, V>{};
  final Map<K, int> _accessOrder = <K, int>{};
  int _accessCounter = 0;

  LruCache(this.maxSize);

  V? get(K key) {
    if (_cache.containsKey(key)) {
      _accessOrder[key] = ++_accessCounter;
      return _cache[key];
    }
    return null;
  }

  void put(K key, V value) {
    if (_cache.length >= maxSize && !_cache.containsKey(key)) {
      _evictLeastRecentlyUsed();
    }

    _cache[key] = value;
    _accessOrder[key] = ++_accessCounter;
  }

  void remove(K key) {
    _cache.remove(key);
    _accessOrder.remove(key);
  }

  void clear() {
    _cache.clear();
    _accessOrder.clear();
  }

  Map<K, V> snapshot() {
    return Map.from(_cache);
  }

  int get size => _cache.length;

  void _evictLeastRecentlyUsed() {
    if (_accessOrder.isEmpty) return;

    K? lruKey;
    int minAccess = _accessCounter + 1;

    for (final entry in _accessOrder.entries) {
      if (entry.value < minAccess) {
        minAccess = entry.value;
        lruKey = entry.key;
      }
    }

    if (lruKey != null) {
      remove(lruKey);
    }
  }
}

/// Cache data model
class CacheData {
  final String key;
  final String value;
  final int deadline; // 0 means never expire

  CacheData({required this.key, required this.value, required this.deadline});

  Map<String, dynamic> toJson() => {
    'key': key,
    'value': value,
    'deadline': deadline,
  };

  factory CacheData.fromJson(Map<String, dynamic> json) => CacheData(
    key: json['key'],
    value: json['value'],
    deadline: json['deadline'],
  );

  bool get isExpired =>
      deadline > 0 && deadline < DateTime.now().millisecondsSinceEpoch;
}

/// File-based cache for large data
class FileCache {
  static FileCache? _instance;
  late Directory _cacheDir;
  bool _initialized = false;

  static FileCache get instance {
    _instance ??= FileCache._();
    return _instance!;
  }

  FileCache._();

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final tempDir = await getTemporaryDirectory();
      _cacheDir = Directory('${tempDir.path}/legado_cache');
      if (!await _cacheDir.exists()) {
        await _cacheDir.create(recursive: true);
      }
      _initialized = true;
      AppLogger.instance.debug('[FileCache] Initialized at ${_cacheDir.path}');
    } catch (e) {
      AppLogger.instance.error('[FileCache] Initialize failed: $e');
    }
  }

  String _keyToFileName(String key) {
    final bytes = utf8.encode(key);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  Future<void> put(String key, Uint8List data, int saveTime) async {
    if (!_initialized) await initialize();

    try {
      final fileName = _keyToFileName(key);
      final file = File('${_cacheDir.path}/$fileName');

      final cacheData = {
        'data': base64.encode(data),
        'deadline': saveTime == 0
            ? 0
            : DateTime.now().millisecondsSinceEpoch + saveTime * 1000,
      };

      await file.writeAsString(jsonEncode(cacheData));
      AppLogger.instance.debug('[FileCache] Cached file for key: $key');
    } catch (e) {
      AppLogger.instance.error('[FileCache] Failed to cache file: $e');
    }
  }

  Future<void> putString(String key, String value, int saveTime) async {
    final data = Uint8List.fromList(utf8.encode(value));
    await put(key, data, saveTime);
  }

  Future<Uint8List?> get(String key) async {
    if (!_initialized) await initialize();

    try {
      final fileName = _keyToFileName(key);
      final file = File('${_cacheDir.path}/$fileName');

      if (!await file.exists()) return null;

      final content = await file.readAsString();
      final cacheData = jsonDecode(content) as Map<String, dynamic>;

      final deadline = cacheData['deadline'] as int;
      if (deadline > 0 && deadline < DateTime.now().millisecondsSinceEpoch) {
        await file.delete();
        return null;
      }

      final dataStr = cacheData['data'] as String;
      return base64.decode(dataStr);
    } catch (e) {
      AppLogger.instance.error('[FileCache] Failed to get file: $e');
      return null;
    }
  }

  Future<String?> getString(String key) async {
    final data = await get(key);
    if (data == null) return null;
    return utf8.decode(data);
  }

  Future<void> remove(String key) async {
    if (!_initialized) await initialize();

    try {
      final fileName = _keyToFileName(key);
      final file = File('${_cacheDir.path}/$fileName');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (e) {
      AppLogger.instance.error('[FileCache] Failed to remove file: $e');
    }
  }

  Future<void> clear() async {
    if (!_initialized) await initialize();

    try {
      if (await _cacheDir.exists()) {
        await _cacheDir.delete(recursive: true);
        await _cacheDir.create(recursive: true);
      }
    } catch (e) {
      AppLogger.instance.error('[FileCache] Failed to clear cache: $e');
    }
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    _initialized = false;
  }
}

/// Memory cache manager - equivalent to Android's LruCache for memory management
class AppCacheManager {
  static final _queryTTFMap = LruCache<String, Map<String, dynamic>>(4);

  static void putQueryTTF(String key, Map<String, dynamic> queryTTF) {
    _queryTTFMap.put(key, queryTTF);
  }

  static Map<String, dynamic>? getQueryTTF(String key) {
    return _queryTTFMap.get(key);
  }

  static void clearSourceVariables() {
    final snapshot = CacheManager._memoryCache.snapshot();
    for (final key in snapshot.keys) {
      if (key.startsWith('v_') ||
          key.startsWith('userInfo_') ||
          key.startsWith('loginHeader_') ||
          key.startsWith('sourceVariable_')) {
        CacheManager._memoryCache.remove(key);
      }
    }
  }
}

/// Main cache manager - equivalent to Android's CacheManager
class CacheManager {
  static CacheManager? _instance;
  static SharedPreferences? _prefs;

  // Memory LRU cache with 50MB limit (estimated by string length)
  static final _memoryCache = LruCache<String, dynamic>(1024 * 1024 * 50);

  static CacheManager get instance {
    _instance ??= CacheManager._();
    return _instance!;
  }

  CacheManager._();

  static Future<void> initialize() async {
    _prefs = await SharedPreferences.getInstance();
    await FileCache.instance.initialize();
    AppLogger.instance.debug('[CacheManager] Initialized');
  }

  /// Save data to cache with optional expiration time (in seconds)
  static Future<void> put(String key, dynamic value, [int saveTime = 0]) async {
    final deadline = saveTime == 0
        ? 0
        : DateTime.now().millisecondsSinceEpoch + saveTime * 1000;

    try {
      if (value is Uint8List) {
        await FileCache.instance.put(key, value, saveTime);
      } else {
        final cacheData = CacheData(
          key: key,
          value: value.toString(),
          deadline: deadline,
        );

        // Store in memory
        putMemory(key, value);

        // Store in persistent storage
        await _prefs?.setString('cache_$key', jsonEncode(cacheData.toJson()));
        AppLogger.instance.debug('[CacheManager] Cached data for key: $key');
      }
    } catch (e) {
      AppLogger.instance.error('[CacheManager] Failed to cache: $e');
    }
  }

  static void putMemory(String key, dynamic value) {
    _memoryCache.put(key, value);
  }

  static dynamic getFromMemory(String key) {
    return _memoryCache.get(key);
  }

  static void deleteMemory(String key) {
    _memoryCache.remove(key);
  }

  static Future<String?> get(String key) async {
    // Check memory cache first
    final memoryValue = getFromMemory(key);
    if (memoryValue is String) {
      return memoryValue;
    }

    // Check persistent storage
    try {
      final cacheDataStr = _prefs?.getString('cache_$key');
      if (cacheDataStr != null) {
        final cacheData = CacheData.fromJson(jsonDecode(cacheDataStr));

        // Check if expired
        if (cacheData.isExpired) {
          await delete(key);
          return null;
        }

        // Cache in memory for faster future access
        putMemory(key, cacheData.value);
        return cacheData.value;
      }
    } catch (e) {
      AppLogger.instance.error('[CacheManager] Failed to get from cache: $e');
    }

    return null;
  }

  static Future<int?> getInt(String key) async {
    final value = await get(key);
    return value != null ? int.tryParse(value) : null;
  }

  static Future<double?> getDouble(String key) async {
    final value = await get(key);
    return value != null ? double.tryParse(value) : null;
  }

  static Future<bool?> getBool(String key) async {
    final value = await get(key);
    if (value == null) return null;
    return value.toLowerCase() == 'true';
  }

  static Future<Uint8List?> getByteArray(String key) async {
    return await FileCache.instance.get(key);
  }

  static Future<void> putFile(
    String key,
    String value, [
    int saveTime = 0,
  ]) async {
    await FileCache.instance.putString(key, value, saveTime);
  }

  static Future<String?> getFile(String key) async {
    return await FileCache.instance.getString(key);
  }

  static Future<void> delete(String key) async {
    try {
      await _prefs?.remove('cache_$key');
      deleteMemory(key);
      await FileCache.instance.remove(key);
      AppLogger.instance.debug('[CacheManager] Deleted cache for key: $key');
    } catch (e) {
      AppLogger.instance.error('[CacheManager] Failed to delete cache: $e');
    }
  }

  static Future<void> clearAll() async {
    try {
      final keys =
          _prefs?.getKeys().where((key) => key.startsWith('cache_')).toList() ??
          [];
      for (final key in keys) {
        await _prefs?.remove(key);
      }
      _memoryCache.clear();
      await FileCache.instance.clear();
      AppLogger.instance.debug('[CacheManager] Cleared all cache');
    } catch (e) {
      AppLogger.instance.error('[CacheManager] Failed to clear cache: $e');
    }
  }
}
