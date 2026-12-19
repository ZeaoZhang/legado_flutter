import 'dart:math' as math;

import 'package:legado_ios/utils/logger.dart';

/// 浏览器配置文件
///
/// 定义浏览器的完整指纹信息,包括版本、平台、架构等
/// 确保所有头部信息的一致性
class BrowserProfile {
  /// 浏览器名称 (Chrome, Firefox, Safari, Edge)
  final String name;

  /// 浏览器版本 (e.g., "120.0.0.0")
  final String version;

  /// 平台 (Windows, macOS, Linux, Android, iOS)
  final String platform;

  /// 架构 (x86, x64, arm64)
  final String architecture;

  const BrowserProfile({
    required this.name,
    required this.version,
    required this.platform,
    required this.architecture,
  });

  /// 生成完整的 User-Agent 字符串
  String get userAgent {
    switch (name) {
      case 'Chrome':
        return _buildChromeUA();
      case 'Firefox':
        return _buildFirefoxUA();
      case 'Safari':
        return _buildSafariUA();
      case 'Edge':
        return _buildEdgeUA();
      default:
        return _buildChromeUA(); // 默认使用Chrome
    }
  }

  /// 生成 Sec-Ch-Ua 头部
  /// 格式: "Chromium";v="120", "Google Chrome";v="120", "Not:A-Brand";v="99"
  String get secChUa {
    switch (name) {
      case 'Chrome':
        final majorVersion = version.split('.').first;
        return '"Chromium";v="$majorVersion", "Google Chrome";v="$majorVersion", "Not:A-Brand";v="99"';
      case 'Edge':
        final majorVersion = version.split('.').first;
        return '"Chromium";v="$majorVersion", "Microsoft Edge";v="$majorVersion", "Not:A-Brand";v="99"';
      case 'Firefox':
      case 'Safari':
        // Firefox 和 Safari 不发送 Sec-Ch-Ua 头部
        return '';
      default:
        final majorVersion = version.split('.').first;
        return '"Chromium";v="$majorVersion", "Google Chrome";v="$majorVersion", "Not:A-Brand";v="99"';
    }
  }

  /// 生成 Sec-Ch-Ua-Platform 头部
  String get secChUaPlatform {
    switch (platform) {
      case 'Windows':
        return 'Windows';
      case 'macOS':
        return 'macOS';
      case 'Linux':
        return 'Linux';
      case 'Android':
        return 'Android';
      case 'iOS':
        return 'iOS';
      default:
        return 'Unknown';
    }
  }

  /// 是否为移动端
  bool get isMobile {
    return platform == 'Android' || platform == 'iOS';
  }

  String _buildChromeUA() {
    switch (platform) {
      case 'Windows':
        return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Safari/537.36';
      case 'macOS':
        return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Safari/537.36';
      case 'Linux':
        return 'Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Safari/537.36';
      case 'Android':
        return 'Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Mobile Safari/537.36';
      default:
        return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Safari/537.36';
    }
  }

  String _buildFirefoxUA() {
    final majorVersion = version.split('.').first;
    switch (platform) {
      case 'Windows':
        return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:$majorVersion.0) Gecko/20100101 Firefox/$majorVersion.0';
      case 'macOS':
        return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:$majorVersion.0) Gecko/20100101 Firefox/$majorVersion.0';
      case 'Linux':
        return 'Mozilla/5.0 (X11; Linux x86_64; rv:$majorVersion.0) Gecko/20100101 Firefox/$majorVersion.0';
      default:
        return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:$majorVersion.0) Gecko/20100101 Firefox/$majorVersion.0';
    }
  }

  String _buildSafariUA() {
    if (platform == 'macOS') {
      return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/$version Safari/605.1.15';
    } else if (platform == 'iOS') {
      return 'Mozilla/5.0 (iPhone; CPU iPhone OS 17_1 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/$version Mobile/15E148 Safari/604.1';
    }
    return 'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/$version Safari/605.1.15';
  }

  String _buildEdgeUA() {
    return 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/$version Safari/537.36 Edg/$version';
  }

  @override
  String toString() {
    return 'BrowserProfile(name: $name, version: $version, platform: $platform, arch: $architecture)';
  }
}

