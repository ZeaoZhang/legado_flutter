import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:isolate';
import 'package:flutter/services.dart';
import 'package:legado_ios/apis/download/download_manager.dart';
import 'package:legado_ios/utils/logger.dart';

/// Background task types
enum BackgroundTaskType { downloadFile, cacheChapters, cleanup }

/// Background task data
class BackgroundTaskData {
  final BackgroundTaskType type;
  final Map<String, dynamic> data;
  final SendPort? sendPort;

  BackgroundTaskData({required this.type, required this.data, this.sendPort});

  Map<String, dynamic> toJson() => {'type': type.name, 'data': data};

  factory BackgroundTaskData.fromJson(Map<String, dynamic> json) =>
      BackgroundTaskData(
        type: BackgroundTaskType.values.firstWhere(
          (e) => e.name == json['type'],
        ),
        data: Map<String, dynamic>.from(json['data']),
      );
}

/// Background task result
class BackgroundTaskResult {
  final String taskId;
  final bool success;
  final String? error;
  final Map<String, dynamic>? data;

  BackgroundTaskResult({
    required this.taskId,
    required this.success,
    this.error,
    this.data,
  });

  Map<String, dynamic> toJson() => {
    'taskId': taskId,
    'success': success,
    'error': error,
    'data': data,
  };

  factory BackgroundTaskResult.fromJson(Map<String, dynamic> json) =>
      BackgroundTaskResult(
        taskId: json['taskId'],
        success: json['success'],
        error: json['error'],
        data: json['data'] != null
            ? Map<String, dynamic>.from(json['data'])
            : null,
      );
}

/// Background download service.
///
/// Not wired into UI; iOS method channel handlers are intentionally absent.
/// This service is a platform-agnostic scaffold for future native background
/// download integration and is not intended for direct use in the current
/// release.
class BackgroundDownloadService {
  static BackgroundDownloadService? _instance;

  final Map<String, Isolate> _activeIsolates = {};
  final Map<String, StreamSubscription> _isolateListeners = {};
  final Map<String, Completer<BackgroundTaskResult>> _taskCompleters = {};

  // Platform channel for background tasks
  static const MethodChannel _channel = MethodChannel(
    'legado_ios/background_downloads',
  );

  // Task completion callbacks
  final Map<String, Function(BackgroundTaskResult)> _callbacks = {};

  static BackgroundDownloadService get instance {
    _instance ??= BackgroundDownloadService._();
    return _instance!;
  }

  BackgroundDownloadService._() {
    _setupMethodCallHandler();
  }

