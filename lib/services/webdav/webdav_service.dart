import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:webdav_client/webdav_client.dart' as webdav;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:path_provider/path_provider.dart';
import 'package:archive/archive_io.dart';
import 'package:meta/meta.dart';

import 'package:legado_ios/models/webdav_config.dart';
import 'package:legado_ios/models/book_progress.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/services/webdav/webdav_exceptions.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';

/// WebDAV service for cloud synchronization
///
/// Provides a wrapper around the webdav_client package with:
/// - Connection management and authentication
/// - File upload/download operations
/// - Directory operations
/// - File existence checking
/// - Proper error handling
class WebDavService {
  static const String _configUrlKey = 'webdav_url';
  static const String _configUsernameKey = 'webdav_username';
  static const String _configPasswordKey = 'webdav_password';
  static const String _configDirectoryKey = 'webdav_directory';
  static const _keychain = MethodChannel('legado/webdav_keychain');
  static const _hasAccount = 'webdav_keychain_saved';
  bool get _useKeychain =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  static WebDavService? _instance;

  webdav.Client? _client;
  WebDavConfig? _config;
  late SharedPreferences _prefs;
  bool _initialized = false;
  bool _hasSavedAccount = false;
  bool get hasSavedAccount => _hasSavedAccount;
  final Future<void> Function(webdav.Client) _ping;
  Future<void>? _initializing;

  /// Private constructor for singleton pattern
  WebDavService._internal() : _ping = _pingClient;

  static Future<void> _pingClient(webdav.Client client) => client.ping();

  @visibleForTesting
  WebDavService.testing({Future<void> Function(webdav.Client)? ping})
    : _ping = ping ?? _pingClient;

  /// Factory constructor returns singleton instance
  factory WebDavService() {
    _instance ??= WebDavService._internal();
    return _instance!;
  }

  /// Check if WebDAV is configured
  bool get isConfigured => _config != null && _client != null;

  /// Get current configuration
  WebDavConfig? get config => _config;

  /// Concurrent startup callers share one migration. Never use a Keychain
  /// record left over from a previous installation without a local marker.
  Future<void> init() => _initializing ??= _initialize().whenComplete(() {
    _initializing = null;
  });

  Future<void> _initialize() async {
    if (_initialized) return;
    if (!SyncRunGate.tryAcquire()) return;
    WebDavConfig? saved;
    try {
      _prefs = await SharedPreferences.getInstance();
      final slot = _activeSlot;
      if (_useKeychain && slot != null) {
        _hasSavedAccount = true;
        final value = await _keychain.invokeMethod<String>('read$slot');
        if (value == null) return;
        saved = WebDavConfig.fromJson(
          jsonDecode(value) as Map<String, dynamic>,
        );
      } else {
        final url = _prefs.getString(_configUrlKey);
        final user = _prefs.getString(_configUsernameKey);
        final pass = _prefs.getString(_configPasswordKey);
        if (url == null || user == null || pass == null) {
          _initialized = true;
          return;
        }
        _hasSavedAccount = true;
        saved = WebDavConfig(
          url: url,
          username: user,
          password: pass,
          directory: _prefs.getString(_configDirectoryKey),
        );
        if (_useKeychain) await _saveConfiguration(saved);
      }
      await _activate(saved, save: false);
      _initialized = true;
    } catch (_) {
      // Locked device, failed readback or offline server: retry on next init.
      AppLogger.instance.warning('WebDAV 配置暂不可用，已保留原配置');
    } finally {
      SyncRunGate.release();
    }
  }

  /// Probe with a separate client: never replace or erase an active account.
  static Future<bool> probe(WebDavConfig config) async {
    await WebDavService._internal()._activate(config, save: false);
    return true;
  }

  /// Configure WebDAV connection
  ///
  /// Parameters:
  /// - [config]: WebDAV configuration with URL, credentials, and optional directory
  /// - [save]: Whether to persist the configuration (default: true)
  ///
  /// Throws [WebDavConfigException] if configuration is invalid
  Future<void> configure(WebDavConfig config, {bool save = true}) async {
    if (!SyncRunGate.tryAcquire()) {
      throw WebDavConfigException('同步或配置更新中，请稍后重试');
    }
    try {
      await _activate(config, save: save);
    } finally {
      SyncRunGate.release();
    }
  }

