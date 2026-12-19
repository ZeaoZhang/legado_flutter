import 'package:flutter/foundation.dart';
import 'dart:io';
import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';
import 'package:legado_ios/apis/download/cache_manager.dart';
import 'package:legado_ios/utils/logger.dart';

/// Download task status
enum DownloadStatus {
  pending,
  downloading,
  completed,
  failed,
  paused,
  cancelled,
}

/// Download task model
class DownloadTask {
  final String id;
  final String url;
  final String fileName;
  final Map<String, String> headers;

  DownloadStatus status;
  int downloadedBytes;
  int totalBytes;
  String? filePath;
  String? error;
  DateTime createdAt;
  DateTime? completedAt;

  DownloadTask({
    required this.id,
    required this.url,
    required this.fileName,
    this.headers = const {},
    this.status = DownloadStatus.pending,
    this.downloadedBytes = 0,
    this.totalBytes = 0,
    this.filePath,
    this.error,
    DateTime? createdAt,
    this.completedAt,
  }) : createdAt = createdAt ?? DateTime.now();

  double get progress => totalBytes > 0 ? downloadedBytes / totalBytes : 0.0;

  Map<String, dynamic> toJson() => {
    'id': id,
    'url': url,
    'fileName': fileName,
    'headers': headers,
    'status': status.name,
    'downloadedBytes': downloadedBytes,
    'totalBytes': totalBytes,
    'filePath': filePath,
    'error': error,
    'createdAt': createdAt.millisecondsSinceEpoch,
    'completedAt': completedAt?.millisecondsSinceEpoch,
  };

  factory DownloadTask.fromJson(Map<String, dynamic> json) => DownloadTask(
    id: json['id'],
    url: json['url'],
    fileName: json['fileName'],
    headers: Map<String, String>.from(json['headers'] ?? {}),
    status: DownloadStatus.values.firstWhere(
      (e) => e.name == json['status'],
      orElse: () => DownloadStatus.pending,
    ),
    downloadedBytes: json['downloadedBytes'] ?? 0,
    totalBytes: json['totalBytes'] ?? 0,
    filePath: json['filePath'],
    error: json['error'],
    createdAt: DateTime.fromMillisecondsSinceEpoch(json['createdAt']),
    completedAt: json['completedAt'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['completedAt'])
        : null,
  );
}

/// Download event
class DownloadEvent {
  final String taskId;
  final DownloadStatus status;
  final double progress;
  final String? error;

  DownloadEvent({
    required this.taskId,
    required this.status,
    required this.progress,
    this.error,
  });
}

/// Download service - equivalent to Android's DownloadService
class DownloadService {
  static DownloadService? _instance;
  final Dio _dio = Dio();
  final Map<String, DownloadTask> _tasks = {};
  final Map<String, CancelToken> _cancelTokens = {};
  late Directory _downloadDir;
  bool _initialized = false;

  // Event stream for download progress
  final List<Function(DownloadEvent)> _listeners = [];

  static DownloadService get instance {
    _instance ??= DownloadService._();
    return _instance!;
  }

  DownloadService._() {
    _setupDio();
  }

  void _setupDio() {
    _dio.options.connectTimeout = const Duration(seconds: 30);
    _dio.options.receiveTimeout = const Duration(seconds: 30);
    _dio.options.followRedirects = true;
    _dio.options.maxRedirects = 5;

    // Add User-Agent header
    _dio.options.headers['User-Agent'] = 'Legado/3.0 (Android)';
  }

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      final documentsDir = await getApplicationDocumentsDirectory();
      _downloadDir = Directory('${documentsDir.path}/downloads');
      if (!await _downloadDir.exists()) {
        await _downloadDir.create(recursive: true);
      }

