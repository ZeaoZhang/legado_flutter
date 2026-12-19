import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:legado_ios/models/performance_config.dart';

/// Timeout controller with retry and backoff logic
class TimeoutController {
  final TimeoutConfig config;

  // Metrics
  int _totalTimeouts = 0;
  int _totalRetries = 0;
  int _successfulRetries = 0;

  TimeoutController({this.config = const TimeoutConfig()});

  /// Execute with network timeout and retry
  Future<T> executeNetwork<T>({
    required Future<T> Function() operation,
    String? operationName,
  }) async {
    return await _executeWithRetry(
      operation: operation,
      timeout: Duration(seconds: config.networkTimeout),
      operationName: operationName ?? 'network_operation',
    );
  }

  /// Execute JavaScript with timeout
  Future<T> executeJs<T>({
    required Future<T> Function() operation,
    String? operationName,
  }) async {
    return await _executeWithRetry(
      operation: operation,
      timeout: Duration(seconds: config.jsTimeout),
      operationName: operationName ?? 'js_operation',
      enableRetry: false, // Don't retry JS operations
    );
  }

  /// Execute rule parsing with timeout
  Future<T> executeRuleParsing<T>({
    required Future<T> Function() operation,
    String? operationName,
  }) async {
    return await _executeWithRetry(
      operation: operation,
      timeout: Duration(seconds: config.ruleParsingTimeout),
      operationName: operationName ?? 'rule_parsing',
      enableRetry: false, // Don't retry parsing operations
    );
  }

  /// Execute with retry and exponential backoff
  Future<T> _executeWithRetry<T>({
    required Future<T> Function() operation,
    required Duration timeout,
    required String operationName,
    bool enableRetry = true,
  }) async {
    int attempt = 0;
    Exception? lastException;

    final shouldRetry = enableRetry && config.enableRetry;
    final maxAttempts = shouldRetry ? config.maxRetries + 1 : 1;

    while (attempt < maxAttempts) {
      try {
        final result = await operation().timeout(
          timeout,
          onTimeout: () {
            _totalTimeouts++;
            throw TimeoutException(
              '$operationName timeout after ${timeout.inSeconds}s',
              timeout,
            );
          },
        );

        if (attempt > 0) {
          _successfulRetries++;
          if (kDebugMode) {
            AppLogger.instance.debug(
              '[TimeoutController] $operationName succeeded on attempt ${attempt + 1}',
            );
          }
        }

        return result;
      } on TimeoutException catch (e) {
        lastException = e;
        attempt++;

        if (attempt < maxAttempts) {
          final delay = _calculateBackoff(attempt);
          _totalRetries++;

          if (kDebugMode) {
            AppLogger.instance.debug(
              '[TimeoutController] $operationName attempt $attempt failed, retrying in ${delay.inMilliseconds}ms',
            );
          }

          await Future.delayed(delay);
        }
      } on Exception {
        // For non-timeout exceptions, don't retry
        rethrow;
      }
    }

    throw lastException ?? Exception('$operationName failed');
  }

  /// Calculate exponential backoff delay
  Duration _calculateBackoff(int attempt) {
    final baseDelay = config.retryBackoffMs;
    final multiplier = config.backoffMultiplier;
    final delayMs = (baseDelay * (multiplier * (attempt - 1))).round();

    return Duration(milliseconds: delayMs);
  }

  /// Get timeout statistics
  Map<String, dynamic> getStatistics() {
    return {
      'totalTimeouts': _totalTimeouts,
      'totalRetries': _totalRetries,
      'successfulRetries': _successfulRetries,
      'failedRetries': _totalRetries - _successfulRetries,
      'retrySuccessRate': _totalRetries > 0
          ? (_successfulRetries / _totalRetries * 100).toStringAsFixed(2)
          : '0.00',
    };
  }

  /// Reset statistics
  void resetStatistics() {
    _totalTimeouts = 0;
    _totalRetries = 0;
    _successfulRetries = 0;
  }
}