  Future<void> _deleteUnusedSlot(String slot) async {
    try {
      await _keychain.invokeMethod<void>('delete$slot');
    } on Exception {
      AppLogger.instance.warning('未使用的 WebDAV 凭据清理失败');
    }
  }

  // A pending connection must not be observable by any active reader.
  Future<void> _activate(WebDavConfig config, {required bool save}) async {
    try {
      // Validate URL
      final uri = Uri.parse(config.url);
      if (!['https', 'http'].contains(uri.scheme) ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty) {
        throw WebDavConfigException('无效的 WebDAV 地址');
      }

      // Create WebDAV client
      final candidate = webdav.newClient(
        config.url,
        user: config.username,
        password: config.password,
        debug: false,
      );

      candidate.setHeaders({'accept-charset': 'utf-8'});
      candidate.setConnectTimeout(30000);
      candidate.setSendTimeout(60000);
      candidate.setReceiveTimeout(60000);
      try {
        await _ping(candidate);
      } catch (_) {
        throw WebDavConnectionException('Failed to connect to WebDAV server');
      }

      // Create base directory if specified
      if (save && config.directory != null && config.directory!.isNotEmpty) {
        await candidate.mkdirAll(config.directory!);
      }

      // Save configuration if requested
      if (save) {
        _prefs = await SharedPreferences.getInstance();
        await _saveConfiguration(config);
        _hasSavedAccount = true;
        _initialized = true;
      }

      _client = candidate;
      _config = config;
      AppLogger.instance.info('WebDAV configured successfully');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavConfigException('无法保存或验证 WebDAV 配置');
    }
  }

  /// Test WebDAV connection
  ///
  /// Returns true if connection is successful, false otherwise
  Future<bool> testConnection() async {
    if (_client == null) {
      return false;
    }

    try {
      // Try to ping the server by listing root directory
      await _client!.ping();
      return true;
    } catch (e) {
      AppLogger.instance.error('WebDAV connection test failed: $e');
      return false;
    }
  }

  /// Upload data to WebDAV (for compatibility with sync services)
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  /// - [data]: Data to upload as Uint8List
  ///
  /// Throws [WebDavOperationException] if upload fails
  Future<void> upload(String remotePath, Uint8List data) async {
    _ensureConfigured();
    final client = _client!;

    try {
      final fullPath = _getFullPath(remotePath);

      // webdav_client creates parent directories as part of the write.
      await client.write(fullPath, data);

      AppLogger.instance.info('Data uploaded successfully: $remotePath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to upload data: $e');
    }
  }

  /// A preceding 404 is not a lock. Only a failed PUT precondition means
  /// another client won the race; never retry transport failures unconditionally.
  Future<bool> createIfAbsent(
    String remotePath,
    List<int> data, {
    bool Function()? isCancelled,
  }) => _create(remotePath, Stream.value(data), data.length, () {
    if (isCancelled?.call() ?? false) throw WebDavOperationException('同步已取消');
  });

  Future<bool> createFileIfAbsent(
    File file,
    String remotePath, {
    required void Function() checkCancelled,
  }) async {
    final length = await file.length();
    return _create(remotePath, file.openRead(), length, checkCancelled);
  }

  Future<bool> _create(
    String remotePath,
    Stream<List<int>> body,
    int length,
    void Function() checkCancelled,
  ) async {
    _ensureConfigured();
    final client = _client!;
    final path = _getFullPath(remotePath);
    checkCancelled();
    try {
      final parent = path.substring(0, path.lastIndexOf('/') + 1);
      if (parent != '/') await client.mkdirAll(parent);
      checkCancelled();
      // Use the authenticated client's request-local headers, never its shared defaults.
      final response = await client.c.req<void>(
        client,
        'PUT',
        path,
        data: body,
        optionsHandler: (options) {
          options.headers![HttpHeaders.ifNoneMatchHeader] = '*';
          options.headers![HttpHeaders.contentLengthHeader] = length;
          options.headers![HttpHeaders.contentTypeHeader] =
              'application/octet-stream';
        },
      );
      if (response.statusCode == HttpStatus.preconditionFailed) return false;
      if (response.statusCode == HttpStatus.created) return true;
      throw WebDavOperationException('无法确认远程文件已安全创建（${response.statusCode}）');
    } on DioException {
      throw WebDavOperationException('创建远程文件失败，已中止同步');
    }
  }