      await _loadTasks();
      _initialized = true;
      AppLogger.instance.debug(
        '[DownloadService] Initialized at ${_downloadDir.path}',
      );
    } catch (e) {
      AppLogger.instance.error('[DownloadService] Initialize failed: $e');
    }
  }

  void addListener(Function(DownloadEvent) listener) {
    _listeners.add(listener);
  }

  void removeListener(Function(DownloadEvent) listener) {
    _listeners.remove(listener);
  }

  void _notifyListeners(DownloadEvent event) {
    for (final listener in _listeners) {
      try {
        listener(event);
      } catch (e) {
        AppLogger.instance.error('[DownloadService] Listener error: $e');
      }
    }
  }

  String _generateTaskId(String url, String fileName) {
    final content = '$url$fileName';
    final bytes = utf8.encode(content);
    final digest = md5.convert(bytes);
    return digest.toString();
  }

  /// Add a new download task
  Future<String> addTask({
    required String url,
    required String fileName,
    Map<String, String> headers = const {},
    bool startImmediately = true,
  }) async {
    if (!_initialized) await initialize();

    final taskId = _generateTaskId(url, fileName);

    // Check if task already exists
    if (_tasks.containsKey(taskId)) {
      final existingTask = _tasks[taskId]!;
      if (existingTask.status == DownloadStatus.completed) {
        AppLogger.instance.debug(
          '[DownloadService] Task already completed: $taskId',
        );
        return taskId;
      }
      if (existingTask.status == DownloadStatus.downloading) {
        AppLogger.instance.debug(
          '[DownloadService] Task already downloading: $taskId',
        );
        return taskId;
      }
    }

    final task = DownloadTask(
      id: taskId,
      url: url,
      fileName: fileName,
      headers: headers,
    );

    _tasks[taskId] = task;
    await _saveTasks();

    AppLogger.instance.debug(
      '[DownloadService] Added task: $fileName ($taskId)',
    );

    if (startImmediately) {
      await startTask(taskId);
    }

    return taskId;
  }

  /// Start a download task
  Future<bool> startTask(String taskId) async {
    final task = _tasks[taskId];
    if (task == null) {
      AppLogger.instance.debug('[DownloadService] Task not found: $taskId');
      return false;
    }

    if (task.status == DownloadStatus.downloading) {
      AppLogger.instance.debug(
        '[DownloadService] Task already downloading: $taskId',
      );
      return false;
    }

    if (task.status == DownloadStatus.completed) {
      AppLogger.instance.debug(
        '[DownloadService] Task already completed: $taskId',
      );
      return true;
    }

    try {
      task.status = DownloadStatus.downloading;
      task.error = null;
      await _saveTasks();

      _notifyListeners(
        DownloadEvent(
          taskId: taskId,
          status: DownloadStatus.downloading,
          progress: task.progress,
        ),
      );

      final cancelToken = CancelToken();
      _cancelTokens[taskId] = cancelToken;

      final filePath = '${_downloadDir.path}/${task.fileName}';
      task.filePath = filePath;

      await _dio.download(
        task.url,
        filePath,
        options: Options(headers: task.headers),
        cancelToken: cancelToken,
        onReceiveProgress: (received, total) {
          task.downloadedBytes = received;
          task.totalBytes = total;

          _notifyListeners(
            DownloadEvent(
              taskId: taskId,
              status: DownloadStatus.downloading,
              progress: task.progress,
            ),
          );
        },
      );

      // Download completed
      task.status = DownloadStatus.completed;
      task.completedAt = DateTime.now();
      task.downloadedBytes = task.totalBytes;
      _cancelTokens.remove(taskId);

      await _saveTasks();

      _notifyListeners(
        DownloadEvent(
          taskId: taskId,
          status: DownloadStatus.completed,
          progress: 1.0,
        ),
      );

      AppLogger.instance.debug(
        '[DownloadService] Download completed: ${task.fileName}',
      );
      return true;
    } catch (e) {
      AppLogger.instance.error('[DownloadService] Download failed: $e');

      task.status = DownloadStatus.failed;
      task.error = e.toString();
      _cancelTokens.remove(taskId);

      await _saveTasks();

      _notifyListeners(
        DownloadEvent(
          taskId: taskId,
          status: DownloadStatus.failed,
          progress: task.progress,
          error: e.toString(),
        ),
      );

      return false;
    }
  }

  /// Pause a download task
  Future<bool> pauseTask(String taskId) async {
    final task = _tasks[taskId];
    if (task == null || task.status != DownloadStatus.downloading) {
      return false;
    }

    final cancelToken = _cancelTokens[taskId];
    if (cancelToken != null) {
      cancelToken.cancel('Download paused by user');
      _cancelTokens.remove(taskId);
    }

    task.status = DownloadStatus.paused;
    await _saveTasks();

    _notifyListeners(
      DownloadEvent(
        taskId: taskId,
        status: DownloadStatus.paused,
        progress: task.progress,
      ),
    );

    AppLogger.instance.debug('[DownloadService] Task paused: $taskId');
    return true;
  }

  /// Cancel a download task
  Future<bool> cancelTask(String taskId) async {
    final task = _tasks[taskId];
    if (task == null) return false;

    // Cancel ongoing download
    final cancelToken = _cancelTokens[taskId];
    if (cancelToken != null) {
      cancelToken.cancel('Download cancelled by user');
      _cancelTokens.remove(taskId);
    }

    // Delete partial file if exists
    if (task.filePath != null) {
      final file = File(task.filePath!);
      if (await file.exists()) {
        try {
          await file.delete();
        } catch (e) {
          AppLogger.instance.error(
            '[DownloadService] Failed to delete file: $e',
          );
        }
      }
    }

    task.status = DownloadStatus.cancelled;
    await _saveTasks();

    _notifyListeners(
      DownloadEvent(
        taskId: taskId,
        status: DownloadStatus.cancelled,
        progress: task.progress,
      ),
    );

    AppLogger.instance.debug('[DownloadService] Task cancelled: $taskId');
    return true;
  }

  /// Remove a download task
  Future<bool> removeTask(String taskId) async {
    await cancelTask(taskId);
    _tasks.remove(taskId);
    await _saveTasks();
    AppLogger.instance.debug('[DownloadService] Task removed: $taskId');
    return true;
  }

  /// Get task by ID
  DownloadTask? getTask(String taskId) {
    return _tasks[taskId];
  }

  /// Get all tasks
  List<DownloadTask> getAllTasks() {
    return _tasks.values.toList();
  }

  /// Get tasks by status
  List<DownloadTask> getTasksByStatus(DownloadStatus status) {
    return _tasks.values.where((task) => task.status == status).toList();
  }

  /// Retry failed tasks
  Future<void> retryFailedTasks() async {
    final failedTasks = getTasksByStatus(DownloadStatus.failed);
    for (final task in failedTasks) {
      await startTask(task.id);
    }
  }

  /// Clear completed tasks
  Future<void> clearCompletedTasks() async {
    final completedTaskIds = _tasks.entries
        .where((entry) => entry.value.status == DownloadStatus.completed)
        .map((entry) => entry.key)
        .toList();

    for (final taskId in completedTaskIds) {
      _tasks.remove(taskId);
    }

    await _saveTasks();
    AppLogger.instance.debug(
      '[DownloadService] Cleared ${completedTaskIds.length} completed tasks',
    );
  }

  /// Save tasks to persistent storage
  Future<void> _saveTasks() async {
    try {
      final tasksJson = _tasks.map(
        (key, value) => MapEntry(key, value.toJson()),
      );
      await CacheManager.put('download_tasks', jsonEncode(tasksJson));
    } catch (e) {
      AppLogger.instance.error('[DownloadService] Failed to save tasks: $e');
    }
  }

  /// Load tasks from persistent storage
  Future<void> _loadTasks() async {
    try {
      final tasksJsonStr = await CacheManager.get('download_tasks');
      if (tasksJsonStr != null) {
        final tasksJson = jsonDecode(tasksJsonStr) as Map<String, dynamic>;
        _tasks.clear();

        for (final entry in tasksJson.entries) {
          try {
            final task = DownloadTask.fromJson(entry.value);
            _tasks[entry.key] = task;
          } catch (e) {
            AppLogger.instance.error(
              '[DownloadService] Failed to parse task: $e',
            );
          }
        }

        AppLogger.instance.debug(
          '[DownloadService] Loaded ${_tasks.length} tasks',
        );
      }
    } catch (e) {
      AppLogger.instance.error('[DownloadService] Failed to load tasks: $e');
    }
  }

  /// Get download directory
  Directory get downloadDirectory => _downloadDir;

  /// Check if task exists and is completed
  bool isTaskCompleted(String taskId) {
    final task = _tasks[taskId];
    return task != null && task.status == DownloadStatus.completed;
  }

  /// Get file path for completed task
  String? getTaskFilePath(String taskId) {
    final task = _tasks[taskId];
    if (task != null && task.status == DownloadStatus.completed) {
      return task.filePath;
    }
    return null;
  }

  /// Check if service is initialized
  bool get isInitialized => _initialized;

  /// Dispose service
  Future<void> dispose() async {
    // Cancel all active downloads
    for (final cancelToken in _cancelTokens.values) {
      cancelToken.cancel('Service disposing');
    }
    _cancelTokens.clear();

    // Save current state
    await _saveTasks();

    _listeners.clear();
    AppLogger.instance.debug('[DownloadService] Disposed');
  }

  @visibleForTesting
  void setHttpClientAdapter(HttpClientAdapter adapter) {
    _dio.httpClientAdapter = adapter;
  }

  @visibleForTesting
  Future<void> resetForTesting() async {
    for (final cancelToken in _cancelTokens.values) {
      cancelToken.cancel('Reset for testing');
    }
    _cancelTokens.clear();
    _tasks.clear();
    _listeners.clear();
    await CacheManager.delete('download_tasks');
    if (_initialized) {
      try {
        if (await _downloadDir.exists()) {
          await _downloadDir.delete(recursive: true);
        }
      } catch (_) {
        // ignore test cleanup errors
      }
    }
    _initialized = false;
  }
}
