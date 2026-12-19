import 'dart:math';

/// 增强型 HTTP 请求头生成器
///
/// 生成完整的、符合标准浏览器行为的 HTTP 请求头
class EnhancedHttpHeaders {
  static final Random _random = Random();

  /// 生成完整的浏览器请求头
  ///
  /// [url] 请求 URL
  /// [referer] 来源页面
  /// [accept] 自定义 Accept 头（根据请求类型）
  /// [isAjax] 是否为 AJAX 请求
  ///
  /// 返回完整的请求头 Map
  static Map<String, String> getCompleteHeaders({
    required String url,
    String? referer,
    String? accept,
    bool isAjax = false,
  }) {
    final headers = <String, String>{};

    // 1. Accept 头（根据请求类型）
    headers['Accept'] = accept ?? _getAcceptHeader(url, isAjax);

    // 2. Accept-Language（中文优先）
    headers['Accept-Language'] = 'zh-CN,zh;q=0.9,en-US;q=0.8,en;q=0.7';

    // 3. Accept-Encoding（支持所有常见压缩）
    headers['Accept-Encoding'] = 'gzip, deflate, br';

    // 4. DNT (Do Not Track)
    headers['DNT'] = '1';

    // 5. Upgrade-Insecure-Requests（HTTPS 优先）
    if (!isAjax) {
      headers['Upgrade-Insecure-Requests'] = '1';
    }

    // 6. Sec-Fetch-* 头部（Chrome/Edge 特有）
    headers.addAll(
      _getSecFetchHeaders(url: url, referer: referer, isAjax: isAjax),
    );

    // 7. Referer（如果提供）
    if (referer != null && referer.isNotEmpty) {
      headers['Referer'] = referer;
    }

    // 8. Cache-Control
    headers['Cache-Control'] = 'max-age=0';

    // 9. Pragma（兼容 HTTP/1.0）
    headers['Pragma'] = 'no-cache';

    // 10. X-Requested-With（AJAX 标识）
    if (isAjax) {
      headers['X-Requested-With'] = 'XMLHttpRequest';
    }

    return headers;
  }

  /// 根据 URL 类型返回合适的 Accept 头
  static String _getAcceptHeader(String url, bool isAjax) {
    if (isAjax) {
      // AJAX 请求通常接受 JSON
      return 'application/json, text/javascript, */*; q=0.01';
    }

    final lower = url.toLowerCase();

    // 图片
    if (lower.endsWith('.jpg') ||
        lower.endsWith('.jpeg') ||
        lower.endsWith('.png') ||
        lower.endsWith('.gif') ||
        lower.endsWith('.webp')) {
      return 'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8';
    }

    // CSS
    if (lower.endsWith('.css')) {
      return 'text/css,*/*;q=0.1';
    }

    // JavaScript
    if (lower.endsWith('.js')) {
      return '*/*';
    }

    // JSON API
    if (lower.contains('/api/') || lower.contains('.json')) {
      return 'application/json, text/plain, */*';
    }

    // 默认：HTML 页面
    // 移除 image/apng 和 application/signed-exchange - 某些服务器会拒绝这些格式导致 HTTP 400
    return 'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8';
  }

  /// 生成 Sec-Fetch-* 头部（Chrome/Edge 特有）
  static Map<String, String> _getSecFetchHeaders({
    required String url,
    String? referer,
    bool isAjax = false,
  }) {
    final headers = <String, String>{};

    if (isAjax) {
      // AJAX 请求
      headers['Sec-Fetch-Dest'] = 'empty';
      headers['Sec-Fetch-Mode'] = 'cors';
      headers['Sec-Fetch-Site'] = _getSecFetchSite(url, referer);
    } else {
      // 页面导航
      headers['Sec-Fetch-Dest'] = 'document';
      headers['Sec-Fetch-Mode'] = 'navigate';
      headers['Sec-Fetch-Site'] = referer != null
          ? _getSecFetchSite(url, referer)
          : 'none';
      headers['Sec-Fetch-User'] = '?1';
    }

    return headers;
  }

  /// 判断 Sec-Fetch-Site 的值
  static String _getSecFetchSite(String url, String? referer) {
    if (referer == null || referer.isEmpty) {
      return 'none';
    }

    try {
      final currentUri = Uri.parse(url);
      final refererUri = Uri.parse(referer);

      // 完全相同的域名
      if (currentUri.host == refererUri.host) {
        return 'same-origin';
      }

      // 同站（相同的注册域名）
      if (_isSameSite(currentUri.host, refererUri.host)) {
        return 'same-site';
      }

      // 跨站
      return 'cross-site';
    } catch (e) {
      return 'cross-site';
    }
  }

  /// 判断两个域名是否同站
  static bool _isSameSite(String host1, String host2) {
    final domain1 = _extractRegisteredDomain(host1);
    final domain2 = _extractRegisteredDomain(host2);
    return domain1 == domain2;
  }

  /// 提取注册域名（如 www.example.com -> example.com）
  static String _extractRegisteredDomain(String host) {
    final parts = host.split('.');
    if (parts.length >= 2) {
      return '${parts[parts.length - 2]}.${parts[parts.length - 1]}';
    }
    return host;
  }

  /// 生成随机化的请求头（用于反指纹识别）
  static Map<String, String> getRandomizedHeaders({
    required String url,
    String? referer,
  }) {
    final baseHeaders = getCompleteHeaders(url: url, referer: referer);

    // 随机化一些不影响功能的头部顺序和值
    // 例如：Accept-Language 的优先级顺序

    final languages = ['zh-CN', 'zh', 'en-US', 'en', 'ja', 'ko'];
    languages.shuffle(_random);

    final langHeader =
        '${languages[0]},${languages[1]};q=0.9,${languages[2]};q=0.8,${languages[3]};q=0.7';
    baseHeaders['Accept-Language'] = langHeader;

    return baseHeaders;
  }

  /// 为特定书源生成优化的请求头
  static Map<String, String> getHeadersForBookSource({
    required String url,
    String? referer,
    bool isMobileSite = false,
  }) {
    final headers = getCompleteHeaders(url: url, referer: referer);

    // 移动端站点特殊处理
    if (isMobileSite) {
      // 移动端 Accept
      headers['Accept'] =
          'text/html,application/xhtml+xml,application/xml;q=0.9,image/webp,*/*;q=0.8';
    }

    return headers;
  }
}