  /// Download data from WebDAV (for compatibility with sync services)
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Returns downloaded data as Uint8List
  /// Throws [WebDavOperationException] if download fails
  Future<Uint8List> download(String remotePath) async {
    _ensureConfigured();
    final client = _client!;

    try {
      final fullPath = _getFullPath(remotePath);

      final bytes = await client.read(fullPath);

      AppLogger.instance.info('Data downloaded successfully: $remotePath');
      return Uint8List.fromList(bytes);
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to download data: $e');
    }
  }

  /// Check if file exists (alias for fileExists, for compatibility)
  Future<bool> exists(String remotePath) async {
    return await fileExists(remotePath);
  }

  /// List files in a directory (alias for listDirectory, for compatibility)
  Future<List<String>> listFiles(String remotePath) async {
    final fileInfos = await listDirectory(remotePath);
    return fileInfos.map((f) => f.name).toList();
  }

  /// Delete file or directory (alias for deleteFile, for compatibility)
  Future<void> delete(String remotePath) async {
    return await deleteFile(remotePath);
  }

  /// Upload file to WebDAV server
  ///
  /// Parameters:
  /// - [localFile]: Local file to upload
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  /// - [onProgress]: Optional callback for upload progress (bytes sent, total bytes)
  ///
  /// Throws [WebDavOperationException] if upload fails
  Future<void> uploadFile(
    File localFile,
    String remotePath, {
    void Function(int sent, int total)? onProgress,
  }) async {
    _ensureConfigured();
    final client = _client!;
    final fullPath = _getFullPath(remotePath);

    try {
      if (!await localFile.exists()) {
        throw WebDavOperationException(
          'Local file does not exist: ${localFile.path}',
        );
      }

      await client.writeFromFile(
        localFile.path,
        fullPath,
        onProgress: onProgress,
      );

      AppLogger.instance.info('File uploaded successfully: $remotePath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to upload file: $e');
    }
  }

  /// Download file from WebDAV server
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  /// - [localFile]: Local file to save downloaded content
  /// - [onProgress]: Optional callback for download progress (bytes received, total bytes)
  ///
  /// Throws [WebDavOperationException] if download fails
  Future<void> downloadFile(
    String remotePath,
    File localFile, {
    void Function(int received, int total)? onProgress,
  }) async {
    _ensureConfigured();
    final client = _client!;

    try {
      final fullPath = _getFullPath(remotePath);

      // Download file
      if (onProgress != null) {
        onProgress(0, 0);
      }

      final bytes = await client.read(fullPath);

      if (onProgress != null) {
        onProgress(bytes.length, bytes.length);
      }

      // Ensure local directory exists
      final localDir = localFile.parent;
      if (!await localDir.exists()) {
        await localDir.create(recursive: true);
      }

      // Write to local file
      await localFile.writeAsBytes(bytes);

      AppLogger.instance.info('File downloaded successfully: $remotePath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to download file: $e');
    }
  }

  /// List files and directories at the specified path
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Returns list of file information
  /// Throws [WebDavOperationException] if listing fails
  Future<List<WebDavFileInfo>> listDirectory(String remotePath) async {
    _ensureConfigured();

    try {
      final fullPath = _getFullPath(remotePath);

      final files = await _client!.readDir(fullPath);

      return files
          .map(
            (file) => WebDavFileInfo(
              name: file.name ?? '',
              path: file.path ?? '',
              isDirectory: file.isDir ?? false,
              size: file.size ?? 0,
              modifiedTime: file.mTime,
              contentType: file.mimeType,
            ),
          )
          .toList();
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to list directory: $e');
    }
  }

  /// Check if file exists on WebDAV server
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Only an explicit 404 proves absence. A directory listing may omit a
  /// resource (including failed propstats), so probe the exact file at depth 0.
  Future<bool> fileExists(String remotePath) async {
    _ensureConfigured();

    try {
      final client = _client!;
      await client.c.wdPropfind(
        client,
        _getFullPath(remotePath),
        false,
        '<propfind xmlns="DAV:"><prop><resourcetype/></prop></propfind>',
      );
      return true;
    } on DioException catch (error) {
      if (error.response?.statusCode == HttpStatus.notFound) return false;
      throw WebDavOperationException('无法确认远程文件是否存在，已中止同步');
    }
  }

