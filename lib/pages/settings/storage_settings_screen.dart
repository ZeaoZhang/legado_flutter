import 'package:flutter/widgets.dart';
import 'package:legado_ios/pages/book/cache/cache_settings_page.dart';

/// 设置和离线缓存的旧入口共用同一套下载与清理选项。
class StorageSettingsScreen extends StatelessWidget {
  const StorageSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const CacheSettingsPage(showCacheManager: true);
}
