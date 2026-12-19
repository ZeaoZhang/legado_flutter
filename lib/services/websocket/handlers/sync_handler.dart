import 'dart:convert';
import 'dart:io';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/models/websocket/websocket_event.dart';
import 'package:legado_ios/models/read_record.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/read_record_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/websocket/handlers/base_handler.dart';

/// Handler for sync-related WebSocket messages
class SyncHandler extends BaseWebSocketHandler {
  final ReadRecordRepository? _readRecordRepository;
  final BookmarkRepository? _bookmarkRepository;
  final ConfigRepository? _configRepository;
  final BookSourceRepository? _bookSourceRepository;

  SyncHandler({
    ReadRecordRepository? readRecordRepository,
    BookmarkRepository? bookmarkRepository,
    ConfigRepository? configRepository,
    BookSourceRepository? bookSourceRepository,
  }) : _readRecordRepository = readRecordRepository,
       _bookmarkRepository = bookmarkRepository,
       _configRepository = configRepository,
       _bookSourceRepository = bookSourceRepository;

  @override
  String get handlerName => 'SyncHandler';

  @override
  List<String> get supportedTypes => [
    MessageType.syncProgress,
    MessageType.syncBookmark,
    MessageType.syncConfig,
    MessageType.syncSource,
  ];

  @override
  Future<WebSocketMessage?> handle(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  ) async {
    log('Handling sync message: ${message.type}');

    switch (message.type) {
      case MessageType.syncProgress:
        return await _handleSyncProgress(message, clientId);
      case MessageType.syncBookmark:
        return await _handleSyncBookmark(message, clientId);
      case MessageType.syncConfig:
        return await _handleSyncConfig(message, clientId);
      case MessageType.syncSource:
        return await _handleSyncSource(message, clientId);
      default:
        return createErrorResponse(
          message,
          error: 'Unknown sync message type: ${message.type}',
        );
    }
  }

  /// Handle reading progress sync
  Future<WebSocketMessage?> _handleSyncProgress(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Sync progress data is required',
      );
    }

    // Validate required fields
    final requiredFields = [
      'bookUrl',
      'bookName',
      'chapterIndex',
      'chapterPos',
    ];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = SyncProgressEvent.fromJson(data);

      final readRecordRepo = _readRecordRepository;
      if (readRecordRepo != null) {
        // ReadRecord 只保存阅读时间统计，章节进度由 BookProgress 处理
        // 这里使用默认的 deviceId 和 bookAuthor
        final record = ReadRecord(
          bookUrl: event.bookUrl,
          bookName: event.bookName,
          bookAuthor: '', // WebSocket 同步事件中没有作者信息
          deviceId: 'websocket_sync', // 标识来源
          readTime: event.readTime,
          lastRead: DateTime.now().millisecondsSinceEpoch,
        );
        await readRecordRepo.insertOrUpdateReadRecord(record);
        log('Reading progress saved for ${event.bookName}');
      } else {
        log('ReadRecordRepository not available, skipping database save');
      }

      return createSuccessResponse(
        message,
        message: 'Reading progress synced successfully',
        data: {
          'bookUrl': event.bookUrl,
          'chapterIndex': event.chapterIndex,
          'chapterPos': event.chapterPos,
        },
      );
    } catch (e, stackTrace) {
      logError('Error syncing progress', e, stackTrace);
      return createErrorResponse(message, error: 'Failed to sync progress: $e');
    }
  }

  /// Handle bookmark sync
  Future<WebSocketMessage?> _handleSyncBookmark(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Sync bookmark data is required',
      );
    }

    final requiredFields = [
      'bookUrl',
      'bookName',
      'chapterIndex',
      'chapterName',
    ];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = SyncBookmarkEvent.fromJson(data);

      final bookmarkRepo = _bookmarkRepository;
      if (bookmarkRepo != null) {
        final bookmark = Bookmark(
          bookUrl: event.bookUrl,
          bookName: event.bookName,
          chapterIndex: event.chapterIndex,
          chapterName: event.chapterName,
          chapterPos: event.chapterPos,
          content: event.content ?? '',
          time: DateTime.now().millisecondsSinceEpoch,
        );
        await bookmarkRepo.insertBookmark(bookmark);
        log('Bookmark saved for ${event.bookName} - ${event.chapterName}');
      } else {
        log('BookmarkRepository not available, skipping database save');
      }

      return createSuccessResponse(
        message,
        message: 'Bookmark synced successfully',
        data: {'bookUrl': event.bookUrl, 'chapterIndex': event.chapterIndex},
      );
    } catch (e, stackTrace) {
      logError('Error syncing bookmark', e, stackTrace);
      return createErrorResponse(message, error: 'Failed to sync bookmark: $e');
    }
  }

  /// Handle config sync
  Future<WebSocketMessage?> _handleSyncConfig(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Sync config data is required',
      );
    }

    final requiredFields = ['configType', 'config'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = SyncConfigEvent.fromJson(data);

      final configRepo = _configRepository;
      if (configRepo != null) {
        final configJson = jsonEncode(event.config);
        await configRepo.setValue(
          'sync_config_${event.configType}',
          configJson,
        );
        log('Config saved: ${event.configType}');
      } else {
        log('ConfigRepository not available, skipping config save');
      }

      return createSuccessResponse(
        message,
        message: 'Config synced successfully',
        data: {'configType': event.configType},
      );
    } catch (e, stackTrace) {
      logError('Error syncing config', e, stackTrace);
      return createErrorResponse(message, error: 'Failed to sync config: $e');
    }
  }

  /// Handle book source sync
  Future<WebSocketMessage?> _handleSyncSource(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Sync source data is required',
      );
    }

    final requiredFields = ['action', 'sourceUrl', 'sourceName'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = SyncSourceEvent.fromJson(data);

      final bookSourceRepo = _bookSourceRepository;
      if (bookSourceRepo != null) {
        switch (event.action) {
          case 'add':
          case 'update':
            if (event.sourceData != null) {
              final source = BookSource.fromJson(event.sourceData!);
              await bookSourceRepo.insertOrUpdateBookSource(source);
              log('Book source ${event.action}d: ${event.sourceName}');
            }
            break;
          case 'delete':
            await bookSourceRepo.deleteBookSource(event.sourceUrl);
            log('Book source deleted: ${event.sourceName}');
            break;
          default:
            log('Unknown source action: ${event.action}');
        }
      } else {
        log('BookSourceRepository not available, skipping source sync');
      }

      return createSuccessResponse(
        message,
        message: 'Source ${event.action} synced successfully',
        data: {'action': event.action, 'sourceUrl': event.sourceUrl},
      );
    } catch (e, stackTrace) {
      logError('Error syncing source', e, stackTrace);
      return createErrorResponse(message, error: 'Failed to sync source: $e');
    }
  }
}
