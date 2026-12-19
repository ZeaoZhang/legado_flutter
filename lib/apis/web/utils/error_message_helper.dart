import 'dart:async';
import 'package:dio/dio.dart';

/// 错误消息辅助工具
///
/// 将技术性错误转换为用户友好的提示
class ErrorMessageHelper {
  /// 获取可读的错误消息
  static String getReadableError(dynamic error) {
    if (error is DioException) {
      return _handleDioException(error);
    }

    if (error is TimeoutException) {
      return '操作超时，请检查网络连接或书源配置';
    }

    if (error is FormatException) {
      return '数据格式错误: ${error.message}';
    }

    if (error is StateError) {
      return '状态错误: ${error.message}';
    }

    return error.toString();
  }

  /// 处理 Dio 网络异常
  static String _handleDioException(DioException error) {
    switch (error.type.name) {
      case 'connectionTimeout':
        return '连接超时，请检查网络或书源 URL';

      case 'sendTimeout':
        return '发送请求超时';

      case 'receiveTimeout':
        return '接收数据超时，可能是服务器响应慢或书源失效';

      case 'transformTimeout':
        return '响应数据转换超时，可能是内容过大或处理时间过长';

      case 'badCertificate':
        return 'SSL 证书错误，可能是 HTTPS 配置问题';

      case 'badResponse':
        final statusCode = error.response?.statusCode;
        return _getHttpStatusMessage(statusCode);

      case 'cancel':
        return '请求已取消';

      case 'connectionError':
        return '网络连接失败，请检查：\n'
            '1. 网络是否正常\n'
            '2. 书源 URL 是否正确\n'
            '3. 是否需要代理';

      case 'unknown':
      default:
        return '未知错误: ${error.message ?? "无详细信息"}';
    }
  }

  /// 获取 HTTP 状态码对应的友好消息
  static String _getHttpStatusMessage(int? statusCode) {
    if (statusCode == null) {
      return '服务器返回错误响应';
    }

    switch (statusCode) {
      case 400:
        return '请求参数错误（HTTP 400）';
      case 401:
        return '需要身份验证（HTTP 401）- 书源可能需要登录';
      case 403:
        return '访问被拒绝（HTTP 403）- 可能触发了反爬虫';
      case 404:
        return '页面不存在（HTTP 404）- 书源 URL 可能已失效';
      case 429:
        return '请求过于频繁（HTTP 429）- 触发了限流，请稍后重试';
      case 500:
        return '服务器内部错误（HTTP 500）';
      case 502:
        return '网关错误（HTTP 502）';
      case 503:
        return '服务不可用（HTTP 503）- 服务器可能维护中';
      default:
        if (statusCode >= 400 && statusCode < 500) {
          return '客户端错误（HTTP $statusCode）';
        } else if (statusCode >= 500) {
          return '服务器错误（HTTP $statusCode）';
        }
        return '服务器返回错误: HTTP $statusCode';
    }
  }

  /// 获取调试建议
  static String getDebugSuggestion(dynamic error) {
    if (error is DioException) {
      switch (error.type.name) {
        case 'connectionTimeout':
        case 'receiveTimeout':
        case 'transformTimeout':
          return '💡 建议：尝试增加超时时间或检查书源是否可访问';

        case 'badResponse':
          if (error.response?.statusCode == 403) {
            return '💡 建议：\n'
                '1. 检查 User-Agent 配置\n'
                '2. 尝试添加 Cookie\n'
                '3. 检查是否需要 WebView 加载';
          } else if (error.response?.statusCode == 404) {
            return '💡 建议：\n'
                '1. 检查书源 URL 规则是否正确\n'
                '2. 尝试手动访问 URL 确认有效性';
          }
          break;

        case 'connectionError':
          return '💡 建议：\n'
              '1. 检查网络连接\n'
              '2. 确认书源域名可访问\n'
              '3. 如果是内网地址，检查代理设置';

        default:
          break;
      }
    }

    return '';
  }
}
