import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/services/sync/incremental_sync_service.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';

/// Service for managing synchronization queue and background operations
class SyncQueueService {
  final IncrementalSyncService _syncService;

  // Sync queue
  final Queue<SyncTask> _queue = Queue<SyncTask>();

  // Active tasks
  final Map<String, SyncTask> _activeTasks = {};

  // Completed tasks
  final List<SyncTask> _completedTasks = [];

  // Queue processing
  bool _isProcessing = false;
  bool _shouldStopProcessing = false;

  // Configuration
  final int _maxConcurrentTasks;
  final int _maxRetries;
  final Duration _retryDelay;

  // Stream controllers
  final _queueController = StreamController<QueueEvent>.broadcast();
  final _taskController = StreamController<SyncTask>.broadcast();

  SyncQueueService({
    IncrementalSyncService? syncService,
    int maxConcurrentTasks = 1,
    int maxRetries = 3,
    Duration? retryDelay,
  }) : _syncService = syncService ?? IncrementalSyncService(),
       _maxConcurrentTasks = maxConcurrentTasks,
       _maxRetries = maxRetries,
       _retryDelay = retryDelay ?? const Duration(seconds: 5);

  /// Stream of queue events
  Stream<QueueEvent> get queueEvents => _queueController.stream;

  /// Stream of task updates
  Stream<SyncTask> get taskUpdates => _taskController.stream;

  /// Get queue size
  int get queueSize => _queue.length;

  /// Get active task count
  int get activeTaskCount => _activeTasks.length;

  /// Get completed task count
  int get completedTaskCount => _completedTasks.length;

  /// Check if queue is processing
  bool get isProcessing => _isProcessing;

  /// Add task to queue
  Future<String> addTask({
    required String remotePath,
    required File localFile,
    SyncDirection direction = SyncDirection.bidirectional,
    ConflictResolution defaultResolution = ConflictResolution.askUser,
    SyncPriority priority = SyncPriority.normal,
    Map<String, dynamic>? metadata,
  }) async {
    final task = SyncTask(
      id: _generateTaskId(),
      remotePath: remotePath,
      localFile: localFile,
      direction: direction,
      defaultResolution: defaultResolution,
      priority: priority,
      status: TaskStatus.queued,
      createdAt: DateTime.now(),
      metadata: metadata,
    );

    // Insert based on priority
    if (priority == SyncPriority.high) {
      // Add high priority tasks to the front
      final lowPriorityIndex = _queue.toList().indexWhere(
        (t) => t.priority != SyncPriority.high,
      );
      if (lowPriorityIndex != -1) {
        final items = _queue.toList();
        items.insert(lowPriorityIndex, task);
        _queue.clear();
        _queue.addAll(items);
      } else {
        _queue.addFirst(task);
      }
    } else {
      _queue.add(task);
    }

    _queueController.add(QueueEvent.taskAdded(task));
    AppLogger.instance.info('Task added to queue: ${task.id}');

    // Start processing if not already running
    if (!_isProcessing) {
      _processQueue();
    }

    return task.id;
  }

  /// Add multiple tasks to queue
  Future<List<String>> addBatchTasks({
    required Map<String, File> files,
    SyncDirection direction = SyncDirection.bidirectional,
    ConflictResolution defaultResolution = ConflictResolution.askUser,
    SyncPriority priority = SyncPriority.normal,
  }) async {
    final taskIds = <String>[];

    for (final entry in files.entries) {
      final taskId = await addTask(
        remotePath: entry.key,
        localFile: entry.value,
        direction: direction,
        defaultResolution: defaultResolution,
        priority: priority,
      );
      taskIds.add(taskId);
    }

    return taskIds;
  }

  /// Process queue
  Future<void> _processQueue() async {
    if (_isProcessing) return;

    _isProcessing = true;
    _shouldStopProcessing = false;

    try {
      while (_queue.isNotEmpty && !_shouldStopProcessing) {
        // Check if we can start more tasks
        if (_activeTasks.length >= _maxConcurrentTasks) {
          await Future.delayed(const Duration(milliseconds: 500));
          continue;
        }

        final task = _queue.removeFirst();
        _activeTasks[task.id] = task;

        // Process task in background
        await _processTask(task);
      }
    } finally {
      _isProcessing = false;
    }
  }

