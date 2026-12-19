import 'package:legado_ios/repositories/cache_repository.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';

/// 书源认证头解析器
///
/// 统一处理书源请求头合并逻辑，避免在多个请求链路中重复实现：
/// 1. 书源静态/动态头部（source.header）
/// 2. 登录头（source.putLoginHeader 持久化的 loginHeader）
///
/// 合并顺序与 Android 行为对齐：登录头覆盖同名普通头。
class SourceAuthHeaderResolver {
  SourceAuthHeaderResolver._();

  static final CacheRepository _cacheRepository = CacheRepository();

  /// 解析单个头字符串为 Map
  static Map<String, String> parseHeaderString(String? headerString) {
    if (headerString == null || headerString.trim().isEmpty) {
      return const <String, String>{};
    }

    final decoded = LenientJsonDecoder.decodeMap(headerString);
    if (decoded == null || decoded.isEmpty) {
      return const <String, String>{};
    }

    return decoded.map((k, v) => MapEntry(k.toString(), v.toString()));
  }

  static void _mergeHeaders(
    Map<String, String> target,
    Map<String, String> incoming,
  ) {
    for (final entry in incoming.entries) {
      target.removeWhere(
        (key, _) => key.toLowerCase() == entry.key.toLowerCase(),
      );
      target[entry.key] = entry.value;
    }
  }

  /// 合并“书源头 + 登录头”
  ///
  /// 返回值保证非 null。
  static Future<Map<String, String>> resolveSourceHeaders({
    required String sourceUrl,
    String? sourceHeader,
  }) async {
    final headers = <String, String>{};

    final sourceHeaderMap = parseHeaderString(sourceHeader);
    if (sourceHeaderMap.isNotEmpty) {
      headers.addAll(sourceHeaderMap);
    }

    final loginHeader = await _cacheRepository.getLoginHeader(sourceUrl);
    final loginHeaderMap = parseHeaderString(loginHeader);
    if (loginHeaderMap.isNotEmpty) {
      // 与 Android 一致：登录头覆盖同名字段
      _mergeHeaders(headers, loginHeaderMap);
    }

    return headers;
  }

  /// 在已有头集合基础上附加登录头（登录头优先）
  static Future<Map<String, String>> mergeWithLoginHeader({
    required String sourceUrl,
    Map<String, String>? baseHeaders,
  }) async {
    final headers = <String, String>{};
    if (baseHeaders != null && baseHeaders.isNotEmpty) {
      headers.addAll(baseHeaders);
    }

    final loginHeader = await _cacheRepository.getLoginHeader(sourceUrl);
    final loginHeaderMap = parseHeaderString(loginHeader);
    if (loginHeaderMap.isNotEmpty) {
      _mergeHeaders(headers, loginHeaderMap);
    }

    return headers;
  }
}
