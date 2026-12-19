import 'dart:io';
import 'package:legado_ios/models/websocket/websocket_message.dart';
import 'package:legado_ios/models/websocket/websocket_event.dart';
import 'package:legado_ios/models/websocket/remote_command.dart';
import 'package:legado_ios/services/websocket/handlers/base_handler.dart';

/// Handler for remote control WebSocket messages
class RemoteControlHandler extends BaseWebSocketHandler {
  @override
  String get handlerName => 'RemoteControlHandler';

  @override
  List<String> get supportedTypes => [
    MessageType.controlRead,
    MessageType.controlNavigate,
    MessageType.controlSearch,
    MessageType.controlTts,
    MessageType.controlConfig,
  ];

  // Callbacks for executing control actions
  final Future<RemoteCommandResult> Function(StartReadingCommand)?
  onStartReading;
  final Future<RemoteCommandResult> Function(NavigateChapterCommand)?
  onNavigate;
  final Future<RemoteCommandResult> Function(SearchBooksCommand)? onSearch;
  final Future<RemoteCommandResult> Function(ControlTtsCommand)? onControlTts;
  final Future<RemoteCommandResult> Function(UpdateConfigCommand)?
  onUpdateConfig;

  RemoteControlHandler({
    this.onStartReading,
    this.onNavigate,
    this.onSearch,
    this.onControlTts,
    this.onUpdateConfig,
  });

  @override
  Future<WebSocketMessage?> handle(
    WebSocketMessage message,
    WebSocket client,
    String clientId,
  ) async {
    log('Handling remote control message: ${message.type}');

    switch (message.type) {
      case MessageType.controlRead:
        return await _handleControlRead(message, clientId);
      case MessageType.controlNavigate:
        return await _handleControlNavigate(message, clientId);
      case MessageType.controlSearch:
        return await _handleControlSearch(message, clientId);
      case MessageType.controlTts:
        return await _handleControlTts(message, clientId);
      case MessageType.controlConfig:
        return await _handleControlConfig(message, clientId);
      default:
        return createErrorResponse(
          message,
          error: 'Unknown control type: ${message.type}',
        );
    }
  }

  /// Handle remote read control
  Future<WebSocketMessage?> _handleControlRead(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Control read data is required',
      );
    }

    final requiredFields = ['action'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = RemoteReadEvent.fromJson(data);
      log('Control read action: ${event.action}');

      // Execute command based on action
      if (event.action == 'start' && event.bookUrl != null) {
        final command = StartReadingCommand(
          bookUrl: event.bookUrl!,
          chapterIndex: event.chapterIndex,
        );

        final result = onStartReading != null
            ? await onStartReading!(command)
            : await command.execute();

        if (result.success) {
          return createSuccessResponse(
            message,
            message: result.message ?? 'Reading started',
            data: result.data,
          );
        } else {
          return createErrorResponse(
            message,
            error: result.error ?? 'Failed to start reading',
            details: result.data,
          );
        }
      }

      return createSuccessResponse(
        message,
        message: 'Read control action: ${event.action}',
        data: {'action': event.action},
      );
    } catch (e, stackTrace) {
      logError('Error handling control read', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to execute control read: $e',
      );
    }
  }

  /// Handle remote navigate control
  Future<WebSocketMessage?> _handleControlNavigate(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Control navigate data is required',
      );
    }

    final requiredFields = ['direction'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = RemoteNavigateEvent.fromJson(data);
      log('Control navigate: ${event.direction}');

      final command = NavigateChapterCommand(
        direction: event.direction,
        targetChapter: event.chapterIndex,
      );

      final result = onNavigate != null
          ? await onNavigate!(command)
          : await command.execute();

      if (result.success) {
        return createSuccessResponse(
          message,
          message: result.message ?? 'Navigation successful',
          data: result.data,
        );
      } else {
        return createErrorResponse(
          message,
          error: result.error ?? 'Failed to navigate',
          details: result.data,
        );
      }
    } catch (e, stackTrace) {
      logError('Error handling control navigate', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to execute navigation: $e',
      );
    }
  }

  /// Handle remote search control
  Future<WebSocketMessage?> _handleControlSearch(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Control search data is required',
      );
    }

    final requiredFields = ['query'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = RemoteSearchEvent.fromJson(data);
      log('Control search: ${event.query}');

      final command = SearchBooksCommand(
        query: event.query,
        sourceUrl: event.sourceUrl,
      );

      final result = onSearch != null
          ? await onSearch!(command)
          : await command.execute();

      if (result.success) {
        return createSuccessResponse(
          message,
          message: result.message ?? 'Search started',
          data: result.data,
        );
      } else {
        return createErrorResponse(
          message,
          error: result.error ?? 'Failed to start search',
          details: result.data,
        );
      }
    } catch (e, stackTrace) {
      logError('Error handling control search', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to execute search: $e',
      );
    }
  }

  /// Handle remote TTS control
  Future<WebSocketMessage?> _handleControlTts(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Control TTS data is required',
      );
    }

    final requiredFields = ['action'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = RemoteTtsEvent.fromJson(data);
      log('Control TTS action: ${event.action}');

      final command = ControlTtsCommand(
        action: event.action,
        speed: getField<double>(event.settings, 'speed'),
        pitch: getField<double>(event.settings, 'pitch'),
        volume: getField<double>(event.settings, 'volume'),
      );

      final result = onControlTts != null
          ? await onControlTts!(command)
          : await command.execute();

      if (result.success) {
        return createSuccessResponse(
          message,
          message: result.message ?? 'TTS control successful',
          data: result.data,
        );
      } else {
        return createErrorResponse(
          message,
          error: result.error ?? 'Failed to control TTS',
          details: result.data,
        );
      }
    } catch (e, stackTrace) {
      logError('Error handling control TTS', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to execute TTS control: $e',
      );
    }
  }

  /// Handle remote config control
  Future<WebSocketMessage?> _handleControlConfig(
    WebSocketMessage message,
    String clientId,
  ) async {
    final data = message.data;
    if (data == null) {
      return createErrorResponse(
        message,
        error: 'Control config data is required',
      );
    }

    final requiredFields = ['configType', 'settings'];
    if (!validateRequiredFields(data, requiredFields)) {
      return createErrorResponse(
        message,
        error: 'Missing required fields: $requiredFields',
      );
    }

    try {
      final event = RemoteConfigEvent.fromJson(data);
      log('Control config: ${event.configType}');

      final command = UpdateConfigCommand(
        configType: event.configType,
        settings: event.settings,
      );

      final result = onUpdateConfig != null
          ? await onUpdateConfig!(command)
          : await command.execute();

      if (result.success) {
        return createSuccessResponse(
          message,
          message: result.message ?? 'Config updated successfully',
          data: result.data,
        );
      } else {
        return createErrorResponse(
          message,
          error: result.error ?? 'Failed to update config',
          details: result.data,
        );
      }
    } catch (e, stackTrace) {
      logError('Error handling control config', e, stackTrace);
      return createErrorResponse(
        message,
        error: 'Failed to execute config update: $e',
      );
    }
  }
}