  /// Process a single task
  // Queue tasks share the same lease as interactive and automatic sync.
  Future<void> _processTask(SyncTask task) async {
    try {
      // Update task status
      final updatedTask = task.copyWith(
        status: TaskStatus.processing,
        startedAt: DateTime.now(),
      );
      _activeTasks[updatedTask.id] = updatedTask;
      _taskController.add(updatedTask);

      // Perform sync
      final result = await _transfer(task);
      if (_taskController.isClosed) return;

      if (result.success) {
        // Task completed successfully
        final completedTask = updatedTask.copyWith(
          status: TaskStatus.completed,
          completedAt: DateTime.now(),
          result: result,
        );
        _completeTask(completedTask);
      } else {
        // Task failed, retry if possible
        if (updatedTask.retries < _maxRetries) {
          final retryTask = updatedTask.copyWith(
            status: TaskStatus.retrying,
            retries: updatedTask.retries + 1,
            error: result.error,
          );
          _activeTasks.remove(retryTask.id);
          _taskController.add(retryTask);

          // Wait before retrying
          await Future.delayed(_retryDelay);
          if (_taskController.isClosed) return;

          // Re-queue task
          _queue.addFirst(retryTask);
        } else {
          // Max retries reached, mark as failed
          final failedTask = updatedTask.copyWith(
            status: TaskStatus.failed,
            completedAt: DateTime.now(),
            error: result.error,
          );
          _completeTask(failedTask);
        }
      }
    } catch (e) {
      if (_taskController.isClosed) return;
      AppLogger.instance.error('Task processing error: $e');
      final failedTask = task.copyWith(
        status: TaskStatus.failed,
        completedAt: DateTime.now(),
        error: e.toString(),
      );
      _completeTask(failedTask);
    }
  }

  Future<SyncResult> _transfer(SyncTask task) async {
    if (!SyncRunGate.tryAcquire()) {
      return SyncResult(success: false, error: '已有同步正在进行', durationMs: 0);
    }
    try {
      await _syncService.init();
      return await _syncService.performIncrementalSync(
        remotePath: task.remotePath,
        localFile: task.localFile,
        direction: task.direction,
        defaultResolution: task.defaultResolution,
      );
    } finally {
      SyncRunGate.release();
    }
  }

  /// Complete a task
  void _completeTask(SyncTask task) {
    _activeTasks.remove(task.id);
    _completedTasks.add(task);
    _taskController.add(task);
    _queueController.add(QueueEvent.taskCompleted(task));

    AppLogger.instance.info(
      'Task ${task.status == TaskStatus.completed ? 'completed' : 'failed'}: ${task.id}',
    );

    // Continue processing queue
    if (!_shouldStopProcessing && !_isProcessing) {
      _processQueue();
    }
  }

  /// Cancel a task
  Future<bool> cancelTask(String taskId) async {
    // Check if task is in queue
    final queuedTask = _queue.toList().firstWhere(
      (t) => t.id == taskId,
      orElse: () => SyncTask(
        id: '',
        remotePath: '',
        localFile: File(''),
        direction: SyncDirection.bidirectional,
        defaultResolution: ConflictResolution.askUser,
        priority: SyncPriority.normal,
        status: TaskStatus.queued,
        createdAt: DateTime.now(),
      ),
    );

    if (queuedTask.id.isNotEmpty) {
      _queue.remove(queuedTask);
      final cancelledTask = queuedTask.copyWith(
        status: TaskStatus.cancelled,
        completedAt: DateTime.now(),
      );
      _completedTasks.add(cancelledTask);
      _taskController.add(cancelledTask);
      _queueController.add(QueueEvent.taskCancelled(cancelledTask));
      return true;
    }

    // Check if task is active
    final activeTask = _activeTasks[taskId];
    if (activeTask != null) {
      // Can't cancel active tasks directly, mark for cancellation
      // The sync service should check for cancellation
      return false;
    }

    return false;
  }

