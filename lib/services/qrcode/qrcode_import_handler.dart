import 'dart:convert';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/http_tts_repository.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/utils/book_source_rule_validator.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// QR code import handler
/// Handles importing content from scanned QR codes
class QRCodeImportHandler {
  final QRCodeService _qrCodeService = QRCodeService();
  final Dio _dio = Dio();

  final BookSourceRepository? _bookSourceRepository;
  final RssSourceRepository? _rssSourceRepository;
  final ReplaceRuleRepository? _replaceRuleRepository;
  final HttpTTSRepository? _httpTTSRepository;

  QRCodeImportHandler({
    BookSourceRepository? bookSourceRepository,
    RssSourceRepository? rssSourceRepository,
    ReplaceRuleRepository? replaceRuleRepository,
    HttpTTSRepository? httpTTSRepository,
  }) : _bookSourceRepository = bookSourceRepository,
       _rssSourceRepository = rssSourceRepository,
       _replaceRuleRepository = replaceRuleRepository,
       _httpTTSRepository = httpTTSRepository;

  /// Handle QR code import
  /// Returns true if import was successful
  Future<QRCodeImportResult> handleImport(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      logInfo('处理二维码导入: ${qrResult.type}');

      switch (qrResult.type) {
        case QRCodeType.bookSource:
          return await _importBookSource(context, qrResult);

        case QRCodeType.rssSource:
          return await _importRssSource(context, qrResult);

        case QRCodeType.replaceRule:
          return await _importReplaceRule(context, qrResult);

        case QRCodeType.httpTts:
          return await _importHttpTts(context, qrResult);

        case QRCodeType.theme:
          return await _importTheme(context, qrResult);

        case QRCodeType.url:
          return await _importFromUrl(context, qrResult);

        default:
          return QRCodeImportResult(
            success: false,
            message: '不支持的导入类型: ${qrResult.typeDisplayName}',
          );
      }
    } catch (e) {
      logError('处理二维码导入失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import book source
  Future<QRCodeImportResult> _importBookSource(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      List<Map<String, dynamic>> sources = [];

      // Parse from JSON data
      if (qrResult.jsonData != null) {
        if (qrResult.jsonData is Map<String, dynamic>) {
          sources.add(qrResult.jsonData as Map<String, dynamic>);
        } else if (qrResult.jsonData is List) {
          sources = (qrResult.jsonData as List).cast<Map<String, dynamic>>();
        }
      }
      // Parse from URL
      else if (qrResult.sourceUrl != null) {
        final data = await _fetchJsonFromUrl(qrResult.sourceUrl!);
        if (data is Map<String, dynamic>) {
          sources.add(data);
        } else if (data is List) {
          sources = data.cast<Map<String, dynamic>>();
        }
      }
      // Parse from content
      else {
        final data = jsonDecode(qrResult.content);
        if (data is Map<String, dynamic>) {
          sources.add(data);
        } else if (data is List) {
          sources = data.cast<Map<String, dynamic>>();
        }
      }

      if (sources.isEmpty) {
        return QRCodeImportResult(success: false, message: '未找到有效的书源数据');
      }

      // Show import confirmation dialog
      if (!context.mounted) {
        return QRCodeImportResult(success: false, message: '上下文已失效');
      }

      final confirmed = await _showImportConfirmDialog(
        context,
        title: '导入书源',
        message: '确定要导入 ${sources.length} 个书源吗？',
        items: sources
            .map((s) => (s['bookSourceName'] ?? '未命名') as String)
            .toList(),
      );

      if (!confirmed) {
        return QRCodeImportResult(
          success: false,
          message: '用户取消导入',
          cancelled: true,
        );
      }

      // Import sources（批量导入，只触发一次变更通知）
      int successCount = 0;
      final ruleWarnings = <String>[];
      final bookSourceRepo = _bookSourceRepository;
      if (bookSourceRepo != null) {
        final sourcesToImport = <BookSource>[];
        for (final sourceJson in sources) {
          try {
            final source = BookSource.fromJson(sourceJson);
            final issues = BookSourceRuleValidator.validateSource(source);
            if (issues.isNotEmpty) {
              final name = source.bookSourceName.isNotEmpty
                  ? source.bookSourceName
                  : source.bookSourceUrl;
              final warningMessage = '书源 "$name" 规则校验提示: ${issues.join('；')}';
              ruleWarnings.add(warningMessage);
              logInfo(warningMessage);
            }
            sourcesToImport.add(source);
          } catch (e) {
            logError('解析书源失败: ${sourceJson['bookSourceName']}', e);
          }
        }

        if (sourcesToImport.isEmpty) {
          return QRCodeImportResult(
            success: false,
            message: '未找到有效的书源数据',
            importedCount: 0,
            totalCount: sources.length,
          );
        }

        if (sourcesToImport.isNotEmpty) {
          try {
            await bookSourceRepo.insertOrUpdateBookSources(sourcesToImport);
            successCount = sourcesToImport.length;
          } catch (e) {
            // 批量导入失败，回退到单个导入
            logError('批量导入失败，尝试逐个导入', e);
            for (final source in sourcesToImport) {
              try {
                await bookSourceRepo.insertOrUpdateBookSource(source);
                successCount++;
              } catch (e) {
                logError('导入书源失败: ${source.bookSourceName}', e);
              }
            }
          }
        }
      } else {
        logError('BookSourceRepository not available, cannot import');
      }

      final totalCount = sources.length;
      final failedCount = totalCount - successCount;

      var message = '成功导入 $successCount/$totalCount 个书源';
      if (failedCount > 0) {
        message += '，$failedCount 个失败';
      }
      if (ruleWarnings.isNotEmpty) {
        message += '（含${ruleWarnings.length}个规则校验提示）';
      }

      return QRCodeImportResult(
        success: successCount > 0,
        message: message,
        importedCount: successCount,
        totalCount: totalCount,
      );
    } catch (e) {
      logError('导入书源失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import RSS source
  Future<QRCodeImportResult> _importRssSource(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      List<Map<String, dynamic>> sources = [];

      // Parse from JSON data
      if (qrResult.jsonData != null) {
        if (qrResult.jsonData is Map<String, dynamic>) {
          sources.add(qrResult.jsonData as Map<String, dynamic>);
        } else if (qrResult.jsonData is List) {
          sources = (qrResult.jsonData as List).cast<Map<String, dynamic>>();
        }
      }
      // Parse from URL
      else if (qrResult.sourceUrl != null) {
        final data = await _fetchJsonFromUrl(qrResult.sourceUrl!);
        if (data is Map<String, dynamic>) {
          sources.add(data);
        } else if (data is List) {
          sources = data.cast<Map<String, dynamic>>();
        }
      }

      if (sources.isEmpty) {
        return QRCodeImportResult(success: false, message: '未找到有效的订阅源数据');
      }

      // Show import confirmation dialog
      if (!context.mounted) {
        return QRCodeImportResult(success: false, message: '上下文已失效');
      }

      final confirmed = await _showImportConfirmDialog(
        context,
        title: '导入订阅源',
        message: '确定要导入 ${sources.length} 个订阅源吗？',
        items: sources
            .map((s) => (s['sourceName'] ?? '未命名') as String)
            .toList(),
      );

      if (!confirmed) {
        return QRCodeImportResult(
          success: false,
          message: '用户取消导入',
          cancelled: true,
        );
      }

      // Import RSS sources to database
      int successCount = 0;
      final rssSourceRepo = _rssSourceRepository;
      if (rssSourceRepo != null) {
        for (final sourceJson in sources) {
          try {
            final source = RssSource.fromJson(sourceJson);
            await rssSourceRepo.insertOrUpdate(source);
            successCount++;
          } catch (e) {
            logError('导入订阅源失败: ${sourceJson['sourceName']}', e);
          }
        }
      } else {
        logError('RssSourceRepository not available, cannot import');
      }

      return QRCodeImportResult(
        success: successCount > 0,
        message: '成功导入 $successCount/${sources.length} 个订阅源',
        importedCount: successCount,
        totalCount: sources.length,
      );
    } catch (e) {
      logError('导入订阅源失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import replace rule
  Future<QRCodeImportResult> _importReplaceRule(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      List<Map<String, dynamic>> rules = [];

      // Parse from JSON data
      if (qrResult.jsonData != null) {
        if (qrResult.jsonData is Map<String, dynamic>) {
          rules.add(qrResult.jsonData as Map<String, dynamic>);
        } else if (qrResult.jsonData is List) {
          rules = (qrResult.jsonData as List).cast<Map<String, dynamic>>();
        }
      }
      // Parse from URL
      else if (qrResult.sourceUrl != null) {
        final data = await _fetchJsonFromUrl(qrResult.sourceUrl!);
        if (data is Map<String, dynamic>) {
          rules.add(data);
        } else if (data is List) {
          rules = data.cast<Map<String, dynamic>>();
        }
      }

      if (rules.isEmpty) {
        return QRCodeImportResult(success: false, message: '未找到有效的替换规则数据');
      }

      // Show import confirmation dialog
      if (!context.mounted) {
        return QRCodeImportResult(success: false, message: '上下文已失效');
      }

      final confirmed = await _showImportConfirmDialog(
        context,
        title: '导入替换规则',
        message: '确定要导入 ${rules.length} 个替换规则吗？',
        items: rules.map((r) => (r['name'] ?? '未命名') as String).toList(),
      );

      if (!confirmed) {
        return QRCodeImportResult(
          success: false,
          message: '用户取消导入',
          cancelled: true,
        );
      }

      // Import replace rules to database
      int successCount = 0;
      final replaceRuleRepo = _replaceRuleRepository;
      if (replaceRuleRepo != null) {
        for (final ruleJson in rules) {
          try {
            final rule = ReplaceRule.fromJson(ruleJson);
            await replaceRuleRepo.insertOrUpdateRule(rule);
            successCount++;
          } catch (e) {
            logError('导入替换规则失败: ${ruleJson['name']}', e);
          }
        }
      } else {
        logError('ReplaceRuleRepository not available, cannot import');
      }

      return QRCodeImportResult(
        success: successCount > 0,
        message: '成功导入 $successCount/${rules.length} 个替换规则',
        importedCount: successCount,
        totalCount: rules.length,
      );
    } catch (e) {
      logError('导入替换规则失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import HTTP TTS
  Future<QRCodeImportResult> _importHttpTts(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      logInfo('开始导入 HTTP TTS');

      // 获取 HTTP TTS 数据
      List<Map<String, dynamic>> ttsConfigs = [];

      if (qrResult.jsonData != null) {
        if (qrResult.jsonData is List) {
          ttsConfigs = (qrResult.jsonData as List).cast<Map<String, dynamic>>();
        } else if (qrResult.jsonData is Map<String, dynamic>) {
          ttsConfigs.add(qrResult.jsonData!);
        }
      } else if (qrResult.sourceUrl != null) {
        final data = await _fetchJsonFromUrl(qrResult.sourceUrl!);
        if (data is Map<String, dynamic>) {
          ttsConfigs.add(data);
        } else if (data is List) {
          ttsConfigs = data.cast<Map<String, dynamic>>();
        }
      }

      if (ttsConfigs.isEmpty) {
        return QRCodeImportResult(
          success: false,
          message: '未找到有效的 HTTP TTS 数据',
        );
      }

      // 显示确认对话框
      if (!context.mounted) {
        return QRCodeImportResult(success: false, message: '上下文已失效');
      }

      final confirmed = await _showImportConfirmDialog(
        context,
        title: '导入 HTTP 朗读',
        message: '确定要导入 ${ttsConfigs.length} 个 HTTP 朗读配置吗？',
        items: ttsConfigs.map((t) => (t['name'] ?? '未命名') as String).toList(),
      );

      if (!confirmed) {
        return QRCodeImportResult(
          success: false,
          message: '用户取消导入',
          cancelled: true,
        );
      }

      // 导入到数据库
      int successCount = 0;
      final httpTTSRepo = _httpTTSRepository ?? HttpTTSRepository.instance;
      for (final ttsJson in ttsConfigs) {
        try {
          final tts = HttpTTS.fromJson(ttsJson);
          await httpTTSRepo.insertOrUpdate(tts);
          successCount++;
        } catch (e) {
          logError('导入 HTTP TTS 失败: ${ttsJson['name']}', e);
        }
      }

      return QRCodeImportResult(
        success: successCount > 0,
        message: '成功导入 $successCount/${ttsConfigs.length} 个 HTTP 朗读配置',
        importedCount: successCount,
        totalCount: ttsConfigs.length,
      );
    } catch (e) {
      logError('导入 HTTP TTS 失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import theme
  Future<QRCodeImportResult> _importTheme(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      logInfo('开始导入主题');

      // 获取主题数据
      List<Map<String, dynamic>> themes = [];

      if (qrResult.jsonData != null) {
        if (qrResult.jsonData is List) {
          themes = (qrResult.jsonData as List).cast<Map<String, dynamic>>();
        } else if (qrResult.jsonData is Map<String, dynamic>) {
          themes.add(qrResult.jsonData!);
        }
      } else if (qrResult.sourceUrl != null) {
        final data = await _fetchJsonFromUrl(qrResult.sourceUrl!);
        if (data is Map<String, dynamic>) {
          themes.add(data);
        } else if (data is List) {
          themes = data.cast<Map<String, dynamic>>();
        }
      }

      if (themes.isEmpty) {
        return QRCodeImportResult(success: false, message: '未找到有效的主题数据');
      }

      // 显示确认对话框
      if (!context.mounted) {
        return QRCodeImportResult(success: false, message: '上下文已失效');
      }

      final confirmed = await _showImportConfirmDialog(
        context,
        title: '导入主题',
        message: '确定要导入 ${themes.length} 个主题吗？',
        items: themes.map((t) => (t['name'] ?? '未命名') as String).toList(),
      );

      if (!confirmed) {
        return QRCodeImportResult(
          success: false,
          message: '用户取消导入',
          cancelled: true,
        );
      }

      // 保存到 SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      final existingJson = prefs.getString('custom_themes') ?? '[]';
      final existingThemes = (jsonDecode(existingJson) as List)
          .map((e) => e as Map<String, dynamic>)
          .toList();

      int successCount = 0;
      for (final themeJson in themes) {
        try {
          final theme = CustomTheme.fromJson(themeJson);
          // 检查是否已存在，如果存在则更新
          final existingIndex = existingThemes.indexWhere(
            (t) => t['id'] == theme.id,
          );
          if (existingIndex >= 0) {
            existingThemes[existingIndex] = theme.toJson();
          } else {
            existingThemes.add(theme.toJson());
          }
          successCount++;
        } catch (e) {
          logError('导入主题失败: ${themeJson['name']}', e);
        }
      }

      // 保存更新后的主题列表
      await prefs.setString('custom_themes', jsonEncode(existingThemes));

      return QRCodeImportResult(
        success: successCount > 0,
        message: '成功导入 $successCount/${themes.length} 个主题',
        importedCount: successCount,
        totalCount: themes.length,
      );
    } catch (e) {
      logError('导入主题失败', e);
      return QRCodeImportResult(success: false, message: '导入失败: $e');
    }
  }

  /// Import from URL
  Future<QRCodeImportResult> _importFromUrl(
    BuildContext context,
    QRCodeResult qrResult,
  ) async {
    try {
      // Try to determine type from URL content
      final data = await _fetchJsonFromUrl(qrResult.content);

      if (!context.mounted) {
        return QRCodeImportResult(
          success: false,
          message: 'Context is no longer valid',
        );
      }

      // Re-parse as JSON and handle
      final newResult = _qrCodeService.parseQRCodeResult(jsonEncode(data));
      return await handleImport(context, newResult);
    } catch (e) {
      logError('从URL导入失败', e);
      return QRCodeImportResult(success: false, message: '无法识别URL内容类型');
    }
  }

  /// Fetch JSON from URL
  Future<dynamic> _fetchJsonFromUrl(String url) async {
    try {
      logInfo('从URL获取数据: $url');

      final response = await _dio.get(url);

      if (response.statusCode == 200) {
        if (response.data is String) {
          return jsonDecode(response.data);
        }
        return response.data;
      } else {
        throw Exception('HTTP ${response.statusCode}');
      }
    } catch (e) {
      logError('从URL获取数据失败', e);
      rethrow;
    }
  }

  /// Show import confirmation dialog
  Future<bool> _showImportConfirmDialog(
    BuildContext context, {
    required String title,
    required String message,
    List<String>? items,
  }) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(message),
              if (items != null && items.isNotEmpty) ...[
                const SizedBox(height: 16),
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: items.length > 5 ? 5 : items.length,
                    itemBuilder: (context, index) {
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const Icon(Icons.check_circle_outline, size: 16),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                items[index],
                                style: const TextStyle(fontSize: 13),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                if (items.length > 5)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      '...还有 ${items.length - 5} 项',
                      style: TextStyle(fontSize: 12, color: Colors.grey[600]),
                    ),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('导入'),
          ),
        ],
      ),
    );

    return result ?? false;
  }
}

/// QR code import result
class QRCodeImportResult {
  final bool success;
  final String message;
  final bool cancelled;
  final int? importedCount;
  final int? totalCount;

  QRCodeImportResult({
    required this.success,
    required this.message,
    this.cancelled = false,
    this.importedCount,
    this.totalCount,
  });

  bool get hasPartialSuccess =>
      importedCount != null &&
      totalCount != null &&
      importedCount! > 0 &&
      importedCount! < totalCount!;
}
