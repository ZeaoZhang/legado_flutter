import 'dart:convert';
import 'package:json_annotation/json_annotation.dart';

part 'anti_crawler_config.g.dart';

/// 反爬虫配置
///
/// 可以在书源级别配置,也可以全局配置
/// 书源级别配置优先级高于全局配置
@JsonSerializable()
class AntiCrawlerConfig {
  /// 每分钟请求数限制
  /// 0表示不限制
  @JsonKey(name: 'requestsPerMinute')
  final int requestsPerMinute;

  /// 启用代理
  @JsonKey(name: 'enableProxy')
  final bool enableProxy;

  /// 启用User-Agent轮换
  @JsonKey(name: 'rotateUserAgent')
  final bool rotateUserAgent;

  /// 最小延迟(毫秒)
  @JsonKey(name: 'minDelayMs')
  final int? minDelayMs;

  /// 最大延迟(毫秒)
  @JsonKey(name: 'maxDelayMs')
  final int? maxDelayMs;

  /// 启用自适应延迟
  @JsonKey(name: 'enableAdaptiveDelay')
  final bool? enableAdaptiveDelay;

  /// 自定义请求头
  @JsonKey(name: 'customHeaders')
  final Map<String, String>? customHeaders;

  const AntiCrawlerConfig({
    this.requestsPerMinute = 30,
    this.enableProxy = false,
    this.rotateUserAgent = false,
    this.minDelayMs,
    this.maxDelayMs,
    this.enableAdaptiveDelay,
    this.customHeaders,
  });

  /// 从JSON字符串解析
  factory AntiCrawlerConfig.fromJsonString(String jsonString) {
    try {
      final Map<String, dynamic> json = jsonDecode(jsonString);
      return AntiCrawlerConfig.fromJson(json);
    } catch (e) {
      // 解析失败,返回默认配置
      return const AntiCrawlerConfig();
    }
  }

  /// 转换为JSON字符串
  String toJsonString() {
    return jsonEncode(toJson());
  }

  factory AntiCrawlerConfig.fromJson(Map<String, dynamic> json) =>
      _$AntiCrawlerConfigFromJson(json);

  Map<String, dynamic> toJson() => _$AntiCrawlerConfigToJson(this);

  AntiCrawlerConfig copyWith({
    int? requestsPerMinute,
    bool? enableProxy,
    bool? rotateUserAgent,
    int? minDelayMs,
    int? maxDelayMs,
    bool? enableAdaptiveDelay,
    Map<String, String>? customHeaders,
  }) {
    return AntiCrawlerConfig(
      requestsPerMinute: requestsPerMinute ?? this.requestsPerMinute,
      enableProxy: enableProxy ?? this.enableProxy,
      rotateUserAgent: rotateUserAgent ?? this.rotateUserAgent,
      minDelayMs: minDelayMs ?? this.minDelayMs,
      maxDelayMs: maxDelayMs ?? this.maxDelayMs,
      enableAdaptiveDelay: enableAdaptiveDelay ?? this.enableAdaptiveDelay,
      customHeaders: customHeaders ?? this.customHeaders,
    );
  }

  @override
  String toString() {
    return 'AntiCrawlerConfig('
        'requestsPerMinute: $requestsPerMinute, '
        'enableProxy: $enableProxy, '
        'rotateUserAgent: $rotateUserAgent, '
        'minDelayMs: $minDelayMs, '
        'maxDelayMs: $maxDelayMs, '
        'enableAdaptiveDelay: $enableAdaptiveDelay'
        ')';
  }
}
