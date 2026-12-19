/// 网络请求记录
class NetworkRequest {
  /// 构造函数
  const NetworkRequest({
    required this.url,
    required this.method,
    required this.timestamp,
    this.requestHeaders,
    this.requestBody,
    this.responseHeaders,
    this.responseBody,
    this.statusCode,
    this.duration,
    this.error,
  });

  /// 请求URL
  final String url;

  /// 请求方法
  final String method;

  /// 时间戳
  final DateTime timestamp;

  /// 请求头
  final Map<String, String>? requestHeaders;

  /// 请求体
  final String? requestBody;

  /// 响应头
  final Map<String, String>? responseHeaders;

  /// 响应体
  final String? responseBody;

  /// 响应状态码
  final int? statusCode;

  /// 请求耗时(毫秒)
  final int? duration;

  /// 错误信息
  final String? error;

  /// 是否成功
  bool get isSuccess =>
      statusCode != null && statusCode! >= 200 && statusCode! < 300;

  /// 是否失败
  bool get isFailed =>
      error != null || (statusCode != null && statusCode! >= 400);

  /// 获取状态描述
  String get statusDescription {
    if (error != null) {
      return 'Error';
    }
    if (statusCode == null) {
      return 'Pending';
    }
    if (statusCode! >= 200 && statusCode! < 300) {
      return 'Success';
    }
    if (statusCode! >= 300 && statusCode! < 400) {
      return 'Redirect';
    }
    if (statusCode! >= 400 && statusCode! < 500) {
      return 'Client Error';
    }
    if (statusCode! >= 500) {
      return 'Server Error';
    }
    return 'Unknown';
  }

  /// 复制请求
  NetworkRequest copyWith({
    String? url,
    String? method,
    DateTime? timestamp,
    Map<String, String>? requestHeaders,
    String? requestBody,
    Map<String, String>? responseHeaders,
    String? responseBody,
    int? statusCode,
    int? duration,
    String? error,
  }) {
    return NetworkRequest(
      url: url ?? this.url,
      method: method ?? this.method,
      timestamp: timestamp ?? this.timestamp,
      requestHeaders: requestHeaders ?? this.requestHeaders,
      requestBody: requestBody ?? this.requestBody,
      responseHeaders: responseHeaders ?? this.responseHeaders,
      responseBody: responseBody ?? this.responseBody,
      statusCode: statusCode ?? this.statusCode,
      duration: duration ?? this.duration,
      error: error ?? this.error,
    );
  }

  @override
  String toString() {
    final String time =
        '${timestamp.hour.toString().padLeft(2, '0')}:'
        '${timestamp.minute.toString().padLeft(2, '0')}:'
        '${timestamp.second.toString().padLeft(2, '0')}';

    String result = '[$time] $method $url';

    if (statusCode != null) {
      result += ' - $statusCode';
    }

    if (duration != null) {
      result += ' (${duration}ms)';
    }

    if (error != null) {
      result += ' - Error: $error';
    }

    return result;
  }
}
