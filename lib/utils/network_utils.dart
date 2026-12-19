import 'package:legado_ios/utils/logger.dart';

/// 网络工具方法集合
class NetworkUtils {
  const NetworkUtils._();

  /// 将相对路径解析为绝对路径
  ///
  /// 解析规则与原版保持一致：
  /// 1. 空字符串直接返回空
  /// 2. http/https、data 协议直接返回；javascript 协议返回空
  /// 3. 其余情况以 [baseUrl] 为基准进行解析
  static String getAbsoluteURL(String? baseUrl, String relativePath) {
    final String trimmed = relativePath.trim();
    if (trimmed.isEmpty) {
      return '';
    }

    final String lower = trimmed.toLowerCase();
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (lower.startsWith('data:')) {
      return trimmed;
    }
    if (lower.startsWith('javascript:')) {
      return '';
    }

    final String? normalizedBase = baseUrl?.trim();
    if (normalizedBase == null || normalizedBase.isEmpty) {
      return trimmed;
    }

    try {
      final Uri base = Uri.parse(normalizedBase);
      return base.resolve(trimmed).toString();
    } catch (e, stackTrace) {
      AppLogger.instance.debug('[NetworkUtils] URL 解析失败: $e', stackTrace);
      return trimmed;
    }
  }
}
