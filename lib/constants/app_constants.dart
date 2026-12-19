class BookType {
  static const int text = 0; // 文本类型
  static const int audio = 1; // 音频类型
  static const int image = 2; // 图片类型
  static const int local = 3; // 本地类型

  static const String localTag = 'local';
}

class PageAnim {
  static const int none = 0; // 无动画
  static const int cover = 1; // 覆盖
  static const int slide = 2; // 滑动
  static const int simulation = 3; // 仿真
  static const int scroll = 4; // 滚动
}

class ReadMode {
  static const int page = 0; // 分页模式
  static const int scroll = 1; // 滚动模式
}

class AppConstants {
  static const String appName = 'Legado iOS';
  static const String appVersion = '1.0.0';

  // 数据库名称
  static const String databaseName = 'legado.db';
  static const int databaseVersion = 1;

  // 默认配置
  static const String defaultTheme = 'light';
  static const int defaultFontSize = 18;
  static const double defaultLineSpacing = 1.5;
  static const double defaultParagraphSpacing = 10.0;

  // 文件路径
  static const String booksPath = 'books';
  static const String cachePath = 'cache';
  static const String sourcesPath = 'sources';
  static const String backupPath = 'backup';
}

class ApiConstants {
  // 与 legado Android 原版保持一致的超时配置
  // 参考: HttpHelper.kt:58-61
  static const Duration defaultTimeout = Duration(seconds: 15);
  static const Duration readTimeout = Duration(seconds: 60);
  static const Duration connectTimeout = Duration(seconds: 15);

  /// 默认请求头 - 与 legado Android 原版保持一致
  ///
  /// 原版只发送以下头部:
  /// - User-Agent (可由用户自定义)
  /// - Keep-Alive: 300
  /// - Connection: Keep-Alive
  /// - Cache-Control: no-cache
  ///
  /// 参考: HttpHelper.kt:70-81
  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36',
    'Keep-Alive': '300',
    'Connection': 'Keep-Alive',
    'Cache-Control': 'no-cache',
  };

  /// 反爬虫增强请求头 - 仅在启用 enableAntiCrawler 时使用
  ///
  /// 当书源需要更完整的浏览器指纹时，可以启用反爬虫增强
  /// 这些头部会由 AntiCrawlerHeaderBuilder 按需添加
  static const Map<String, String> antiCrawlerHeaders = {
    'Accept':
        'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8',
    'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
    'Accept-Encoding': 'gzip, deflate, br',
  };
}
