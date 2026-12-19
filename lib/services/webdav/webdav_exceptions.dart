/// Base exception class for WebDAV operations
abstract class WebDavException implements Exception {
  final String message;

  WebDavException(this.message);

  @override
  String toString() => 'WebDavException: $message';
}

/// Exception thrown when WebDAV configuration is invalid
class WebDavConfigException extends WebDavException {
  WebDavConfigException(super.message);

  @override
  String toString() => 'WebDavConfigException: $message';
}

/// Exception thrown when WebDAV connection fails
class WebDavConnectionException extends WebDavException {
  WebDavConnectionException(super.message);

  @override
  String toString() => 'WebDavConnectionException: $message';
}

/// Exception thrown when WebDAV operation fails
class WebDavOperationException extends WebDavException {
  WebDavOperationException(super.message);

  @override
  String toString() => 'WebDavOperationException: $message';
}

/// Exception thrown when authentication fails
class WebDavAuthenticationException extends WebDavException {
  WebDavAuthenticationException(super.message);

  @override
  String toString() => 'WebDavAuthenticationException: $message';
}

/// Exception thrown when file or directory is not found
class WebDavNotFoundException extends WebDavException {
  WebDavNotFoundException(super.message);

  @override
  String toString() => 'WebDavNotFoundException: $message';
}
