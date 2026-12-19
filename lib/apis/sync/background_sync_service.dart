import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_progress.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';

/// Background sync service for WebDAV
class BackgroundSyncService {
  static const String _syncEnabledKey = 'background_sync_enabled';
  static const String _syncIntervalKey = 'sync_interval_minutes';
  static const String _lastSyncTimeKey = 'last_sync_time';
  static const String _syncBookProgressKey = 'sync_book_progress';
  static const String _autoBackupKey = 'auto_backup_enabled';

  static const int _defaultSyncInterval = 30; // minutes

  final WebDavService _webDavService;
  final DatabaseService _databaseService;
  Timer? _syncTimer;
  bool _isSyncing = false;

  static final BackgroundSyncService _instance =
      BackgroundSyncService._internal();

  factory BackgroundSyncService() => _instance;

  BackgroundSyncService._internal()
    : _webDavService = WebDavService(),
      _databaseService = DatabaseService();

  /// Initialize background sync service
  Future<void> init() async {
    await _webDavService.init();
    await _startPeriodicSync();
  }

  /// Start periodic sync
  Future<void> _startPeriodicSync() async {
    final prefs = await SharedPreferences.getInstance();
    final isEnabled = prefs.getBool(_syncEnabledKey) ?? false;
    final intervalMinutes =
        prefs.getInt(_syncIntervalKey) ?? _defaultSyncInterval;

    if (isEnabled && _webDavService.isConfigured) {
      _syncTimer?.cancel();
      _syncTimer = Timer.periodic(
        Duration(minutes: intervalMinutes),
        (timer) => _performSync(),
      );

      logInfo('Background sync started with interval: ${intervalMinutes}m');
    }
  }