  /// Delete file from WebDAV server
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Throws [WebDavOperationException] if deletion fails
  Future<void> deleteFile(String remotePath) async {
    _ensureConfigured();

    try {
      final fullPath = _getFullPath(remotePath);

      await _client!.remove(fullPath);

      AppLogger.instance.info('File deleted successfully: $remotePath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to delete file: $e');
    }
  }

  /// Create directory on WebDAV server
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Throws [WebDavOperationException] if creation fails
  Future<void> createDirectory(String remotePath) async {
    _ensureConfigured();

    try {
      final fullPath = _getFullPath(remotePath);

      await _client!.mkdir(fullPath);

      AppLogger.instance.info('Directory created successfully: $remotePath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to create directory: $e');
    }
  }

  /// Get file metadata from WebDAV server
  ///
  /// Parameters:
  /// - [remotePath]: Remote path on WebDAV server (relative to base directory)
  ///
  /// Returns file information
  /// Throws [WebDavOperationException] if operation fails
  Future<WebDavFileInfo?> getFileInfo(String remotePath) async {
    _ensureConfigured();

    try {
      final fullPath = _getFullPath(remotePath);
      final parentPath = fullPath.substring(0, fullPath.lastIndexOf('/'));
      final fileName = fullPath.substring(fullPath.lastIndexOf('/') + 1);

      final files = await _client!.readDir(parentPath);
      final file = files.firstWhere(
        (f) => f.name == fileName,
        orElse: () =>
            throw WebDavOperationException('File not found: $remotePath'),
      );

      return WebDavFileInfo(
        name: file.name ?? '',
        path: file.path ?? '',
        isDirectory: file.isDir ?? false,
        size: file.size ?? 0,
        modifiedTime: file.mTime,
        contentType: file.mimeType,
      );
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to get file info: $e');
    }
  }

  /// Clear WebDAV configuration
  Future<void> clearConfiguration() async {
    if (!SyncRunGate.tryAcquire()) {
      throw WebDavConfigException('同步或配置更新中，请稍后重试');
    }
    try {
      _prefs = await SharedPreferences.getInstance();
      final active = _activeSlot ?? '';
      // Clear the marker and legacy fields together. If the Keychain is
      // locked, restore the old marker while the active entry still exists.
      final cleared = await SettingsService(_prefs).savePreferences(
        {
          for (final key in [
            _configUrlKey,
            _configUsernameKey,
            _configPasswordKey,
            _configDirectoryKey,
            _hasAccount,
          ])
            if (_prefs.containsKey(key)) key: null,
        },
        commit: _useKeychain
            ? () async {
                await _keychain.invokeMethod<void>(
                  active.isEmpty ? 'deleteAlternate' : 'delete',
                );
                await _keychain.invokeMethod<void>('delete$active');
              }
            : null,
      );
      if (cleared != SettingsSaveResult.saved) {
        throw WebDavConfigException('未能清除 WebDAV 登录信息，请重试');
      }
      _client = null;
      _config = null;
      _hasSavedAccount = false;
      _initialized = true;

      AppLogger.instance.info('WebDAV configuration cleared');
    } finally {
      SyncRunGate.release();
    }
  }

  /// Download all book progress from WebDAV
  ///
  /// Returns list of all book progress records
  /// Throws [WebDavOperationException] if operation fails
  Future<List<BookProgress>> downloadAllBookProgress() async {
    _ensureConfigured();

    try {
      const progressDir = 'bookProgress';
      final progressFiles = await listDirectory(progressDir);
      final progressList = <BookProgress>[];

      for (final file in progressFiles) {
        if (!file.isDirectory && file.name.endsWith('.json')) {
          try {
            final bytes = await download('$progressDir/${file.name}');
            final decoded = jsonDecode(utf8.decode(bytes));

            // Validate JSON is a Map before casting
            if (decoded is! Map<String, dynamic>) {
              AppLogger.instance.warning(
                'Progress file ${file.name} contains invalid format (expected Map, got ${decoded.runtimeType})',
              );
              continue;
            }

            progressList.add(BookProgress.fromJson(decoded));
          } catch (e) {
            AppLogger.instance.error(
              'Failed to parse progress file ${file.name}: $e',
            );
          }
        }
      }

      AppLogger.instance.info(
        'Downloaded ${progressList.length} book progress records',
      );
      return progressList;
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to download book progress: $e');
    }
  }

