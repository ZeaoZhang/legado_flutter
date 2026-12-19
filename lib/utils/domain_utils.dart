/// 域名处理工具类
///
/// 提供域名格式化、规范化和推断相关功能
class DomainUtils {
  /// 根据域名推断需要保存 Cookie 的域名列表
  ///
  /// 策略：为主域名、www 子域名、m 子域名都生成域名变体
  ///
  /// 示例：
  /// - `qidian.com` → `[qidian.com, www.qidian.com, m.qidian.com]`
  /// - `www.example.com` → `[example.com, www.example.com, m.example.com]`
  /// - `m.example.com` → `[example.com, www.example.com, m.example.com]`
  ///
  /// 这个策略确保无论书源规则使用哪种域名格式（主域名、www或m子域名），
  /// Cookie 都能被正确匹配和使用。
  ///
  /// 参数：
  /// - [domain] 原始域名
  ///
  /// 返回：包含主域名、www子域名、m子域名的列表
  static List<String> inferCookieDomains(String domain) {
    // 移除 www. 和 m. 前缀获取主域名
    String mainDomain = domain.replaceFirst(
      RegExp(r'^(www\.|m\.)', caseSensitive: false),
      '',
    );

    // 返回三个变体
    return [
      mainDomain, // 主域名
      'www.$mainDomain', // www 子域名
      'm.$mainDomain', // m 子域名
    ];
  }

  /// 从 URL 中提取域名
  ///
  /// 示例：
  /// - `https://www.example.com/path` → `www.example.com`
  /// - `http://example.com:8080/api` → `example.com`
  ///
  /// 参数：
  /// - [url] 完整的 URL 字符串
  ///
  /// 返回：域名字符串，如果 URL 无效则返回 null
  static String? extractDomain(String url) {
    try {
      final uri = Uri.parse(url);
      // 如果 host 为空，说明 URL 无效
      if (uri.host.isEmpty) {
        return null;
      }
      return uri.host;
    } catch (e) {
      return null;
    }
  }

  /// 规范化域名，移除 www. 和 m. 前缀
  ///
  /// 用于域名比较和去重
  ///
  /// 示例：
  /// - `www.example.com` → `example.com`
  /// - `m.example.com` → `example.com`
  /// - `example.com` → `example.com`
  ///
  /// 参数：
  /// - [domain] 原始域名
  ///
  /// 返回：规范化后的域名
  static String normalizeDomain(String domain) {
    return domain.replaceFirst(
      RegExp(r'^(www\.|m\.)', caseSensitive: false),
      '',
    );
  }
}
