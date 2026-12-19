import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:legado_ios/utils/logger.dart';

// Re-export QrErrorCorrectLevel for convenience
export 'package:qr_flutter/qr_flutter.dart' show QrErrorCorrectLevel;

/// QR code service for generating and parsing QR codes
/// Handles legado:// URL scheme for importing book sources, RSS sources, and replace rules
class QRCodeService {
  /// Generate QR code data for a given content
  /// Returns a widget that can be used to display the QR code
  Widget generateQRCode(
    String content, {
    double size = 200.0,
    Color foregroundColor = Colors.black,
    Color backgroundColor = Colors.white,
    int errorCorrectionLevel = QrErrorCorrectLevel.H,
    Uint8List? embeddedImage,
    double embeddedImageSize = 40.0,
  }) {
    try {
      return QrImageView(
        data: content,
        version: QrVersions.auto,
        size: size,
        backgroundColor: backgroundColor,
        eyeStyle: QrEyeStyle(
          eyeShape: QrEyeShape.square,
          color: foregroundColor,
        ),
        dataModuleStyle: QrDataModuleStyle(
          dataModuleShape: QrDataModuleShape.square,
          color: foregroundColor,
        ),
        errorCorrectionLevel: errorCorrectionLevel,
        embeddedImage: embeddedImage != null
            ? MemoryImage(embeddedImage)
            : null,
        embeddedImageStyle: embeddedImage != null
            ? QrEmbeddedImageStyle(
                size: Size(embeddedImageSize, embeddedImageSize),
              )
            : null,
      );
    } catch (e) {
      logError('生成二维码失败', e);
      return Container(
        width: size,
        height: size,
        color: Colors.grey[300],
        child: const Center(
          child: Icon(Icons.error_outline, color: Colors.red),
        ),
      );
    }
  }

