/// 浏览器配置模型
///
/// 定义浏览器的各种配置选项
class BrowserConfig {
  /// 构造函数
  const BrowserConfig({
    this.enableJavaScript = true,
    this.enableDomStorage = true,
    this.enableCookies = true,
    this.userAgent,
    this.enableDesktopMode = false,
    this.enableAdBlock = false,
    this.enableResourceBlock = false,
    this.enableJsDebug = false,
    this.enableNetworkLog = false,
    this.enableConsoleLog = true,
    this.allowFileAccess = false,
    this.allowUniversalAccess = false,
    this.enableZoom = true,
    this.textZoom = 100,
  });

  /// 是否启用JavaScript
  final bool enableJavaScript;

  /// 是否启用DOM存储
  final bool enableDomStorage;

  /// 是否启用Cookie
  final bool enableCookies;

  /// 自定义UserAgent
  final String? userAgent;

  /// 是否启用桌面模式
  final bool enableDesktopMode;

  /// 是否启用广告拦截
  final bool enableAdBlock;

  /// 是否启用资源拦截
  final bool enableResourceBlock;

  /// 是否启用JavaScript调试
  final bool enableJsDebug;

  /// 是否启用网络日志
  final bool enableNetworkLog;

  /// 是否启用控制台日志
  final bool enableConsoleLog;

  /// 是否允许文件访问
  final bool allowFileAccess;

  /// 是否允许跨域访问
  final bool allowUniversalAccess;

  /// 是否启用缩放
  final bool enableZoom;

  /// 文字缩放比例 (50-200)
  final int textZoom;

  /// 默认桌面UserAgent
  static const String desktopUserAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36';

  /// 默认移动UserAgent
  static const String mobileUserAgent =
      'Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/120.0.0.0 Mobile Safari/537.36';

  /// 复制配置
  BrowserConfig copyWith({
    bool? enableJavaScript,
    bool? enableDomStorage,
    bool? enableCookies,
    String? userAgent,
    bool? enableDesktopMode,
    bool? enableAdBlock,
    bool? enableResourceBlock,
    bool? enableJsDebug,
    bool? enableNetworkLog,
    bool? enableConsoleLog,
    bool? allowFileAccess,
    bool? allowUniversalAccess,
    bool? enableZoom,
    int? textZoom,
  }) {
    return BrowserConfig(
      enableJavaScript: enableJavaScript ?? this.enableJavaScript,
      enableDomStorage: enableDomStorage ?? this.enableDomStorage,
      enableCookies: enableCookies ?? this.enableCookies,
      userAgent: userAgent ?? this.userAgent,
      enableDesktopMode: enableDesktopMode ?? this.enableDesktopMode,
      enableAdBlock: enableAdBlock ?? this.enableAdBlock,
      enableResourceBlock: enableResourceBlock ?? this.enableResourceBlock,
      enableJsDebug: enableJsDebug ?? this.enableJsDebug,
      enableNetworkLog: enableNetworkLog ?? this.enableNetworkLog,
      enableConsoleLog: enableConsoleLog ?? this.enableConsoleLog,
      allowFileAccess: allowFileAccess ?? this.allowFileAccess,
      allowUniversalAccess: allowUniversalAccess ?? this.allowUniversalAccess,
      enableZoom: enableZoom ?? this.enableZoom,
      textZoom: textZoom ?? this.textZoom,
    );
  }

  /// 获取当前的UserAgent
  String getEffectiveUserAgent() {
    if (userAgent != null && userAgent!.isNotEmpty) {
      return userAgent!;
    }
    return enableDesktopMode ? desktopUserAgent : mobileUserAgent;
  }

  @override
  String toString() {
    return 'BrowserConfig('
        'enableJavaScript: $enableJavaScript, '
        'enableDesktopMode: $enableDesktopMode, '
        'enableJsDebug: $enableJsDebug'
        ')';
  }
}