  /// Stop periodic sync
  void stopPeriodicSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    logInfo('Background sync stopped');
  }

  /// Enable/disable background sync
  Future<void> setSyncEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_syncEnabledKey, enabled);

    if (enabled) {
      await _startPeriodicSync();
    } else {
      stopPeriodicSync();
    }
  }

  /// Set sync interval
  Future<void> setSyncInterval(int minutes) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_syncIntervalKey, minutes);

    final isEnabled = prefs.getBool(_syncEnabledKey) ?? false;
    if (isEnabled) {
      await _startPeriodicSync();
    }
  }

  /// Enable/disable book progress sync
  Future<void> setSyncBookProgress(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_syncBookProgressKey, enabled);
  }

  /// Enable/disable auto backup
  Future<void> setAutoBackup(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_autoBackupKey, enabled);
  }

  /// Check if sync is enabled
  Future<bool> get isSyncEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_syncEnabledKey) ?? false;
  }

  /// Check if book progress sync is enabled
  Future<bool> get isSyncBookProgressEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_syncBookProgressKey) ?? true;
  }

  /// Check if auto backup is enabled
  Future<bool> get isAutoBackupEnabled async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_autoBackupKey) ?? false;
  }

  /// Get last sync time
  Future<DateTime?> get lastSyncTime async {
    final prefs = await SharedPreferences.getInstance();
    final timestamp = prefs.getInt(_lastSyncTimeKey);
    return timestamp != null
        ? DateTime.fromMillisecondsSinceEpoch(timestamp)
        : null;
  }

  /// Perform manual sync
  Future<SyncResult> performManualSync() async {
    return await _performSync(isManual: true);
  }

  /// Perform sync (internal)
  Future<SyncResult> _performSync({bool isManual = false}) async {
    if (_isSyncing) {
      return SyncResult(
        success: false,
        error: 'Sync already in progress',
        progressCount: 0,
        backupCreated: false,
      );
    }

    if (!_webDavService.isConfigured) {
      return SyncResult(
        success: false,
        error: 'WebDAV not configured',
        progressCount: 0,
        backupCreated: false,
      );
    }

    _isSyncing = true;
    final result = SyncResult(
      success: true,
      progressCount: 0,
      backupCreated: false,
    );

    try {
      logInfo('Starting sync (manual: $isManual)');

      // Sync book progress
      if (await isSyncBookProgressEnabled) {
        final progressCount = await _syncBookProgress();
        result.progressCount = progressCount;
      }

      // Auto backup
      if (await isAutoBackupEnabled) {
        await _createAutoBackup();
        result.backupCreated = true;
      }

      // Update last sync time
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(
        _lastSyncTimeKey,
        DateTime.now().millisecondsSinceEpoch,
      );

      logInfo('Sync completed successfully');
    } catch (e, stackTrace) {
      result.success = false;
      result.error = e.toString();
      logError('Sync failed: $e', e, stackTrace);
    } finally {
      _isSyncing = false;
    }

    return result;
  }

  /// Sync book progress
  Future<int> _syncBookProgress() async {
    int syncCount = 0;

    try {
      // Download all progress from WebDAV
      final remoteProgressList = await _webDavService.downloadAllBookProgress();
      final remoteProgressMap = <String, BookProgress>{};

      for (final progress in remoteProgressList) {
        // Skip progress entries with empty name or author
        if (progress.name.isEmpty || progress.author.isEmpty) {
          logDebug('Skipping progress with empty name/author');
          continue;
        }
        final key = '${progress.name}_${progress.author}';
        remoteProgressMap[key] = progress;
      }

      // Get all local books
      final books = await _databaseService.getAllBooks();

      // Validate database result
      if (books.isEmpty) {
        logDebug('No local books found to sync');
        return 0;
      }

      for (final book in books) {
        // Skip books with empty name or author
        if (book.name.isEmpty || book.author.isEmpty) {
          logDebug('Skipping book with empty name/author: ${book.bookUrl}');
          continue;
        }

        final key = '${book.name}_${book.author}';
        final remoteProgress = remoteProgressMap[key];

        if (remoteProgress != null) {
          // Compare and update if remote is newer
          if (remoteProgress.durChapterTime > book.durChapterTime) {
            final updatedBook = book.copyWith(
              durChapterIndex: remoteProgress.durChapterIndex,
              durChapterPos: remoteProgress.durChapterPos,
              durChapterTitle: remoteProgress.durChapterTitle,
              durChapterTime: remoteProgress.durChapterTime,
              syncTime: DateTime.now().millisecondsSinceEpoch,
            );

            await _databaseService.updateBook(updatedBook);
            syncCount++;
            logDebug('Updated book progress: ${book.name}');
          }
        }

        // Upload local progress if it's newer or doesn't exist remotely
        if (remoteProgress == null ||
            book.durChapterTime > remoteProgress.durChapterTime) {
          await _webDavService.uploadBookProgress(BookProgress.fromBook(book));
          logDebug('Uploaded book progress: ${book.name}');
        }
      }
    } catch (e) {
      logError('Failed to sync book progress: $e');
      rethrow;
    }

    return syncCount;
  }

  /// Create auto backup
  Future<void> _createAutoBackup() async {
    try {
      // Upload backup to WebDAV (backup creation is handled by WebDavService)
      await _webDavService.backup();

      logInfo('Auto backup created and uploaded successfully');
    } catch (e) {
      logError('Failed to create auto backup: $e');
      rethrow;
    }
  }

  /// Upload book progress for specific book
  Future<void> uploadBookProgress(Book book) async {
    if (!_webDavService.isConfigured) return;
    if (!(await isSyncBookProgressEnabled)) return;

    // Validate book has required fields
    if (book.name.isEmpty || book.author.isEmpty) {
      logDebug(
        'Cannot upload progress for book with empty name/author: ${book.bookUrl}',
      );
      return;
    }

    try {
      await _webDavService.uploadBookProgress(BookProgress.fromBook(book));
      logDebug('Book progress uploaded: ${book.name}');
    } catch (e) {
      logError('Failed to upload book progress: $e');
    }
  }

  /// Get sync status
  SyncStatus get syncStatus {
    return SyncStatus(
      isConfigured: _webDavService.isConfigured,
      isSyncing: _isSyncing,
      hasTimer: _syncTimer?.isActive == true,
    );
  }

  /// Dispose resources
  void dispose() {
    _syncTimer?.cancel();
    _syncTimer = null;
  }
}

/// Sync result
class SyncResult {
  bool success;
  String? error;
  int progressCount;
  bool backupCreated;

  SyncResult({
    required this.success,
    this.error,
    required this.progressCount,
    required this.backupCreated,
  });

  @override
  String toString() {
    return 'SyncResult(success: $success, error: $error, progressCount: $progressCount, backupCreated: $backupCreated)';
  }
}

/// Sync status
class SyncStatus {
  final bool isConfigured;
  final bool isSyncing;
  final bool hasTimer;

  const SyncStatus({
    required this.isConfigured,
    required this.isSyncing,
    required this.hasTimer,
  });

  @override
  String toString() {
    return 'SyncStatus(configured: $isConfigured, syncing: $isSyncing, timer: $hasTimer)';
  }
}
