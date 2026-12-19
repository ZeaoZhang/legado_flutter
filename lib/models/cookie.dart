import 'package:json_annotation/json_annotation.dart';

part 'cookie.g.dart';

@JsonSerializable()
class Cookie {
  // Cookie URL（主键）
  final String url;

  // Cookie 内容
  final String cookie;

  const Cookie({required this.url, this.cookie = ''});

  factory Cookie.fromJson(Map<String, dynamic> json) => _$CookieFromJson(json);

  Map<String, dynamic> toJson() => _$CookieToJson(this);

  Cookie copyWith({String? url, String? cookie}) {
    return Cookie(url: url ?? this.url, cookie: cookie ?? this.cookie);
  }

  // 解析Cookie为Map
  Map<String, String> get cookieMap {
    if (cookie.isEmpty) {
      return {};
    }

    final Map<String, String> cookieMap = {};
    final cookies = cookie.split(';');

    for (final cookieItem in cookies) {
      final parts = cookieItem.trim().split('=');
      if (parts.length >= 2) {
        final key = parts[0].trim();
        final value = parts.sublist(1).join('=').trim();
        if (key.isNotEmpty) {
          cookieMap[key] = value;
        }
      }
    }

    return cookieMap;
  }

  // 从Map创建Cookie字符串
  static String fromMap(Map<String, String> cookieMap) {
    return cookieMap.entries.map((e) => '${e.key}=${e.value}').join('; ');
  }

  // 更新Cookie
  Cookie updateCookie(String newCookie) {
    return copyWith(cookie: newCookie);
  }

  // 添加Cookie项
  Cookie addCookieItem(String key, String value) {
    final currentCookieMap = cookieMap;
    currentCookieMap[key] = value;
    return copyWith(cookie: fromMap(currentCookieMap));
  }

  // 移除Cookie项
  Cookie removeCookieItem(String key) {
    final currentCookieMap = cookieMap;
    currentCookieMap.remove(key);
    return copyWith(cookie: fromMap(currentCookieMap));
  }

  // 检查是否有Cookie
  bool get hasCookie => cookie.isNotEmpty;

  // 获取域名
  String get domain {
    try {
      final uri = Uri.parse(url);
      return uri.host;
    } catch (e) {
      return url;
    }
  }

  @override
  String toString() {
    return 'Cookie(url: $url, hasCookie: $hasCookie)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is Cookie && other.url == url;
  }

  @override
  int get hashCode => url.hashCode;
}