  /// Upload book progress to WebDAV
  ///
  /// Parameters:
  /// - [progress]: Book progress to upload
  ///
  /// Throws [WebDavOperationException] if operation fails
  Future<void> uploadBookProgress(BookProgress progress) async {
    _ensureConfigured();

    try {
      const progressDir = 'bookProgress';
      final fileName = '${progress.name}_${progress.author}.json';
      final filePath = '$progressDir/$fileName';

      // Ensure progress directory exists
      try {
        await createDirectory(progressDir);
      } catch (e) {
        // Directory might already exist
      }

      // Upload progress as JSON
      final json = progress.toJson();
      final jsonString = jsonEncode(json);
      final bytes = utf8.encode(jsonString);

      await upload(filePath, Uint8List.fromList(bytes));

      AppLogger.instance.info('Uploaded book progress: $fileName');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to upload book progress: $e');
    }
  }

  /// Create a full backup of application data
  ///
  /// Creates a zip file containing:
  /// - Database file (legado.db)
  /// - SharedPreferences settings (settings.json)
  /// - Book sources (book_sources.json)
  /// - Replace rules (replace_rules.json)
  ///
  /// Throws [WebDavOperationException] if operation fails
  Future<void> backup() async {
    _ensureConfigured();

    try {
      const backupDir = 'backup';
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final backupFileName = 'backup_$timestamp.zip';
      final backupPath = '$backupDir/$backupFileName';

      // Ensure backup directory exists
      try {
        await createDirectory(backupDir);
      } catch (e) {
        // Directory might already exist, ignore
      }

      // Create backup zip file
      final backupFile = await _createBackupFile(backupFileName);

      try {
        await uploadFile(backupFile, backupPath);
      } finally {
        if (await backupFile.exists()) await backupFile.delete();
      }

      AppLogger.instance.info('Backup created and uploaded: $backupPath');
    } catch (e) {
      if (e is WebDavException) {
        rethrow;
      }
      throw WebDavOperationException('Failed to create backup: $e');
    }
  }

  /// Create local backup file
  ///
  /// Creates a zip archive containing all app data
  Future<File> _createBackupFile(String backupFileName) async {
    final tempDir = await getTemporaryDirectory();
    final backupContentDir = await tempDir.createTemp('backup_content_');

    try {
      // 1. Export database
      final databaseService = DatabaseService();
      await databaseService.writeSnapshot('${backupContentDir.path}/legado.db');

      // 2. Export shared preferences
      final prefs = await SharedPreferences.getInstance();
      final prefsMap = <String, dynamic>{};
      for (final key in prefs.getKeys()) {
        if (key.startsWith('webdav_') ||
            RegExp(
              r'password|cookie|token|secret|api[_-]?key|login',
              caseSensitive: false,
            ).hasMatch(key)) {
          continue;
        }
        prefsMap[key] = prefs.get(key);
      }
      await File(
        '${backupContentDir.path}/settings.json',
      ).writeAsString(jsonEncode(prefsMap));
      AppLogger.instance.debug('Settings exported');

      // 3. Export book sources
      final bookSourceRepo = BookSourceRepository(
        databaseService: databaseService,
      );
      final bookSources = await bookSourceRepo.getAllBookSources();
      await File(
        '${backupContentDir.path}/book_sources.json',
      ).writeAsString(jsonEncode(bookSources.map((e) => e.toJson()).toList()));
      AppLogger.instance.debug('Book sources exported: ${bookSources.length}');

      // 4. Export replace rules
      final replaceRuleRepo = ReplaceRuleRepository.instance;
      final replaceRules = await replaceRuleRepo.getAllRules();
      await File(
        '${backupContentDir.path}/replace_rules.json',
      ).writeAsString(jsonEncode(replaceRules.map((e) => e.toJson()).toList()));
      AppLogger.instance.debug(
        'Replace rules exported: ${replaceRules.length}',
      );

      // 5. Create zip archive
      final backupZipPath = '${tempDir.path}/$backupFileName';
      final encoder = ZipFileEncoder();
      encoder.zipDirectory(backupContentDir, filename: backupZipPath);
      AppLogger.instance.debug('Backup archive created: $backupZipPath');

      // Clean up temp content dir
      await backupContentDir.delete(recursive: true);

      return File(backupZipPath);
    } catch (e) {
      // Clean up on error
      if (await backupContentDir.exists()) {
        await backupContentDir.delete(recursive: true);
      }
      throw WebDavOperationException('Failed to create backup file: $e');
    }
  }

