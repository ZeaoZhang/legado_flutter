import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/utils/logger.dart';

/// RSS 源初始化器
///
/// 在应用启动时预热 RSS 源相关配置，确保 RSS 功能在进入页面前已完成基础准备。
class RssSourceInitializer {
  final RssSourceRepository _repository;

  RssSourceInitializer({required RssSourceRepository repository})
    : _repository = repository;

  /// 初始化 RSS 源配置
  Future<void> initialize() async {
    AppLogger.instance.debug('[RssSourceInitializer] 开始初始化 RSS 源...');

    try {
      final totalSources = await _repository.getSourceCount();
      final enabledSources = await _repository.getEnabledSourceCount();
      final groups = await _repository.getAllGroups();

      AppLogger.instance.debug(
        '[RssSourceInitializer] 已加载 RSS 源配置: 总数 $totalSources, 启用 $enabledSources, 分组 ${groups.length}',
      );
      AppLogger.instance.debug('[RssSourceInitializer] 初始化完成');
    } catch (e, stackTrace) {
      AppLogger.instance.debug('[RssSourceInitializer] 初始化失败: $e');
      AppLogger.instance.debug(
        '[RssSourceInitializer] Stack trace: $stackTrace',
      );
      rethrow;
    }
  }
}