/// 反爬虫请求头构建器
///
/// 职责:
/// 1. 生成完整的现代浏览器请求头指纹
/// 2. 确保 Sec-Ch-Ua 与 User-Agent 的一致性
/// 3. 智能推断 Referer 和 Sec-Fetch-* 头部
/// 4. 根据 URL 类型选择合适的 Accept 头部
class AntiCrawlerHeaderBuilder {
  static final math.Random _random = math.Random();

  /// 浏览器配置池
  ///
  /// 与 UserAgentRotator 保持同步,确保指纹一致性
  static final List<BrowserProfile> _profiles = const [
    // Chrome on Windows
    BrowserProfile(
      name: 'Chrome',
      version: '120.0.0.0',
      platform: 'Windows',
      architecture: 'x64',
    ),
    BrowserProfile(
      name: 'Chrome',
      version: '119.0.0.0',
      platform: 'Windows',
      architecture: 'x64',
    ),
    BrowserProfile(
      name: 'Chrome',
      version: '118.0.0.0',
      platform: 'Windows',
      architecture: 'x64',
    ),

    // Chrome on macOS
    BrowserProfile(
      name: 'Chrome',
      version: '120.0.0.0',
      platform: 'macOS',
      architecture: 'x64',
    ),

    // Safari on macOS
    BrowserProfile(
      name: 'Safari',
      version: '17.1',
      platform: 'macOS',
      architecture: 'x64',
    ),

    // Firefox on Windows
    BrowserProfile(
      name: 'Firefox',
      version: '121.0',
      platform: 'Windows',
      architecture: 'x64',
    ),
    BrowserProfile(
      name: 'Firefox',
      version: '120.0',
      platform: 'Windows',
      architecture: 'x64',
    ),

    // Chrome on Linux
    BrowserProfile(
      name: 'Chrome',
      version: '120.0.0.0',
      platform: 'Linux',
      architecture: 'x64',
    ),

    // Firefox on Linux
    BrowserProfile(
      name: 'Firefox',
      version: '121.0',
      platform: 'Linux',
      architecture: 'x64',
    ),

    // Mobile (仅用于特殊情况)
    BrowserProfile(
      name: 'Chrome',
      version: '120.0.0.0',
      platform: 'Android',
      architecture: 'arm64',
    ),
  ];

  /// 获取默认浏览器配置 (Windows Chrome 120)
  static BrowserProfile get defaultProfile => _profiles[0];

  /// 获取随机浏览器配置
  static BrowserProfile getRandomProfile() {
    return _profiles[_random.nextInt(_profiles.length)];
  }

