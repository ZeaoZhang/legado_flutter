import 'package:json_annotation/json_annotation.dart';

part 'network_settings.g.dart';

/// Network settings
@JsonSerializable(explicitToJson: true)
class NetworkSettings {
  /// Use Cronet for networking
  final bool useCronet;

  /// 强制书源请求使用 WebView（调试/反爬场景）
  ///
  /// 注意：开启后会显著增加资源占用与耗时，建议仅在需要时启用。
  final bool forceWebView;

  /// User agent string
  final String userAgent;

  /// 留空与首次安装使用相同标识，保留原始设置供编辑和导出。
  String get effectiveUserAgent {
    final value = userAgent.trim();
    return value.isEmpty ? const NetworkSettings().userAgent : value;
  }

  const NetworkSettings({
    this.useCronet = false,
    this.forceWebView = false,
    this.userAgent =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
  });

  factory NetworkSettings.fromJson(Map<String, dynamic> json) =>
      _$NetworkSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$NetworkSettingsToJson(this);

  NetworkSettings copyWith({
    bool? useCronet,
    bool? forceWebView,
    String? userAgent,
  }) {
    return NetworkSettings(
      useCronet: useCronet ?? this.useCronet,
      forceWebView: forceWebView ?? this.forceWebView,
      userAgent: userAgent ?? this.userAgent,
    );
  }
}
