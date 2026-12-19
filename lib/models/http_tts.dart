import 'package:json_annotation/json_annotation.dart';
import 'dart:convert';

part 'http_tts.g.dart';

@JsonSerializable()
class HttpTTS {
  // ID（主键）
  final int id;

  // 名称
  final String name;

  // URL
  final String url;

  // 内容类型
  @JsonKey(name: 'content_type')
  final String? contentType;

  // 并发率
  @JsonKey(name: 'concurrent_rate')
  final String? concurrentRate;

  // 登录URL
  @JsonKey(name: 'login_url')
  final String? loginUrl;

  // 登录UI
  @JsonKey(name: 'login_ui')
  final String? loginUi;

  // 请求头
  final String? header;

  // JavaScript库
  @JsonKey(name: 'js_lib')
  final String? jsLib;

  // 启用Cookie Jar
  @JsonKey(name: 'enabled_cookie_jar')
  final bool enabledCookieJar;

  // 登录检测JavaScript
  @JsonKey(name: 'login_check_js')
  final String? loginCheckJs;

  // 是否启用
  final bool enabled;

  // 最后更新时间
  @JsonKey(name: 'last_update_time')
  final int lastUpdateTime;

  const HttpTTS({
    required this.id,
    this.name = '',
    this.url = '',
    this.contentType,
    this.concurrentRate = '0',
    this.loginUrl,
    this.loginUi,
    this.header,
    this.jsLib,
    this.enabledCookieJar = false,
    this.loginCheckJs,
    this.enabled = true,
    required this.lastUpdateTime,
  });

  // 创建新HttpTTS的便利构造函数
  factory HttpTTS.create({
    required String name,
    required String url,
    String? contentType,
    String? concurrentRate = '0',
    String? loginUrl,
    String? loginUi,
    String? header,
    String? jsLib,
    bool enabledCookieJar = false,
    String? loginCheckJs,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return HttpTTS(
      id: now,
      name: name,
      url: url,
      contentType: contentType,
      concurrentRate: concurrentRate,
      loginUrl: loginUrl,
      loginUi: loginUi,
      header: header,
      jsLib: jsLib,
      enabledCookieJar: enabledCookieJar,
      loginCheckJs: loginCheckJs,
      lastUpdateTime: now,
    );
  }

  factory HttpTTS.fromJson(Map<String, dynamic> json) =>
      _$HttpTTSFromJson(json);

  Map<String, dynamic> toJson() => _$HttpTTSToJson(this);

  HttpTTS copyWith({
    int? id,
    String? name,
    String? url,
    String? contentType,
    String? concurrentRate,
    String? loginUrl,
    String? loginUi,
    String? header,
    String? jsLib,
    bool? enabledCookieJar,
    String? loginCheckJs,
    bool? enabled,
    int? lastUpdateTime,
  }) {
    return HttpTTS(
      id: id ?? this.id,
      name: name ?? this.name,
      url: url ?? this.url,
      contentType: contentType ?? this.contentType,
      concurrentRate: concurrentRate ?? this.concurrentRate,
      loginUrl: loginUrl ?? this.loginUrl,
      loginUi: loginUi ?? this.loginUi,
      header: header ?? this.header,
      jsLib: jsLib ?? this.jsLib,
      enabledCookieJar: enabledCookieJar ?? this.enabledCookieJar,
      loginCheckJs: loginCheckJs ?? this.loginCheckJs,
      enabled: enabled ?? this.enabled,
      lastUpdateTime: lastUpdateTime ?? this.lastUpdateTime,
    );
  }

  // 获取标签（用于显示）
  String getTag() => name;

  // 获取唯一键
  String getKey() => 'httpTts:$id';

  // 更新最后更新时间
  HttpTTS updateLastUpdateTime() {
    return copyWith(lastUpdateTime: DateTime.now().millisecondsSinceEpoch);
  }

  // 获取最后更新时间的DateTime对象
  DateTime get lastUpdateDateTime =>
      DateTime.fromMillisecondsSinceEpoch(lastUpdateTime);

  // 获取格式化的最后更新时间
  String get formattedLastUpdateTime {
    final dateTime = lastUpdateDateTime;
    return '${dateTime.year}-${dateTime.month.toString().padLeft(2, '0')}-${dateTime.day.toString().padLeft(2, '0')} '
        '${dateTime.hour.toString().padLeft(2, '0')}:${dateTime.minute.toString().padLeft(2, '0')}';
  }

  // 解析请求头为Map
  Map<String, String>? get headerMap {
    if (header == null || header!.isEmpty) {
      return null;
    }

    try {
      final Map<String, dynamic> decoded = jsonDecode(header!);
      return decoded.map((key, value) => MapEntry(key, value.toString()));
    } catch (e) {
      // 如果JSON解析失败，尝试按行解析
      final lines = header!.split('\n');
      final Map<String, String> headerMap = {};

      for (final line in lines) {
        final colonIndex = line.indexOf(':');
        if (colonIndex > 0 && colonIndex < line.length - 1) {
          final key = line.substring(0, colonIndex).trim();
          final value = line.substring(colonIndex + 1).trim();
          if (key.isNotEmpty && value.isNotEmpty) {
            headerMap[key] = value;
          }
        }
      }

      return headerMap.isEmpty ? null : headerMap;
    }
  }

  // 获取并发率数值
  int get concurrentRateValue {
    if (concurrentRate == null || concurrentRate!.isEmpty) {
      return 0;
    }
    return int.tryParse(concurrentRate!) ?? 0;
  }

  // 检查是否有登录配置
  bool get hasLoginConfig => loginUrl != null && loginUrl!.isNotEmpty;

  // 检查是否有登录UI配置
  bool get hasLoginUI => loginUi != null && loginUi!.isNotEmpty;

  // 检查是否有JavaScript库配置
  bool get hasJsLib => jsLib != null && jsLib!.isNotEmpty;

  @override
  String toString() {
    return 'HttpTTS(id: $id, name: $name, url: $url)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is HttpTTS && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  // 静态方法：从JSON数组创建HttpTTS列表
  static List<HttpTTS> fromJsonArray(String jsonArray) {
    try {
      final List<dynamic> jsonList = jsonDecode(jsonArray);
      return jsonList
          .map((json) => HttpTTS.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      return [];
    }
  }

  // 静态方法：将HttpTTS列表转换为JSON数组
  static String listToJsonArray(List<HttpTTS> httpTTSList) {
    final jsonList = httpTTSList.map((httpTTS) => httpTTS.toJson()).toList();
    return jsonEncode(jsonList);
  }
}
