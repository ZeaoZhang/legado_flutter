import 'package:dio/dio.dart';

abstract final class ThemeDownloadApi {
  static Future<String> download(String url) async {
    final uri = Uri.tryParse(url.trim());
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty) {
      throw const FormatException('请输入有效的 HTTP 或 HTTPS 主题链接');
    }
    final dio = Dio(
      BaseOptions(
        responseType: ResponseType.plain,
        connectTimeout: const Duration(seconds: 10),
        receiveTimeout: const Duration(seconds: 30),
      ),
    );
    try {
      final response = await dio.getUri<String>(uri);
      return response.data ?? '';
    } finally {
      dio.close();
    }
  }
}
