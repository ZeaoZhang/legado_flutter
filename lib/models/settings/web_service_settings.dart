import 'package:json_annotation/json_annotation.dart';

part 'web_service_settings.g.dart';

/// Web service settings
@JsonSerializable(explicitToJson: true)
class WebServiceSettings {
  /// Web service port
  final int webPort;

  /// Remote server ID
  final int remoteServerId;

  /// Keep screen on when web service is running
  final bool keepScreenOn;

  /// Auto start web service on app launch
  final bool autoStart;

  const WebServiceSettings({
    this.webPort = 1122,
    this.remoteServerId = 0,
    this.keepScreenOn = false,
    this.autoStart = false,
  });

  factory WebServiceSettings.fromJson(Map<String, dynamic> json) =>
      _$WebServiceSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$WebServiceSettingsToJson(this);

  WebServiceSettings copyWith({
    int? webPort,
    int? remoteServerId,
    bool? keepScreenOn,
    bool? autoStart,
  }) {
    return WebServiceSettings(
      webPort: webPort ?? this.webPort,
      remoteServerId: remoteServerId ?? this.remoteServerId,
      keepScreenOn: keepScreenOn ?? this.keepScreenOn,
      autoStart: autoStart ?? this.autoStart,
    );
  }
}