  /// Private helper methods

  void _ensureConfigured() {
    if (!isConfigured) {
      throw WebDavConfigException('WebDAV is not configured');
    }
  }

  String _getFullPath(String relativePath) {
    String path = relativePath;

    // Remove leading slash if present
    if (path.startsWith('/')) {
      path = path.substring(1);
    }

    // Add base directory if configured
    if (_config?.directory != null && _config!.directory!.isNotEmpty) {
      String baseDir = _config!.directory!;
      if (!baseDir.endsWith('/')) {
        baseDir = '$baseDir/';
      }
      if (baseDir.startsWith('/')) {
        baseDir = baseDir.substring(1);
      }
      path = '$baseDir$path';
    }

    // Ensure path starts with /
    if (!path.startsWith('/')) {
      path = '/$path';
    }

    return path;
  }

  // A legacy true marker selects the original entry. An absent marker must
  // never resurrect Keychain data left by a previous installation.
  String? get _activeSlot => switch (_prefs.get(_hasAccount)) {
    true || 'primary' => '',
    'alternate' => 'Alternate',
    _ => null,
  };

  Future<void> _saveConfiguration(WebDavConfig config) async {
    if (_useKeychain) {
      final previous = _activeSlot;
      final candidate = previous == '' ? 'Alternate' : '';
      final value = jsonEncode(config.toJson());
      try {
        await _keychain.invokeMethod<void>('write$candidate', value);
        if (await _keychain.invokeMethod<String>('read$candidate') != value ||
            !await _prefs.setString(
              _hasAccount,
              candidate.isEmpty ? 'primary' : 'alternate',
            )) {
          throw WebDavConfigException('钥匙串写入校验失败');
        }
      } catch (_) {
        // SharedPreferences updates its memory cache before the platform write.
        await _prefs.reload();
        if (_activeSlot != candidate) {
          await _deleteUnusedSlot(candidate);
          rethrow;
        }
      }
      // The pointer is committed: cleanup must not report a failed account switch.
      if (previous != null) await _deleteUnusedSlot(previous);
      for (final key in [
        _configPasswordKey,
        _configUsernameKey,
        _configUrlKey,
        _configDirectoryKey,
      ]) {
        if (!_prefs.containsKey(key)) continue;
        try {
          if (!await _prefs.remove(key)) throw StateError('remove');
        } catch (_) {
          AppLogger.instance.warning('旧版 WebDAV 配置清理失败');
        }
      }
      return;
    }
    final stored = await SettingsService(_prefs).savePreferences({
      _configUrlKey: config.url,
      _configUsernameKey: config.username,
      _configPasswordKey: config.password,
      _configDirectoryKey: config.directory,
    });
    if (stored != SettingsSaveResult.saved) {
      throw WebDavConfigException('无法保存 WebDAV 配置，请重试');
    }
  }
}

/// WebDAV file information
class WebDavFileInfo {
  /// File or directory name
  final String name;

  /// Full path on server
  final String path;

  /// Whether this is a directory
  final bool isDirectory;

  /// File size in bytes
  final int size;

  /// Last modified time
  final DateTime? modifiedTime;

  /// Content type (MIME type)
  final String? contentType;

  const WebDavFileInfo({
    required this.name,
    required this.path,
    required this.isDirectory,
    required this.size,
    this.modifiedTime,
    this.contentType,
  });

  @override
  String toString() {
    return 'WebDavFileInfo(name: $name, path: $path, isDirectory: $isDirectory, size: $size)';
  }
}
