import 'dart:async';

/// Visible login is only permitted while a user is explicitly logging in.
/// The zone is captured by the serialized JS runtime before invoking bridges.
class SourceLoginPolicy {
  static final Object _key = Object();
  static final Object _sourceKey = Object();
  static Map<String, dynamic> get sourceContext =>
      Zone.current[_sourceKey] as Map<String, dynamic>? ?? const {};

  static T withSource<T>(Map<String, dynamic> source, T Function() operation) =>
      runZoned(operation, zoneValues: {_sourceKey: source});

  static bool get allowInteractive => Zone.current[_key] == true;

  static T interactive<T>(T Function() operation) =>
      runZoned(operation, zoneValues: {_key: true});
}