  void _setupMethodCallHandler() {
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'onTaskCompleted':
          final taskId = call.arguments['taskId'] as String;
          final result = BackgroundTaskResult.fromJson(
            call.arguments['result'],
          );
          _handleTaskCompleted(taskId, result);
          break;
        case 'onTaskProgress':
          final taskId = call.arguments['taskId'] as String;
          final progress = call.arguments['progress'] as double;
          _handleTaskProgress(taskId, progress);
          break;
        default:
          AppLogger.instance.debug(
            '[BackgroundDownloadService] Unknown method: ${call.method}',
          );
      }
    });
  }

  void _handleTaskCompleted(String taskId, BackgroundTaskResult result) {
    final completer = _taskCompleters.remove(taskId);
    completer?.complete(result);

    final callback = _callbacks.remove(taskId);
    callback?.call(result);

    AppLogger.instance.debug(
      '[BackgroundDownloadService] Task completed: $taskId (${result.success ? 'success' : 'failed'})',
    );
  }

  void _handleTaskProgress(String taskId, double progress) {
    // Handle progress updates if needed
    AppLogger.instance.debug(
      '[BackgroundDownloadService] Task progress: $taskId ($progress)',
    );
  }

  /// Submit a file download task to background
  Future<BackgroundTaskResult> downloadFileInBackground({
    required String taskId,
    required String url,
    required String fileName,
    Map<String, String> headers = const {},
    Function(BackgroundTaskResult)? onCompleted,
  }) async {
    if (onCompleted != null) {
      _callbacks[taskId] = onCompleted;
    }

    final taskData = BackgroundTaskData(
      type: BackgroundTaskType.downloadFile,
      data: {
        'taskId': taskId,
        'url': url,
        'fileName': fileName,
        'headers': headers,
      },
    );

    return await _executeBackgroundTask(taskId, taskData);
  }

  /// Submit chapter caching task to background
  Future<BackgroundTaskResult> cacheChaptersInBackground({
    required String taskId,
    required String bookUrl,
    required String bookName,
    required List<Map<String, dynamic>> chapters,
    int? startIndex,
    int? endIndex,
    Function(BackgroundTaskResult)? onCompleted,
  }) async {
    if (onCompleted != null) {
      _callbacks[taskId] = onCompleted;
    }

    final taskData = BackgroundTaskData(
      type: BackgroundTaskType.cacheChapters,
      data: {
        'taskId': taskId,
        'bookUrl': bookUrl,
        'bookName': bookName,
        'chapters': chapters,
        'startIndex': startIndex,
        'endIndex': endIndex,
      },
    );

    return await _executeBackgroundTask(taskId, taskData);
  }

  /// Submit cleanup task to background
  Future<BackgroundTaskResult> cleanupInBackground({
    required String taskId,
    Function(BackgroundTaskResult)? onCompleted,
  }) async {
    if (onCompleted != null) {
      _callbacks[taskId] = onCompleted;
    }

    final taskData = BackgroundTaskData(
      type: BackgroundTaskType.cleanup,
      data: {'taskId': taskId},
    );

    return await _executeBackgroundTask(taskId, taskData);
  }

  /// Execute background task
  Future<BackgroundTaskResult> _executeBackgroundTask(
    String taskId,
    BackgroundTaskData taskData,
  ) async {
    // For iOS, we'll use method channel to handle background tasks
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      return await _executeViaPlatformChannel(taskId, taskData);
    }

    // For other platforms, use isolate-based approach
    return await _executeViaIsolate(taskId, taskData);
  }

  /// Execute via platform channel (iOS specific)
  Future<BackgroundTaskResult> _executeViaPlatformChannel(
    String taskId,
    BackgroundTaskData taskData,
  ) async {
    try {
      final completer = Completer<BackgroundTaskResult>();
      _taskCompleters[taskId] = completer;

      await _channel.invokeMethod('executeBackgroundTask', {
        'taskId': taskId,
        'taskData': taskData.toJson(),
      });

      // Wait for completion with timeout
      return await completer.future.timeout(
        const Duration(minutes: 30),
        onTimeout: () => BackgroundTaskResult(
          taskId: taskId,
          success: false,
          error: 'Task timeout',
        ),
      );
    } catch (e) {
      _taskCompleters.remove(taskId);
      AppLogger.instance.error(
        '[BackgroundDownloadService] Platform channel error: $e',
      );

      return BackgroundTaskResult(
        taskId: taskId,
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Execute via isolate (fallback for other platforms)
  Future<BackgroundTaskResult> _executeViaIsolate(
    String taskId,
    BackgroundTaskData taskData,
  ) async {
    try {
      final receivePort = ReceivePort();
      final isolate = await Isolate.spawn(_backgroundTaskEntry, {
        'taskData': taskData.toJson(),
        'sendPort': receivePort.sendPort,
      });

      _activeIsolates[taskId] = isolate;

      final completer = Completer<BackgroundTaskResult>();
      late StreamSubscription subscription;

      subscription = receivePort.listen((message) {
        if (message is Map<String, dynamic>) {
          final result = BackgroundTaskResult.fromJson(message);
          subscription.cancel();
          receivePort.close();
          _activeIsolates.remove(taskId);
          isolate.kill(priority: Isolate.immediate);
          completer.complete(result);
        }
      });

      _isolateListeners[taskId] = subscription;

      return await completer.future.timeout(
        const Duration(minutes: 30),
        onTimeout: () {
          subscription.cancel();
          receivePort.close();
          _activeIsolates.remove(taskId);
          isolate.kill(priority: Isolate.immediate);

          return BackgroundTaskResult(
            taskId: taskId,
            success: false,
            error: 'Task timeout',
          );
        },
      );
    } catch (e) {
      AppLogger.instance.error('[BackgroundDownloadService] Isolate error: $e');

      return BackgroundTaskResult(
        taskId: taskId,
        success: false,
        error: e.toString(),
      );
    }
  }

  /// Cancel a background task
  Future<bool> cancelTask(String taskId) async {
    try {
      // Cancel platform channel task
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await _channel.invokeMethod('cancelBackgroundTask', {'taskId': taskId});
      }

      // Cancel isolate task
      final isolate = _activeIsolates.remove(taskId);
      if (isolate != null) {
        isolate.kill(priority: Isolate.immediate);
      }

      final subscription = _isolateListeners.remove(taskId);
      subscription?.cancel();

      final completer = _taskCompleters.remove(taskId);
      completer?.complete(
        BackgroundTaskResult(
          taskId: taskId,
          success: false,
          error: 'Task cancelled by user',
        ),
      );

      _callbacks.remove(taskId);

      AppLogger.instance.debug(
        '[BackgroundDownloadService] Cancelled task: $taskId',
      );
      return true;
    } catch (e) {
      AppLogger.instance.error('[BackgroundDownloadService] Cancel error: $e');
      return false;
    }
  }

  /// Get active background tasks
  List<String> getActiveTasks() {
    return _activeIsolates.keys.toList();
  }

  /// Cancel all active tasks
  Future<void> cancelAllTasks() async {
    final taskIds = getActiveTasks();
    for (final taskId in taskIds) {
      await cancelTask(taskId);
    }
  }

  /// Dispose service
  Future<void> dispose() async {
    await cancelAllTasks();
    AppLogger.instance.debug('[BackgroundDownloadService] Disposed');
  }
}

/// Background task entry point (runs in isolate)
void _backgroundTaskEntry(Map<String, dynamic> args) async {
  final taskData = BackgroundTaskData.fromJson(args['taskData']);
  final sendPort = args['sendPort'] as SendPort;

  BackgroundTaskResult result;

  try {
    switch (taskData.type) {
      case BackgroundTaskType.downloadFile:
        result = await _executeDownloadTask(taskData);
        break;
      case BackgroundTaskType.cacheChapters:
        result = await _executeCacheTask(taskData);
        break;
      case BackgroundTaskType.cleanup:
        result = await _executeCleanupTask(taskData);
        break;
    }
  } catch (e) {
    result = BackgroundTaskResult(
      taskId: taskData.data['taskId'],
      success: false,
      error: e.toString(),
    );
  }

  sendPort.send(result.toJson());
}

/// Execute download task in background
Future<BackgroundTaskResult> _executeDownloadTask(
  BackgroundTaskData taskData,
) async {
  final data = taskData.data;
  final taskId = data['taskId'];

  try {
    // Initialize download manager in isolate
    await DownloadManager.instance.initialize();

    final downloadTaskId = await DownloadManager.instance.downloadFile(
      url: data['url'],
      fileName: data['fileName'],
      headers: Map<String, String>.from(data['headers'] ?? {}),
    );

    return BackgroundTaskResult(
      taskId: taskId,
      success: true,
      data: {'downloadTaskId': downloadTaskId},
    );
  } catch (e) {
    return BackgroundTaskResult(
      taskId: taskId,
      success: false,
      error: e.toString(),
    );
  }
}

/// Execute cache task in background
Future<BackgroundTaskResult> _executeCacheTask(
  BackgroundTaskData taskData,
) async {
  final data = taskData.data;
  final taskId = data['taskId'];

  try {
    // Initialize download manager in isolate
    await DownloadManager.instance.initialize();

    await DownloadManager.instance.cacheBook(
      bookUrl: data['bookUrl'],
      bookName: data['bookName'],
      chapters: List<Map<String, dynamic>>.from(data['chapters']),
      startIndex: data['startIndex'],
      endIndex: data['endIndex'],
    );

    return BackgroundTaskResult(taskId: taskId, success: true);
  } catch (e) {
    return BackgroundTaskResult(
      taskId: taskId,
      success: false,
      error: e.toString(),
    );
  }
}

/// Execute cleanup task in background
Future<BackgroundTaskResult> _executeCleanupTask(
  BackgroundTaskData taskData,
) async {
  final data = taskData.data;
  final taskId = data['taskId'];

  try {
    // Initialize download manager in isolate
    await DownloadManager.instance.initialize();

    await DownloadManager.instance.cleanup();

    return BackgroundTaskResult(taskId: taskId, success: true);
  } catch (e) {
    return BackgroundTaskResult(
      taskId: taskId,
      success: false,
      error: e.toString(),
    );
  }
}
