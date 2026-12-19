import 'package:legado_ios/utils/logger.dart';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/repositories/http_tts_repository.dart';
import 'package:legado_ios/services/import/generic_import_service.dart';
import 'package:legado_ios/services/theme/theme_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/deep_link_handler_core.dart';

/// Deep link handler for Legado URL scheme
/// Supports: legado://import/bookSource?src={url}
class DeepLinkHandler {
  static const String scheme = DeepLinkHandlerCore.scheme;
  static const String importPath = 'import';

  /// Handle deep link URL
  static Future<void> handleDeepLink(BuildContext context, String url) async {
    try {
      final uri = Uri.tryParse(url);
      if (uri == null) {
        _showError(context, '无效的链接格式');
        return;
      }

      // Check if it's a legado:// URL
      if (uri.scheme != scheme) {
        _showError(context, '不支持的链接协议: ${uri.scheme}');
        return;
      }

      // Parse the path
      final pathSegments = uri.pathSegments;
      if (pathSegments.isEmpty) {
        _showError(context, '无效的链接路径');
        return;
      }

      final action = pathSegments.first;

      switch (action) {
        case 'import':
          await _handleImport(context, uri);
          break;
        case 'export':
          await _handleExport(context, uri);
          break;
        default:
          _showError(context, '未知的操作: $action');
      }
    } catch (e) {
      if (!context.mounted) return;
      _showError(context, '处理链接失败: $e');
    }
  }

  /// Handle import action
  static Future<void> _handleImport(BuildContext context, Uri uri) async {
    if (uri.pathSegments.length < 2) {
      _showError(context, '无效的导入链接');
      return;
    }

    final type = uri.pathSegments[1];

    switch (type) {
      case 'bookSource':
        await _handleBookSourceImport(context, uri);
        break;
      case 'rssSource':
        await _handleRssSourceImport(context, uri);
        break;
      case 'replaceRule':
        await _handleReplaceRuleImport(context, uri);
        break;
      case 'httpTTS':
        await _handleHttpTTSImport(context, uri);
        break;
      case 'theme':
        await _handleThemeImport(context, uri);
        break;
      default:
        _showError(context, '未知的导入类型: $type');
    }
  }

  /// Handle book source import
  static Future<void> _handleBookSourceImport(
    BuildContext context,
    Uri uri,
  ) async {
    final src = uri.queryParameters['src'];
    if (src == null || src.isEmpty) {
      _showError(context, '缺少书源地址参数 (src)');
      return;
    }

    try {
      // Get the import/export provider
      final provider = context.read<BookSourceImportExportProvider>();

      // Show loading
      _showLoading(context, '正在导入书源...');

      // Import from URL
      await provider.importFromUrl(src);
      if (!context.mounted) return;

      // Hide loading
      Navigator.of(context).pop();

      // Show result
      if (provider.lastResult != null) {
        if (provider.lastResult!.success) {
          _showSuccess(context, provider.lastResult!.message);
          // Navigate to source list to see imported sources
          context.goToSourceList();
        } else {
          _showError(context, provider.lastResult!.message);
        }
      }
    } catch (e) {
      if (!context.mounted) return;
      // Hide loading if still showing
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showError(context, '导入失败: $e');
    }
  }

  /// Handle export action
  static Future<void> _handleExport(BuildContext context, Uri uri) async {
    // Navigate to export page
    context.goToSourceImportExport(initialTab: 'export');
  }