  /// 根据自定义 User-Agent 推断浏览器配置
  ///
  /// 如果无法推断,返回默认配置
  static BrowserProfile inferProfileFromUserAgent(String userAgent) {
    final ua = userAgent.toLowerCase();

    // 检测浏览器类型和版本
    if (ua.contains('chrome/')) {
      final versionMatch = RegExp(
        r'chrome/(\d+\.\d+\.\d+\.\d+)',
      ).firstMatch(ua);
      final version = versionMatch?.group(1) ?? '120.0.0.0';

      if (ua.contains('android')) {
        return BrowserProfile(
          name: 'Chrome',
          version: version,
          platform: 'Android',
          architecture: 'arm64',
        );
      } else if (ua.contains('macintosh')) {
        return BrowserProfile(
          name: 'Chrome',
          version: version,
          platform: 'macOS',
          architecture: 'x64',
        );
      } else if (ua.contains('linux')) {
        return BrowserProfile(
          name: 'Chrome',
          version: version,
          platform: 'Linux',
          architecture: 'x64',
        );
      } else {
        return BrowserProfile(
          name: 'Chrome',
          version: version,
          platform: 'Windows',
          architecture: 'x64',
        );
      }
    } else if (ua.contains('firefox/')) {
      final versionMatch = RegExp(r'firefox/(\d+\.\d+)').firstMatch(ua);
      final version = versionMatch?.group(1) ?? '121.0';

      if (ua.contains('macintosh')) {
        return BrowserProfile(
          name: 'Firefox',
          version: version,
          platform: 'macOS',
          architecture: 'x64',
        );
      } else if (ua.contains('linux')) {
        return BrowserProfile(
          name: 'Firefox',
          version: version,
          platform: 'Linux',
          architecture: 'x64',
        );
      } else {
        return BrowserProfile(
          name: 'Firefox',
          version: version,
          platform: 'Windows',
          architecture: 'x64',
        );
      }
    } else if (ua.contains('safari/') && !ua.contains('chrome')) {
      final versionMatch = RegExp(r'version/(\d+\.\d+)').firstMatch(ua);
      final version = versionMatch?.group(1) ?? '17.1';

      if (ua.contains('iphone') || ua.contains('ipad')) {
        return BrowserProfile(
          name: 'Safari',
          version: version,
          platform: 'iOS',
          architecture: 'arm64',
        );
      } else {
        return BrowserProfile(
          name: 'Safari',
          version: version,
          platform: 'macOS',
          architecture: 'x64',
        );
      }
    } else if (ua.contains('edg/')) {
      final versionMatch = RegExp(r'edg/(\d+\.\d+\.\d+\.\d+)').firstMatch(ua);
      final version = versionMatch?.group(1) ?? '120.0.0.0';

      return BrowserProfile(
        name: 'Edge',
        version: version,
        platform: 'Windows',
        architecture: 'x64',
      );
    }

    // 无法推断,返回默认配置
    return defaultProfile;
  }

  /// 构建完整的反爬虫请求头
  ///
  /// 参数:
  /// - url: 请求URL
  /// - customUserAgent: 自定义User-Agent(如果提供,将根据它推断浏览器配置)
  /// - referer: 自定义Referer(如果不提供,将智能推断)
  /// - rotateProfile: 是否随机选择浏览器配置
  /// - existingHeaders: 已有的请求头(将被合并,不会覆盖已存在的头部)
  ///
  /// 返回:完整的请求头Map
  static Map<String, String> buildHeaders({
    required String url,
    String? customUserAgent,
    String? referer,
    bool rotateProfile = false,
    Map<String, dynamic>? existingHeaders,
  }) {
    // 1. 确定浏览器配置
    BrowserProfile profile;
    if (customUserAgent != null && customUserAgent.isNotEmpty) {
      // 根据自定义UA推断配置
      profile = inferProfileFromUserAgent(customUserAgent);
    } else if (rotateProfile) {
      // 随机选择配置
      profile = getRandomProfile();
    } else {
      // 使用默认配置
      profile = defaultProfile;
    }

    // 2. 构建基础头部
    final headers = <String, String>{
      'User-Agent': customUserAgent ?? profile.userAgent,
      'Accept': _getAcceptHeader(url),
      'Accept-Language': 'zh-CN,zh;q=0.9,en;q=0.8',
      'Accept-Encoding': 'gzip, deflate, br',
      'Connection': 'keep-alive', // 添加持久连接头部
    };

    // 3. 注释掉 Sec-Ch-Ua 系列头部 - 某些服务器会因这些头部返回 HTTP 400
    // 这些是 Chromium 专有头部，不是所有服务器都能正确处理
    // if (profile.name == 'Chrome' || profile.name == 'Edge') {
    //   headers['Sec-Ch-Ua'] = profile.secChUa;
    //   headers['Sec-Ch-Ua-Mobile'] = profile.isMobile ? '?1' : '?0';
    //   headers['Sec-Ch-Ua-Platform'] = '"${profile.secChUaPlatform}"';
    // }

    // 4. 注释掉 Sec-Fetch-* 系列头部 (Chromium 专有,与 Safari Mobile 不兼容)
    // headers['Sec-Fetch-Site'] = _inferFetchSite(url, referer);
    // headers['Sec-Fetch-Mode'] = 'navigate';
    // headers['Sec-Fetch-Dest'] = 'document';
    // headers['Sec-Fetch-User'] = '?1';

    // 5. 设置 Referer
    final inferredReferer = referer ?? _inferReferer(url);
    if (inferredReferer != null && inferredReferer.isNotEmpty) {
      headers['Referer'] = inferredReferer;
    }

    // 6. 添加其他标准头部
    // 注释掉以下头部 - 某些服务器会因这些头部返回 HTTP 400
    // headers['Upgrade-Insecure-Requests'] = '1';
    // headers['DNT'] = '1'; // Do Not Track

    // 7. 合并现有头部(不覆盖已存在的)
    if (existingHeaders != null) {
      existingHeaders.forEach((key, value) {
        if (!headers.containsKey(key) && value != null) {
          headers[key] = value.toString();
        }
      });
    }

    return headers;
  }

