/// 漫画阅读器导出文件
/// 统一管理所有漫画相关的导入
library;

// 配置
export 'config/manga_config.dart';

// 实体类
export 'entities/manga_chapter.dart';
export 'entities/manga_loading_state.dart';
export 'entities/manga_page.dart';

// 服务
export 'services/manga_image_service.dart';

// 状态管理
export 'providers/manga_provider.dart';

// 主页面
export 'manga_reader_page.dart';

// 组件
export 'widgets/manga_chapter_switcher.dart';
export 'widgets/manga_image_widget.dart';
export 'widgets/manga_page_indicator.dart';
export 'widgets/manga_settings_panel.dart';