  /// Show error message
  static void _showError(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        duration: const Duration(seconds: 5),
      ),
    );
  }

  /// Show success message
  static void _showSuccess(BuildContext context, String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.green,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  /// Show loading dialog
  static void _showLoading(BuildContext context, String message) {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        content: Row(
          children: [
            const CircularProgressIndicator(),
            const SizedBox(width: 16),
            Expanded(child: Text(message)),
          ],
        ),
      ),
    );
  }

  /// Parse legado URL and extract parameters
  static Map<String, String> parseUrl(String url) {
    return DeepLinkHandlerCore.parseUrl(url);
  }

  /// Generate legado URL for sharing
  static String generateImportUrl({
    required String type,
    required String sourceUrl,
  }) {
    return DeepLinkHandlerCore.generateImportUrl(
      type: type,
      sourceUrl: sourceUrl,
    );
  }

  /// Check if a URL is a valid legado deep link
  static bool isLegadoUrl(String url) {
    return DeepLinkHandlerCore.isLegadoUrl(url);
  }

  /// Handle RSS source import
  static Future<void> _handleRssSourceImport(
    BuildContext context,
    Uri uri,
  ) async {
    final src = uri.queryParameters['src'];
    if (src == null || src.isEmpty) {
      _showError(context, '缺少RSS源地址参数 (src)');
      return;
    }

    try {
      _showLoading(context, '正在导入RSS源...');

      // 导入 RSS 源，使用 mapTransformer 进行类型兼容转换
      await _importGeneric(
        context,
        src,
        'RSS源',
        (json) => RssSource.fromJson(json),
        (rssSource) async {
          final repo = RssSourceRepository.instance;
          await repo.insertOrUpdate(rssSource);
        },
        mapTransformer: RssSourceCompat.normalizeMapWithValues,
      );
    } catch (e) {
      if (!context.mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showError(context, '导入RSS源失败: $e');
    }
  }

  /// Handle replace rule import
  static Future<void> _handleReplaceRuleImport(
    BuildContext context,
    Uri uri,
  ) async {
    final src = uri.queryParameters['src'];
    if (src == null || src.isEmpty) {
      _showError(context, '缺少替换规则地址参数 (src)');
      return;
    }

    try {
      _showLoading(context, '正在导入替换规则...');

      // 导入替换规则
      await _importGeneric(
        context,
        src,
        '替换规则',
        (json) => ReplaceRule.fromJson(json),
        (rule) async {
          final repo = ReplaceRuleRepository.instance;
          await repo.insertOrUpdateRule(rule);
        },
      );
    } catch (e) {
      if (!context.mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showError(context, '导入替换规则失败: $e');
    }
  }

  /// Handle HTTP TTS import
  static Future<void> _handleHttpTTSImport(
    BuildContext context,
    Uri uri,
  ) async {
    final src = uri.queryParameters['src'];
    if (src == null || src.isEmpty) {
      _showError(context, '缺少HTTP TTS地址参数 (src)');
      return;
    }

    try {
      _showLoading(context, '正在导入HTTP TTS配置...');

      // 导入 HTTP TTS
      await _importGeneric(
        context,
        src,
        'HTTP TTS',
        (json) => HttpTTS.fromJson(json),
        (httpTTS) async {
          final repo = HttpTTSRepository.instance;
          await repo.insertOrUpdate(httpTTS);
        },
      );
    } catch (e) {
      if (!context.mounted) return;
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showError(context, '导入HTTP TTS配置失败: $e');
    }
  }

  /// Handle theme import
  static Future<void> _handleThemeImport(BuildContext context, Uri uri) async {
    final src = uri.queryParameters['src'];
    if (src == null || src.isEmpty) {
      _showError(context, '缺少主题地址参数 (src)');
      return;
    }

    try {
      _showLoading(context, '正在导入主题...');

      // 下载主题 JSON 数据
      final service = GenericImportService();
      final dynamic jsonData = await service.downloadJson(src);

      // 转换为 JSON 字符串
      String jsonString;
      if (jsonData is List || jsonData is Map) {
        // 使用 jsonEncode 正确序列化 JSON
        jsonString = jsonEncode(jsonData);
      } else {
        throw Exception('不支持的主题数据格式');
      }

      // 使用 ThemeService 导入主题
      final themeService = ThemeService.instance;
      final success = await themeService.importThemeFromJson(jsonString);
      if (!context.mounted) return;

      // Hide loading
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }

      // Show result
      if (success) {
        _showSuccess(context, '主题导入成功');
      } else {
        _showError(context, '主题导入失败：主题数据无效或格式错误');
      }
    } catch (e) {
      if (!context.mounted) return;
      // Hide loading if still showing
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      _showError(context, '导入主题失败: $e');
    }
  }

  /// 通用导入方法
  static Future<void> _importGeneric<T>(
    BuildContext context,
    String url,
    String typeName,
    T Function(Map<String, dynamic>) parser,
    Future<void> Function(T) inserter, {
    Map<String, dynamic> Function(Map<String, dynamic>)? mapTransformer,
  }) async {
    try {
      final service = GenericImportService();

      final result = await service.importFromUrl(
        url: url,
        parser: parser,
        inserter: inserter,
        onProgress: (message) {
          AppLogger.instance.debug('[$typeName Import] $message');
        },
        mapTransformer: mapTransformer,
      );
      if (!context.mounted) return;

      // Hide loading
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }

      // Show result
      if (result.success) {
        _showSuccess(context, result.message);
      } else {
        _showError(context, result.message);
      }
    } catch (e) {
      if (!context.mounted) rethrow;
      // Hide loading if still showing
      if (Navigator.of(context).canPop()) {
        Navigator.of(context).pop();
      }
      rethrow;
    }
  }
}
