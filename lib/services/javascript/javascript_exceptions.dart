/// Base exception class for JavaScript engine operations
abstract class JavaScriptEngineException implements Exception {
  final String message;
  final dynamic originalError;

  JavaScriptEngineException(this.message, [this.originalError]);

  @override
  String toString() {
    if (originalError != null) {
      return 'JavaScriptEngineException: $message\nOriginal error: $originalError';
    }
    return 'JavaScriptEngineException: $message';
  }
}

/// Exception thrown when JavaScript engine initialization fails
class JavaScriptEngineInitException extends JavaScriptEngineException {
  JavaScriptEngineInitException(super.message, [super.originalError]);

  @override
  String toString() {
    if (originalError != null) {
      return 'JavaScriptEngineInitException: $message\nOriginal error: $originalError';
    }
    return 'JavaScriptEngineInitException: $message';
  }
}

/// Exception thrown when JavaScript execution fails
class JavaScriptExecutionException extends JavaScriptEngineException {
  final String? script;
  final int? lineNumber;

  JavaScriptExecutionException(
    String message, {
    this.script,
    this.lineNumber,
    dynamic originalError,
  }) : super(message, originalError);

  @override
  String toString() {
    final buffer = StringBuffer('JavaScriptExecutionException: $message');

    if (lineNumber != null) {
      buffer.write('\nLine: $lineNumber');
    }

    if (script != null) {
      buffer.write(
        '\nScript: ${script!.length > 100 ? '${script!.substring(0, 100)}...' : script}',
      );
    }

    if (originalError != null) {
      buffer.write('\nOriginal error: $originalError');
    }

    return buffer.toString();
  }
}

/// Exception thrown when JavaScript execution times out
class JavaScriptTimeoutException extends JavaScriptEngineException {
  final Duration timeout;

  JavaScriptTimeoutException(
    String message,
    this.timeout, [
    dynamic originalError,
  ]) : super(message, originalError);

  @override
  String toString() =>
      'JavaScriptTimeoutException: $message (timeout: ${timeout.inMilliseconds}ms)';
}

/// Exception thrown when JavaScript evaluation returns invalid result
class JavaScriptEvaluationException extends JavaScriptEngineException {
  JavaScriptEvaluationException(super.message, [super.originalError]);

  @override
  String toString() {
    if (originalError != null) {
      return 'JavaScriptEvaluationException: $message\nOriginal error: $originalError';
    }
    return 'JavaScriptEvaluationException: $message';
  }
}
