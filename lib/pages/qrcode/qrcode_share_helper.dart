import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/app_router.dart';

/// QR code share helper
/// Provides utility methods for sharing book sources, RSS sources, etc. via QR code
class QRCodeShareHelper {
  final QRCodeService _qrCodeService = QRCodeService();

  /// Share book source via QR code
  void shareBookSource(
    BuildContext context, {
    required Map<String, dynamic> bookSource,
  }) {
    try {
      final content = _qrCodeService.generateBookSourceJson(bookSource);
      final name = bookSource['bookSourceName'] ?? '未命名书源';

      context.goToQrcodeGenerator(
        content: content,
        title: '分享书源 - $name',
        type: QRCodeType.bookSource,
      );
    } catch (e) {
      logError('分享书源失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share multiple book sources via QR code
  void shareBookSources(
    BuildContext context, {
    required List<Map<String, dynamic>> bookSources,
  }) {
    try {
      final content = _qrCodeService.generateBookSourcesJson(bookSources);

      context.goToQrcodeGenerator(
        content: content,
        title: '分享书源 (${bookSources.length}个)',
        type: QRCodeType.bookSource,
      );
    } catch (e) {
      logError('分享书源失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share book source URL via QR code
  void shareBookSourceUrl(
    BuildContext context, {
    required String sourceUrl,
    String? sourceName,
  }) {
    try {
      final content = _qrCodeService.generateBookSourceImportUrl(sourceUrl);
      final title = sourceName != null ? '分享书源 - $sourceName' : '分享书源链接';

      context.goToQrcodeGenerator(
        content: content,
        title: title,
        type: QRCodeType.bookSource,
      );
    } catch (e) {
      logError('分享书源链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share RSS source via QR code
  void shareRssSource(
    BuildContext context, {
    required Map<String, dynamic> rssSource,
  }) {
    try {
      final content = jsonEncode(rssSource);
      final name = rssSource['sourceName'] ?? '未命名订阅源';

      context.goToQrcodeGenerator(
        content: content,
        title: '分享订阅源 - $name',
        type: QRCodeType.rssSource,
      );
    } catch (e) {
      logError('分享订阅源失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share RSS source URL via QR code
  void shareRssSourceUrl(
    BuildContext context, {
    required String sourceUrl,
    String? sourceName,
  }) {
    try {
      final content = _qrCodeService.generateRssSourceImportUrl(sourceUrl);
      final title = sourceName != null ? '分享订阅源 - $sourceName' : '分享订阅源链接';

      context.goToQrcodeGenerator(
        content: content,
        title: title,
        type: QRCodeType.rssSource,
      );
    } catch (e) {
      logError('分享订阅源链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share replace rule via QR code
  void shareReplaceRule(
    BuildContext context, {
    required Map<String, dynamic> replaceRule,
  }) {
    try {
      final content = jsonEncode(replaceRule);
      final name = replaceRule['name'] ?? '未命名规则';

      context.goToQrcodeGenerator(
        content: content,
        title: '分享替换规则 - $name',
        type: QRCodeType.replaceRule,
      );
    } catch (e) {
      logError('分享替换规则失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share replace rule URL via QR code
  void shareReplaceRuleUrl(
    BuildContext context, {
    required String ruleUrl,
    String? ruleName,
  }) {
    try {
      final content = _qrCodeService.generateReplaceRuleImportUrl(ruleUrl);
      final title = ruleName != null ? '分享替换规则 - $ruleName' : '分享替换规则链接';

      context.goToQrcodeGenerator(
        content: content,
        title: title,
        type: QRCodeType.replaceRule,
      );
    } catch (e) {
      logError('分享替换规则链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share HTTP TTS via QR code
  void shareHttpTts(
    BuildContext context, {
    required Map<String, dynamic> httpTts,
  }) {
    try {
      final content = jsonEncode(httpTts);
      final name = httpTts['name'] ?? '未命名朗读';

      context.goToQrcodeGenerator(
        content: content,
        title: '分享HTTP朗读 - $name',
        type: QRCodeType.httpTts,
      );
    } catch (e) {
      logError('分享HTTP朗读失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share HTTP TTS URL via QR code
  void shareHttpTtsUrl(
    BuildContext context, {
    required String ttsUrl,
    String? ttsName,
  }) {
    try {
      final content = _qrCodeService.generateHttpTtsImportUrl(ttsUrl);
      final title = ttsName != null ? '分享HTTP朗读 - $ttsName' : '分享HTTP朗读链接';

      context.goToQrcodeGenerator(
        content: content,
        title: title,
        type: QRCodeType.httpTts,
      );
    } catch (e) {
      logError('分享HTTP朗读链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share theme via QR code
  void shareTheme(BuildContext context, {required Map<String, dynamic> theme}) {
    try {
      final content = jsonEncode(theme);
      final name = theme['name'] ?? '未命名主题';

      context.goToQrcodeGenerator(
        content: content,
        title: '分享主题 - $name',
        type: QRCodeType.theme,
      );
    } catch (e) {
      logError('分享主题失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share theme URL via QR code
  void shareThemeUrl(
    BuildContext context, {
    required String themeUrl,
    String? themeName,
  }) {
    try {
      final content = _qrCodeService.generateThemeImportUrl(themeUrl);
      final title = themeName != null ? '分享主题 - $themeName' : '分享主题链接';

      context.goToQrcodeGenerator(
        content: content,
        title: title,
        type: QRCodeType.theme,
      );
    } catch (e) {
      logError('分享主题链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share plain text via QR code
  void shareText(
    BuildContext context, {
    required String text,
    String title = '分享文本',
  }) {
    try {
      context.goToQrcodeGenerator(
        content: text,
        title: title,
        type: QRCodeType.text,
      );
    } catch (e) {
      logError('分享文本失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Share URL via QR code
  void shareUrl(
    BuildContext context, {
    required String url,
    String title = '分享链接',
  }) {
    try {
      context.goToQrcodeGenerator(
        content: url,
        title: title,
        type: QRCodeType.url,
      );
    } catch (e) {
      logError('分享链接失败', e);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('生成二维码失败: $e')));
    }
  }

  /// Show QR code bottom sheet for quick sharing
  void showShareBottomSheet(
    BuildContext context, {
    required Map<String, dynamic> data,
    required String type,
  }) {
    showModalBottomSheet(
      context: context,
      builder: (context) => Container(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('分享方式', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 24),
            ListTile(
              leading: const Icon(Icons.qr_code),
              title: const Text('生成二维码'),
              onTap: () {
                Navigator.pop(context);
                switch (type) {
                  case 'bookSource':
                    shareBookSource(context, bookSource: data);
                    break;
                  case 'rssSource':
                    shareRssSource(context, rssSource: data);
                    break;
                  case 'replaceRule':
                    shareReplaceRule(context, replaceRule: data);
                    break;
                  case 'httpTts':
                    shareHttpTts(context, httpTts: data);
                    break;
                  case 'theme':
                    shareTheme(context, theme: data);
                    break;
                }
              },
            ),
            ListTile(
              leading: const Icon(Icons.link),
              title: const Text('生成链接二维码'),
              subtitle: const Text('使用legado://导入链接'),
              onTap: () {
                Navigator.pop(context);
                // This would require uploading the data to a server first
                // For now, we just generate a JSON QR code
                shareText(context, text: jsonEncode(data), title: '分享$type');
              },
            ),
          ],
        ),
      ),
    );
  }
}
