import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/http_tts_repository.dart';
import 'package:legado_ios/repositories/replace_rule_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/notification_service.dart';
import 'package:legado_ios/utils/logger.dart';

class ImportService {
  final BookSourceRepository _bookSourceRepository;
  final RssSourceRepository _rssSourceRepository;
  final ReplaceRuleRepository _replaceRuleRepository;
  final HttpTTSRepository _httpTtsRepository;
  final NotificationService _notificationService;

  ImportService({
    required BookSourceRepository bookSourceRepository,
    required RssSourceRepository rssSourceRepository,
    required ReplaceRuleRepository replaceRuleRepository,
    required HttpTTSRepository httpTtsRepository,
    required NotificationService notificationService,
  }) : _bookSourceRepository = bookSourceRepository,
       _rssSourceRepository = rssSourceRepository,
       _replaceRuleRepository = replaceRuleRepository,
       _httpTtsRepository = httpTtsRepository,
       _notificationService = notificationService;

  Future<void> importBookFromFile(String path) async {
    // ... (existing code)
  }

  Future<void> importFromUrl(Uri uri) async {
    if (uri.host != 'import' || uri.pathSegments.isEmpty) {
      return;
    }

    final type = uri.pathSegments.first;
    final src = uri.queryParameters['src'];

    if (src == null || src.isEmpty) {
      AppLogger.instance.debug('Import URL 缺少 src 参数: $uri');
      return;
    }

    switch (type) {
      case 'bookSource':
        await importBookSourceFromUrl(src);
        break;
      case 'rssSource':
        await importRssSourceFromUrl(src);
        break;
      case 'replaceRule':
        await importReplaceRuleFromUrl(src);
        break;
      case 'httpTts':
        await importHttpTtsFromUrl(src);
        break;
      case 'theme':
        await importThemeFromUrl(src);
        break;
      default:
        AppLogger.instance.debug('暂不支持的导入类型: $type');
    }
  }

  Future<void> importBookSourceFromUrl(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final bookSource = BookSource.fromJson(json);
        await _bookSourceRepository.insertOrUpdateBookSource(bookSource);
        AppLogger.instance.debug(
          'Successfully imported book source: ${bookSource.bookSourceName}',
        );
        _notificationService.showNotification(
          id: bookSource.bookSourceUrl.hashCode,
          title: '书源导入成功',
          body: '书源 "${bookSource.bookSourceName}" 已成功导入。',
        );
      } else {
        AppLogger.instance.debug(
          'Failed to download book source: ${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.instance.debug('Failed to import book source: $e');
    }
  }

  Future<void> importRssSourceFromUrl(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final rssSource = RssSource.fromJson(json);
        await _rssSourceRepository.insertOrUpdate(rssSource);
        AppLogger.instance.debug(
          'Successfully imported RSS source: ${rssSource.sourceName}',
        );
        _notificationService.showNotification(
          id: rssSource.sourceUrl.hashCode,
          title: 'RSS源导入成功',
          body: 'RSS源 "${rssSource.sourceName}" 已成功导入。',
        );
      } else {
        AppLogger.instance.debug(
          'Failed to download RSS source: ${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.instance.debug('Failed to import RSS source: $e');
    }
  }

  Future<void> importReplaceRuleFromUrl(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final replaceRule = ReplaceRule.fromJson(json);
        await _replaceRuleRepository.insertOrUpdateRule(replaceRule);
        AppLogger.instance.debug(
          'Successfully imported replace rule: ${replaceRule.name}',
        );
        _notificationService.showNotification(
          id: replaceRule.id,
          title: '替换规则导入成功',
          body: '替换规则 "${replaceRule.name}" 已成功导入。',
        );
      } else {
        AppLogger.instance.debug(
          'Failed to download replace rule: ${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.instance.debug('Failed to import replace rule: $e');
    }
  }

  Future<void> importHttpTtsFromUrl(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        final httpTts = HttpTTS.fromJson(json);
        await _httpTtsRepository.insertOrUpdate(httpTts);
        AppLogger.instance.debug(
          'Successfully imported HTTP TTS: ${httpTts.name}',
        );
        _notificationService.showNotification(
          id: httpTts.id,
          title: 'HTTP TTS导入成功',
          body: 'HTTP TTS "${httpTts.name}" 已成功导入。',
        );
      } else {
        AppLogger.instance.debug(
          'Failed to download HTTP TTS: ${response.statusCode}',
        );
      }
    } catch (e) {
      AppLogger.instance.debug('Failed to import HTTP TTS: $e');
    }
  }

  Future<void> importThemeFromUrl(String url) async {
    try {
      final response = await http.get(Uri.parse(url));
      if (response.statusCode != 200) {
        AppLogger.instance.debug(
          'Failed to download theme config: ${response.statusCode}',
        );
        return;
      }

      final data = jsonDecode(response.body);
      final importedThemes = <CustomTheme>[];

      void addTheme(Map<String, dynamic> json) {
        final theme = CustomTheme.fromJson(json);
        importedThemes.add(theme);
      }

      if (data is List) {
        for (final item in data) {
          if (item is Map<String, dynamic>) {
            addTheme(item);
          }
        }
      } else if (data is Map<String, dynamic>) {
        addTheme(data);
      } else {
        AppLogger.instance.debug(
          'Unsupported theme data format: ${data.runtimeType}',
        );
        return;
      }

      if (importedThemes.isEmpty) {
        AppLogger.instance.debug('No valid themes found in imported data');
        return;
      }

      final prefs = await SharedPreferences.getInstance();
      final existingJson = prefs.getString('custom_themes');
      final existingThemes = <CustomTheme>[];
      if (existingJson != null && existingJson.isNotEmpty) {
        final existingData = jsonDecode(existingJson);
        if (existingData is List) {
          for (final item in existingData) {
            if (item is Map<String, dynamic>) {
              existingThemes.add(CustomTheme.fromJson(item));
            }
          }
        }
      }

      final mergedThemes = <String, CustomTheme>{
        for (final theme in existingThemes) theme.id: theme,
      };
      for (final theme in importedThemes) {
        mergedThemes[theme.id] = theme;
      }

      final themesJson = jsonEncode(
        mergedThemes.values.map((theme) => theme.toJson()).toList(),
      );
      await prefs.setString('custom_themes', themesJson);

      final body = importedThemes.length == 1
          ? '主题 "${importedThemes.first.name}" 已成功导入。'
          : '共导入 ${importedThemes.length} 个主题。';

      _notificationService.showNotification(
        id: DateTime.now().millisecondsSinceEpoch,
        title: '主题导入成功',
        body: body,
      );
      AppLogger.instance.debug(
        'Successfully imported ${importedThemes.length} custom themes',
      );
    } catch (e) {
      AppLogger.instance.debug('Failed to import themes: $e');
    }
  }
}