  /// Clear queue
  Future<void> clearQueue() async {
    final cancelledTasks = _queue.toList();
    _queue.clear();

    for (final task in cancelledTasks) {
      final cancelledTask = task.copyWith(
        status: TaskStatus.cancelled,
        completedAt: DateTime.now(),
      );
      _completedTasks.add(cancelledTask);
      _taskController.add(cancelledTask);
    }

    _queueController.add(QueueEvent.queueCleared());
  }

  /// Stop queue processing
  void stopProcessing() {
    _shouldStopProcessing = true;
  }

  /// Resume queue processing
  void resumeProcessing() {
    if (!_isProcessing && _queue.isNotEmpty) {
      _processQueue();
    }
  }

  /// Get task by ID
  SyncTask? getTask(String taskId) {
    // Check active tasks
    if (_activeTasks.containsKey(taskId)) {
      return _activeTasks[taskId];
    }

    // Check queue
    try {
      return _queue.firstWhere((t) => t.id == taskId);
    } catch (e) {
      // Check completed tasks
      try {
        return _completedTasks.firstWhere((t) => t.id == taskId);
      } catch (e) {
        return null;
      }
    }
  }

  /// Get all tasks
  List<SyncTask> getAllTasks() {
    return [..._activeTasks.values, ..._queue, ..._completedTasks];
  }

  /// Clear completed tasks
  void clearCompletedTasks() {
    _completedTasks.clear();
  }

  /// Generate unique task ID
  String _generateTaskId() {
    return 'task_${DateTime.now().millisecondsSinceEpoch}_${_queue.length}';
  }

  /// Dispose resources
  void dispose() {
    _shouldStopProcessing = true;
    _queue.clear();
    _activeTasks.clear();
    _completedTasks.clear();
    _queueController.close();
    _taskController.close();
  }
}

/// Sync task
class SyncTask {
  final String id;
  final String remotePath;
  final File localFile;
  final SyncDirection direction;
  final ConflictResolution defaultResolution;
  final SyncPriority priority;
  final TaskStatus status;
  final DateTime createdAt;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final int retries;
  final String? error;
  final SyncResult? result;
  final Map<String, dynamic>? metadata;

  SyncTask({
    required this.id,
    required this.remotePath,
    required this.localFile,
    required this.direction,
    required this.defaultResolution,
    required this.priority,
    required this.status,
    required this.createdAt,
    this.startedAt,
    this.completedAt,
    this.retries = 0,
    this.error,
    this.result,
    this.metadata,
  });

  SyncTask copyWith({
    String? id,
    String? remotePath,
    File? localFile,
    SyncDirection? direction,
    ConflictResolution? defaultResolution,
    SyncPriority? priority,
    TaskStatus? status,
    DateTime? createdAt,
    DateTime? startedAt,
    DateTime? completedAt,
    int? retries,
    String? error,
    SyncResult? result,
    Map<String, dynamic>? metadata,
  }) {
    return SyncTask(
      id: id ?? this.id,
      remotePath: remotePath ?? this.remotePath,
      localFile: localFile ?? this.localFile,
      direction: direction ?? this.direction,
      defaultResolution: defaultResolution ?? this.defaultResolution,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      startedAt: startedAt ?? this.startedAt,
      completedAt: completedAt ?? this.completedAt,
      retries: retries ?? this.retries,
      error: error ?? this.error,
      result: result ?? this.result,
      metadata: metadata ?? this.metadata,
    );
  }
}

/// Task status
enum TaskStatus { queued, processing, retrying, completed, failed, cancelled }

/// Task priority
enum SyncPriority { high, normal, low }

/// Queue event
class QueueEvent {
  final QueueEventType type;
  final SyncTask? task;

  QueueEvent._(this.type, [this.task]);

  factory QueueEvent.taskAdded(SyncTask task) =>
      QueueEvent._(QueueEventType.taskAdded, task);

  factory QueueEvent.taskCompleted(SyncTask task) =>
      QueueEvent._(QueueEventType.taskCompleted, task);

  factory QueueEvent.taskCancelled(SyncTask task) =>
      QueueEvent._(QueueEventType.taskCancelled, task);

  factory QueueEvent.queueCleared() =>
      QueueEvent._(QueueEventType.queueCleared);
}

enum QueueEventType { taskAdded, taskCompleted, taskCancelled, queueCleared }