  /// 根据URL推断合适的Accept头部
  ///
  /// - HTML/文档: text/html优先
  /// - 图片: image/*
  /// - JSON: application/json
  /// - 其他: 通用Accept
  static String _getAcceptHeader(String url) {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      // 移除 image/apng - 某些服务器会拒绝此格式导致 HTTP 400
      return 'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8';
    }

    final path = uri.path.toLowerCase();

    // 图片文件
    if (path.endsWith('.jpg') ||
        path.endsWith('.jpeg') ||
        path.endsWith('.png') ||
        path.endsWith('.gif') ||
        path.endsWith('.webp') ||
        path.endsWith('.svg')) {
      // 移除 image/apng - 某些服务器会拒绝此格式
      return 'image/webp,image/*,*/*;q=0.8';
    }

    // JSON API
    if (path.endsWith('.json') || path.contains('/api/')) {
      return 'application/json,text/plain,*/*';
    }

    // CSS
    if (path.endsWith('.css')) {
      return 'text/css,*/*;q=0.1';
    }

    // JavaScript
    if (path.endsWith('.js')) {
      return 'application/javascript,*/*;q=0.8';
    }

    // 默认: HTML文档 (移除 image/apng - 某些服务器会拒绝此格式导致 HTTP 400)
    return 'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8';
  }

  /// 智能推断 Referer
  ///
  /// 规则:
  /// 1. 子页面的Referer通常是父页面URL
  /// 2. API请求的Referer通常是主站首页
  /// 3. 图片/静态资源的Referer是引用页面
  static String? _inferReferer(String url) {
    try {
      final uri = Uri.parse(url);
      final path = uri.path;

      // 如果是首页,不设置Referer
      if (path.isEmpty || path == '/') {
        return null;
      }

      // API请求: Referer设为主站首页
      if (path.contains('/api/')) {
        return '${uri.scheme}://${uri.host}/';
      }

      // 静态资源: Referer设为主站首页
      if (path.endsWith('.jpg') ||
          path.endsWith('.png') ||
          path.endsWith('.css') ||
          path.endsWith('.js')) {
        return '${uri.scheme}://${uri.host}/';
      }

      // 子页面: Referer设为上级目录或首页
      final segments = uri.pathSegments;
      if (segments.isEmpty) {
        return null;
      }

      // 返回上级路径作为Referer
      if (segments.length > 1) {
        final parentPath = segments.sublist(0, segments.length - 1).join('/');
        return '${uri.scheme}://${uri.host}/$parentPath/';
      }

      // 默认返回首页
      return '${uri.scheme}://${uri.host}/';
    } catch (e) {
      // Referer 推断失败时降级为空,交由外部逻辑兜底
      AppLogger.instance.error(
        '[AntiCrawlerHeaderBuilder] _inferReferer 失败: $e',
      );
      return null;
    }
  }
}
