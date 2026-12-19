import 'package:json_annotation/json_annotation.dart';

part 'webdav_config.g.dart';

/// WebDAV configuration model
@JsonSerializable()
class WebDavConfig {
  /// WebDAV server URL
  final String url;

  /// Username for authentication
  final String username;

  /// Password for authentication
  final String password;

  /// Optional directory path on server
  final String? directory;

  const WebDavConfig({
    required this.url,
    required this.username,
    required this.password,
    this.directory,
  });

  /// Create a copy with updated values
  WebDavConfig copyWith({
    String? url,
    String? username,
    String? password,
    String? directory,
  }) {
    return WebDavConfig(
      url: url ?? this.url,
      username: username ?? this.username,
      password: password ?? this.password,
      directory: directory ?? this.directory,
    );
  }

  /// Factory constructor for creating a new WebDavConfig instance from a map
  factory WebDavConfig.fromJson(Map<String, dynamic> json) =>
      _$WebDavConfigFromJson(json);

  /// Convert WebDavConfig instance to a map
  Map<String, dynamic> toJson() => _$WebDavConfigToJson(this);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is WebDavConfig &&
          runtimeType == other.runtimeType &&
          url == other.url &&
          username == other.username &&
          password == other.password &&
          directory == other.directory;

  @override
  int get hashCode =>
      url.hashCode ^ username.hashCode ^ password.hashCode ^ directory.hashCode;

  @override
  String toString() {
    return 'WebDavConfig(url: $url, username: $username, directory: $directory)';
  }
}
