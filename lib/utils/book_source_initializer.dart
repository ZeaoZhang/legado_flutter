import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/models/book_source.dart';

/// 书源初始化器
///
/// 在应用启动时执行书源清理和初始化
class BookSourceInitializer {
  final BookSourceRepository _repository;

  BookSourceInitializer({required BookSourceRepository repository})
    : _repository = repository;

  /// 初始化书源
  ///
  /// 1. 清理无效的书源（例如 bookSourceUrl 格式错误）
  /// 2. 确保至少有一些可用的书源
  Future<void> initialize() async {
    AppLogger.instance.debug('[BookSourceInitializer] 开始初始化书源...');

    try {
      // 步骤1: 清理无效书源
      final cleanedCount = await _cleanInvalidSources();
      AppLogger.instance.debug(
        '[BookSourceInitializer] 清理了 $cleanedCount 个无效书源',
      );

      // 步骤2: 检查可用书源数量
      final enabledSources = await _repository.getEnabledBookSourceCount();
      AppLogger.instance.debug(
        '[BookSourceInitializer] 当前有 $enabledSources 个已启用的书源',
      );

      if (enabledSources == 0) {
        AppLogger.instance.debug('[BookSourceInitializer] ⚠️ 没有可用的书源！');
        AppLogger.instance.debug('[BookSourceInitializer] 💡 请通过"书源管理"页面导入书源');
      }

      AppLogger.instance.debug('[BookSourceInitializer] 初始化完成');
    } catch (e, stackTrace) {
      AppLogger.instance.debug('[BookSourceInitializer] 初始化失败: $e');
      AppLogger.instance.debug(
        '[BookSourceInitializer] Stack trace: $stackTrace',
      );
    }
  }

  /// 清理无效的书源
  ///
  /// 删除或禁用无效书源（例如 bookSourceUrl 格式错误）
  Future<int> _cleanInvalidSources() async {
    int cleanedCount = 0;

    try {
      final allSources = await _repository.getBookSourceValidationEntries();

      for (final source in allSources) {
        final issues = _checkSourceUrls(source.url);

        if (issues.isNotEmpty) {
          AppLogger.instance.debug(
            '[BookSourceInitializer] 发现无效书源: ${source.name}',
          );
          for (final issue in issues) {
            AppLogger.instance.debug('[BookSourceInitializer]   - $issue');
          }

          // 如果是示例/测试书源，直接删除
          if (_isTestSource(source.url, source.name, source.comment)) {
            await _repository.deleteBookSource(source.url);
            cleanedCount++;
            AppLogger.instance.debug('[BookSourceInitializer]   ✅ 已删除测试书源');
          } else {
            // Only invalid sources undergoing repair need their full rules.
            final fullSource = await _repository.getBookSourceByUrl(source.url);
            if (fullSource == null) continue;
            final updatedSource = _disableSource(fullSource, issues);
            await _repository.insertOrUpdateBookSource(updatedSource);
            cleanedCount++;
            AppLogger.instance.debug('[BookSourceInitializer]   ⚠️ 已禁用无效书源');
          }
        }
      }
    } catch (e) {
      AppLogger.instance.debug('[BookSourceInitializer] 清理过程出错: $e');
    }

    return cleanedCount;
  }

  /// 检查书源的URL配置
  List<String> _checkSourceUrls(String url) {
    final issues = <String>[];

    // 检查 bookSourceUrl 的有效性
    if (url.isNotEmpty) {
      if (!_isValidBaseUrl(url)) {
        issues.add('bookSourceUrl 格式无效');
      }
    }

    return issues;
  }

  /// 验证 baseUrl 是否有效
  bool _isValidBaseUrl(String url) {
    try {
      final uri = Uri.parse(url);
      // 必须有 scheme 和 host
      return uri.hasScheme && uri.host.isNotEmpty;
    } catch (e) {
      return false;
    }
  }

  /// 判断是否是测试/示例书源
  bool _isTestSource(
    String sourceUrl,
    String sourceName,
    String? sourceComment,
  ) {
    final name = sourceName.toLowerCase();
    final url = sourceUrl.toLowerCase();
    final comment = sourceComment?.toLowerCase() ?? '';

    return name.contains('示例') ||
        name.contains('测试') ||
        name.contains('sample') ||
        name.contains('test') ||
        url.contains('sample') ||
        url.contains('test') ||
        url.contains('example') ||
        url.contains('demo') ||
        comment.contains('示例') ||
        comment.contains('测试');
  }

  /// 禁用书源
  BookSource _disableSource(BookSource source, List<String> issues) {
    return BookSource(
      bookSourceUrl: source.bookSourceUrl,
      bookSourceName: source.bookSourceName,
      bookSourceGroup: source.bookSourceGroup,
      bookSourceType: source.bookSourceType,
      enabled: false, // 禁用
      enabledExplore: false,
      weight: source.weight,
      respondTime: source.respondTime,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
      bookSourceComment:
          '[已禁用] ${source.bookSourceComment ?? ""}\n原因: ${issues.join(", ")}',

      // 保留其他字段
      searchUrl: source.searchUrl,
      exploreUrl: null, // 移除有问题的exploreUrl
      ruleSearch: source.ruleSearch,
      ruleExplore: source.ruleExplore,
      ruleBookInfo: source.ruleBookInfo,
      ruleToc: source.ruleToc,
      ruleContent: source.ruleContent,
    );
  }
}