  /// Parse QR code result and determine the action
  /// Returns a QRCodeResult object with the parsed data
  QRCodeResult parseQRCodeResult(String content) {
    try {
      logInfo('解析二维码内容: $content');

      // Check if it's a legado:// URL
      if (content.startsWith('legado://import/')) {
        return _parseLegadoUrl(content);
      }

      // Check if it's a regular URL
      final uri = Uri.tryParse(content);
      if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
        return QRCodeResult(
          type: QRCodeType.url,
          content: content,
          isValid: true,
        );
      }

      // Try to parse as JSON
      try {
        final json = jsonDecode(content);
        return _parseJsonContent(json, content);
      } catch (_) {
        // Not JSON, treat as plain text
      }

      // Plain text
      return QRCodeResult(
        type: QRCodeType.text,
        content: content,
        isValid: true,
      );
    } catch (e) {
      logError('解析二维码失败', e);
      return QRCodeResult(
        type: QRCodeType.unknown,
        content: content,
        isValid: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Parse legado:// URL scheme
  /// Format: legado://import/{type}?src={url}
  /// Types: bookSource, rssSource, replaceRule, textTocRule, httpTTS, theme, readConfig, dictRule
  QRCodeResult _parseLegadoUrl(String url) {
    try {
      final uri = Uri.parse(url);
      final path = uri.path;
      final src = uri.queryParameters['src'];

      if (src == null || src.isEmpty) {
        return QRCodeResult(
          type: QRCodeType.unknown,
          content: url,
          isValid: false,
          errorMessage: '缺少src参数',
        );
      }

      QRCodeType type;
      switch (path) {
        case '/import/bookSource':
          type = QRCodeType.bookSource;
          break;
        case '/import/rssSource':
          type = QRCodeType.rssSource;
          break;
        case '/import/replaceRule':
          type = QRCodeType.replaceRule;
          break;
        case '/import/textTocRule':
          type = QRCodeType.textTocRule;
          break;
        case '/import/httpTTS':
          type = QRCodeType.httpTts;
          break;
        case '/import/theme':
          type = QRCodeType.theme;
          break;
        case '/import/readConfig':
          type = QRCodeType.readConfig;
          break;
        case '/import/dictRule':
          type = QRCodeType.dictRule;
          break;
        default:
          return QRCodeResult(
            type: QRCodeType.unknown,
            content: url,
            isValid: false,
            errorMessage: '未知的导入类型: $path',
          );
      }

      return QRCodeResult(
        type: type,
        content: url,
        sourceUrl: src,
        isValid: true,
      );
    } catch (e) {
      logError('解析legado URL失败', e);
      return QRCodeResult(
        type: QRCodeType.unknown,
        content: url,
        isValid: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Parse JSON content to determine type
  QRCodeResult _parseJsonContent(dynamic json, String originalContent) {
    try {
      if (json is Map<String, dynamic>) {
        // Check if it's a book source
        if (json.containsKey('bookSourceUrl') ||
            json.containsKey('bookSourceName')) {
          return QRCodeResult(
            type: QRCodeType.bookSource,
            content: originalContent,
            jsonData: json,
            isValid: true,
          );
        }

        // Check if it's an RSS source
        if (json.containsKey('sourceUrl') &&
            (json.containsKey('sourceName') || json.containsKey('rssUrl'))) {
          return QRCodeResult(
            type: QRCodeType.rssSource,
            content: originalContent,
            jsonData: json,
            isValid: true,
          );
        }

        // Check if it's a replace rule
        if (json.containsKey('replacement') ||
            (json.containsKey('pattern') && json.containsKey('replacement'))) {
          return QRCodeResult(
            type: QRCodeType.replaceRule,
            content: originalContent,
            jsonData: json,
            isValid: true,
          );
        }
      } else if (json is List) {
        // Array of items - try to determine type from first item
        if (json.isNotEmpty && json.first is Map<String, dynamic>) {
          final first = json.first as Map<String, dynamic>;
          if (first.containsKey('bookSourceUrl')) {
            return QRCodeResult(
              type: QRCodeType.bookSource,
              content: originalContent,
              jsonData: {'items': json}, // Wrap list in a map
              isValid: true,
              isBatch: true,
            );
          }
        }
      }

      // Unknown JSON structure
      return QRCodeResult(
        type: QRCodeType.json,
        content: originalContent,
        jsonData: json,
        isValid: true,
      );
    } catch (e) {
      logError('解析JSON内容失败', e);
      return QRCodeResult(
        type: QRCodeType.unknown,
        content: originalContent,
        isValid: false,
        errorMessage: e.toString(),
      );
    }
  }

  /// Generate legado:// URL for importing book sources
  String generateBookSourceImportUrl(String sourceUrl) {
    return 'legado://import/bookSource?src=${Uri.encodeComponent(sourceUrl)}';
  }

  /// Generate legado:// URL for importing RSS sources
  String generateRssSourceImportUrl(String sourceUrl) {
    return 'legado://import/rssSource?src=${Uri.encodeComponent(sourceUrl)}';
  }

  /// Generate legado:// URL for importing replace rules
  String generateReplaceRuleImportUrl(String ruleUrl) {
    return 'legado://import/replaceRule?src=${Uri.encodeComponent(ruleUrl)}';
  }

  /// Generate legado:// URL for importing HTTP TTS
  String generateHttpTtsImportUrl(String ttsUrl) {
    return 'legado://import/httpTTS?src=${Uri.encodeComponent(ttsUrl)}';
  }

  /// Generate legado:// URL for importing theme
  String generateThemeImportUrl(String themeUrl) {
    return 'legado://import/theme?src=${Uri.encodeComponent(themeUrl)}';
  }

  /// Generate QR code for book source JSON
  String generateBookSourceJson(Map<String, dynamic> bookSource) {
    return jsonEncode(bookSource);
  }

  /// Generate QR code for multiple book sources
  String generateBookSourcesJson(List<Map<String, dynamic>> bookSources) {
    return jsonEncode(bookSources);
  }
}

/// QR code result type
enum QRCodeType {
  bookSource,
  rssSource,
  replaceRule,
  textTocRule,
  httpTts,
  theme,
  readConfig,
  dictRule,
  url,
  text,
  json,
  unknown,
}

/// QR code result data
class QRCodeResult {
  final QRCodeType type;
  final String content;
  final String? sourceUrl;
  final Map<String, dynamic>? jsonData;
  final bool isValid;
  final bool isBatch;
  final String? errorMessage;

  QRCodeResult({
    required this.type,
    required this.content,
    this.sourceUrl,
    this.jsonData,
    required this.isValid,
    this.isBatch = false,
    this.errorMessage,
  });

  String get typeDisplayName {
    switch (type) {
      case QRCodeType.bookSource:
        return isBatch ? '书源（批量）' : '书源';
      case QRCodeType.rssSource:
        return isBatch ? '订阅源（批量）' : '订阅源';
      case QRCodeType.replaceRule:
        return isBatch ? '替换规则（批量）' : '替换规则';
      case QRCodeType.textTocRule:
        return 'TXT目录规则';
      case QRCodeType.httpTts:
        return 'HTTP朗读';
      case QRCodeType.theme:
        return '主题';
      case QRCodeType.readConfig:
        return '阅读配置';
      case QRCodeType.dictRule:
        return '字典规则';
      case QRCodeType.url:
        return '网址';
      case QRCodeType.text:
        return '文本';
      case QRCodeType.json:
        return 'JSON数据';
      case QRCodeType.unknown:
        return '未知类型';
    }
  }

  IconData get typeIcon {
    switch (type) {
      case QRCodeType.bookSource:
        return Icons.library_books;
      case QRCodeType.rssSource:
        return Icons.rss_feed;
      case QRCodeType.replaceRule:
        return Icons.find_replace;
      case QRCodeType.httpTts:
        return Icons.record_voice_over;
      case QRCodeType.theme:
        return Icons.palette;
      case QRCodeType.url:
        return Icons.link;
      case QRCodeType.text:
        return Icons.text_fields;
      case QRCodeType.json:
        return Icons.data_object;
      default:
        return Icons.qr_code;
    }
  }

  bool get canImport {
    return isValid &&
        (type == QRCodeType.bookSource ||
            type == QRCodeType.rssSource ||
            type == QRCodeType.replaceRule ||
            type == QRCodeType.httpTts ||
            type == QRCodeType.theme);
  }
}
