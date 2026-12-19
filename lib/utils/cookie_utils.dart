import 'package:intl/intl.dart';

/// Cookie 工具类
///
/// 提供 Cookie 过期时间解析和检测功能
class CookieUtils {
  /// HTTP 日期格式（RFC 1123）
  /// 例如：Wed, 09 Jun 2021 10:18:14 GMT
  static final _httpDateFormat = DateFormat(
    'EEE, dd MMM yyyy HH:mm:ss',
    'en_US',
  );

  /// 解析 Cookie 字符串中的过期时间
  ///
  /// 支持两种格式：
  /// 1. Expires 属性：GMT 格式的日期时间
  /// 2. Max-Age 属性：相对于当前时间的秒数
  ///
  /// 如果两者都存在，Max-Age 优先级更高。
  /// 如果都没有，返回 null（表示 session cookie，浏览器关闭时过期）。
  ///
  /// 参数：
  /// - [cookieString] Cookie 字符串，格式如：name=value; Expires=...; Max-Age=...; Path=/
  ///
  /// 返回：
  /// - DateTime: Cookie 的过期时间
  /// - null: Session cookie（无过期时间）
  ///
  /// 示例：
  /// ```dart
  /// final expiry = CookieUtils.parseExpiry('token=abc123; Max-Age=3600; Path=/');
  /// // expiry 为当前时间 + 1小时
  /// ```
  static DateTime? parseExpiry(String cookieString) {
    try {
      // Cookie 字符串格式：name=value; attr1=val1; attr2=val2; ...
      final parts = cookieString.split(';').map((s) => s.trim()).toList();

      DateTime? expiresDate;
      int? maxAge;

      for (final part in parts) {
        // 跳过 name=value 部分
        if (!part.contains('=')) continue;

        final keyValue = part.split('=');
        if (keyValue.length != 2) continue;

        final key = keyValue[0].trim().toLowerCase();
        final value = keyValue[1].trim();

        // 解析 Max-Age（优先级更高）
        if (key == 'max-age') {
          maxAge = int.tryParse(value);
        }
        // 解析 Expires
        else if (key == 'expires') {
          try {
            // 尝试解析标准 HTTP 日期格式
            // 移除可能的时区后缀（如 GMT）
            final dateStr = value
                .replaceAll(RegExp(r'\s+GMT$', caseSensitive: false), '')
                .trim();
            expiresDate = _httpDateFormat.parse(dateStr, true); // true = UTC
          } catch (e) {
            // 日期解析失败，忽略此属性
            continue;
          }
        }
      }

      // Max-Age 优先级更高
      if (maxAge != null) {
        if (maxAge <= 0) {
          // Max-Age <= 0 表示立即过期
          return DateTime.now().toUtc();
        }
        return DateTime.now().toUtc().add(Duration(seconds: maxAge));
      }

      // 使用 Expires
      if (expiresDate != null) {
        return expiresDate.toUtc();
      }

      // 没有过期时间，返回 null（session cookie）
      return null;
    } catch (e) {
      // 解析失败，返回 null
      return null;
    }
  }

  /// 检查 Cookie 是否已过期
  ///
  /// 参数：
  /// - [cookieString] Cookie 字符串
  /// - [now] 当前时间（可选，默认使用 DateTime.now()，主要用于测试）
  ///
  /// 返回：
  /// - true: Cookie 已过期
  /// - false: Cookie 未过期或无过期时间（session cookie）
  ///
  /// 示例：
  /// ```dart
  /// final expired = CookieUtils.isExpired('token=abc123; Expires=Wed, 09 Jun 2021 10:18:14 GMT');
  /// if (expired) {
  ///   // Cookie 已过期，需要重新登录
  /// }
  /// ```
  static bool isExpired(String cookieString, {DateTime? now}) {
    final expiry = parseExpiry(cookieString);

    // 没有过期时间（session cookie），不视为过期
    if (expiry == null) {
      return false;
    }

    // 比较当前时间和过期时间
    final currentTime = (now ?? DateTime.now()).toUtc();
    return currentTime.isAfter(expiry);
  }

  /// 从 Cookie 字符串中提取指定键的值
  ///
  /// 参数：
  /// - [cookieString] Cookie 字符串
  /// - [key] 要提取的键名
  ///
  /// 返回：
  /// - String: 键对应的值
  /// - null: 未找到该键
  ///
  /// 示例：
  /// ```dart
  /// final value = CookieUtils.getCookieValue('token=abc123; Path=/; Domain=example.com', 'token');
  /// // value == 'abc123'
  /// ```
  static String? getCookieValue(String cookieString, String key) {
    try {
      final parts = cookieString.split(';').map((s) => s.trim()).toList();

      for (final part in parts) {
        if (!part.contains('=')) continue;

        final keyValue = part.split('=');
        if (keyValue.length < 2) continue;

        final partKey = keyValue[0].trim();
        if (partKey.toLowerCase() == key.toLowerCase()) {
          // 支持值中包含 = 的情况
          return keyValue.sublist(1).join('=').trim();
        }
      }

      return null;
    } catch (e) {
      return null;
    }
  }

  /// 格式化过期时间为人类可读的字符串
  ///
  /// 参数：
  /// - [expiry] 过期时间
  /// - [now] 当前时间（可选，默认使用 DateTime.now()）
  ///
  /// 返回：
  /// - String: 格式化的时间描述，如"还有2小时过期"、"已过期1天"
  ///
  /// 示例：
  /// ```dart
  /// final expiry = DateTime.now().add(Duration(hours: 2));
  /// final description = CookieUtils.formatExpiry(expiry);
  /// // description == '还有2小时过期'
  /// ```
  static String formatExpiry(DateTime? expiry, {DateTime? now}) {
    if (expiry == null) {
      return 'Session Cookie（浏览器关闭时过期）';
    }

    final currentTime = (now ?? DateTime.now()).toUtc();
    final difference = expiry.difference(currentTime);

    if (difference.isNegative) {
      // 已过期
      final absDiff = difference.abs();
      if (absDiff.inDays > 0) {
        return '已过期${absDiff.inDays}天';
      } else if (absDiff.inHours > 0) {
        return '已过期${absDiff.inHours}小时';
      } else if (absDiff.inMinutes > 0) {
        return '已过期${absDiff.inMinutes}分钟';
      } else {
        return '已过期';
      }
    } else {
      // 未过期
      if (difference.inDays > 0) {
        return '还有${difference.inDays}天过期';
      } else if (difference.inHours > 0) {
        return '还有${difference.inHours}小时过期';
      } else if (difference.inMinutes > 0) {
        return '还有${difference.inMinutes}分钟过期';
      } else {
        return '即将过期';
      }
    }
  }
}
