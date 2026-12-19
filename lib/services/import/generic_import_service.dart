import 'dart:convert';
import 'package:dio/dio.dart';

/// 通用导入结果
class GenericImportResult {
  final bool success;
  final String message;
  final int totalCount;
  final int successCount;
  final int failedCount;
  final List<String> errors;

  GenericImportResult({
    required this.success,
    required this.message,
    this.totalCount = 0,
    this.successCount = 0,
    this.failedCount = 0,
    this.errors = const [],
  });
}

/// 通用导入服务
/// 提供从 URL 下载 JSON 并解析的通用功能
class GenericImportService {
  final Dio _dio;

  GenericImportService({Dio? dio}) : _dio = dio ?? Dio();

  /// 从 URL 下载 JSON 数据
  Future<dynamic> downloadJson(String url) async {
    try {
      final response = await _dio.get(
        url,
        options: Options(
          responseType: ResponseType.plain,
          followRedirects: true,
          validateStatus: (status) => status != null && status < 500,
        ),
      );

      if (response.statusCode == 200) {
        final String content = response.data.toString();

        // 尝试解析 JSON
        try {
          return jsonDecode(content);
        } catch (e) {
          throw Exception('JSON 解析失败: $e');
        }
      } else {
        throw Exception('下载失败，HTTP 状态码: ${response.statusCode}');
      }
    } on DioException catch (e) {
      if (e.type == DioExceptionType.connectionTimeout) {
        throw Exception('连接超时');
      } else if (e.type == DioExceptionType.receiveTimeout) {
        throw Exception('接收超时');
      } else {
        throw Exception('网络错误: ${e.message}');
      }
    } catch (e) {
      throw Exception('下载失败: $e');
    }
  }

  /// 从 URL 导入数据（通用方法）
  ///
  /// [url] 数据源 URL
  /// [parser] 解析函数，将 JSON 转换为数据模型
  /// [inserter] 插入函数，将数据模型保存到数据库
  /// [onProgress] 进度回调
  /// [mapTransformer] 可选的 Map 转换函数，在 parser 之前对每个 item 执行预处理
  Future<GenericImportResult> importFromUrl<T>({
    required String url,
    required T Function(Map<String, dynamic>) parser,
    required Future<void> Function(T) inserter,
    void Function(String)? onProgress,
    Map<String, dynamic> Function(Map<String, dynamic>)? mapTransformer,
  }) async {
    try {
      onProgress?.call('正在下载数据...');
      final dynamic data = await downloadJson(url);

      // 处理单个对象或数组
      List<dynamic> items;
      if (data is List) {
        items = data;
      } else if (data is Map<String, dynamic>) {
        items = [data];
      } else {
        throw Exception('不支持的数据格式');
      }

      if (items.isEmpty) {
        return GenericImportResult(success: false, message: '没有可导入的数据');
      }

      onProgress?.call('正在解析数据...');
      int successCount = 0;
      int failedCount = 0;
      List<String> errors = [];

      for (int i = 0; i < items.length; i++) {
        try {
          onProgress?.call('正在导入 ${i + 1}/${items.length}...');

          final item = items[i];
          if (item is! Map<String, dynamic>) {
            failedCount++;
            errors.add('项目 ${i + 1}: 数据格式错误');
            continue;
          }

          // 可选的预处理转换
          final transformedItem = mapTransformer != null
              ? mapTransformer(item)
              : item;

          // 解析并插入
          final model = parser(transformedItem);
          await inserter(model);
          successCount++;
        } catch (e) {
          failedCount++;
          errors.add('项目 ${i + 1}: $e');
        }
      }

      final success = successCount > 0;
      final message = success
          ? '成功导入 $successCount 项${failedCount > 0 ? "，失败 $failedCount 项" : ""}'
          : '导入失败';

      return GenericImportResult(
        success: success,
        message: message,
        totalCount: items.length,
        successCount: successCount,
        failedCount: failedCount,
        errors: errors,
      );
    } catch (e) {
      return GenericImportResult(
        success: false,
        message: '导入失败: $e',
        errors: [e.toString()],
      );
    }
  }
}
