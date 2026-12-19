/// RSS 订阅源字段兼容工具
///
/// 用于处理 Android 端(驼峰命名)与 iOS 端(下划线命名)之间的字段映射,
/// 确保导入标准 RSS 订阅源文件时字段不会丢失。
///
/// 同时处理 bool/int 等字段的类型转换，支持 Android 端导出的 0/1 数值
/// 或字符串表示的布尔值。
class RssSourceCompat {
  /// bool 类型字段列表（需要从 0/1/"true"/"false" 转换）
  static const Set<String> _boolFields = {
    'enabled',
    'enable_js',
    'enabled_cookie_jar',
    'single_url',
    'load_with_base_url',
  };

  /// int 类型字段列表（需要从字符串转换）
  static const Set<String> _intFields = {
    'last_update_time',
    'custom_order',
    'article_style',
    'content_render_mode',
  };

  /// 驼峰字段到下划线字段的映射表
  ///
  /// 基于 openspec/specs/rss-sources/spec.md 1.1 节定义的标准字段
  static const Map<String, String> _fieldMap = {
    // 必填字段
    'sourceUrl': 'source_url',
    'sourceName': 'source_name',

    // 可选字段
    'sourceIcon': 'source_icon',
    'sourceGroup': 'source_group',
    'sourceComment': 'source_comment',
    'enabled': 'enabled', // 同名字段也保留映射
    'enableJs': 'enable_js',
    'enabledCookieJar': 'enabled_cookie_jar',
    'lastUpdateTime': 'last_update_time',
    'customOrder': 'custom_order',
    'singleUrl': 'single_url',
    'articleStyle': 'article_style',
    'loadWithBaseUrl': 'load_with_base_url',
    'variableComment': 'variable_comment',
    'jsLib': 'js_lib',
    'concurrentRate': 'concurrent_rate',
    'header': 'header',
    'loginUrl': 'login_url',
    'loginUi': 'login_ui',
    'loginCheckJs': 'login_check_js',
    'coverDecodeJs': 'cover_decode_js',
    'sortUrl': 'sort_url',

    // 规则字段
    'ruleArticles': 'rule_articles',
    'ruleNextPage': 'rule_next_page',
    'ruleTitle': 'rule_title',
    'rulePubDate': 'rule_pub_date',
    'ruleDescription': 'rule_description',
    'ruleImage': 'rule_image',
    'ruleLink': 'rule_link',
    'ruleContent': 'rule_content',

    // 白名单/黑名单字段
    'contentWhitelist': 'content_whitelist',
    'contentBlacklist': 'content_blacklist',

    // WebView 相关字段
    'shouldOverrideUrlLoading': 'should_override_url_loading',
    'style': 'style',
    'injectJs': 'inject_js',

    // 阅读/渲染相关字段
    'contentRenderMode': 'content_render_mode',
  };

  /// 将 RSS 订阅源 Map 的字段名归一化为下划线命名
  ///
  /// 支持驼峰命名(Android/标准格式)和下划线命名(iOS内部格式)的混合输入,
  /// 统一转换为下划线命名以供 RssSource.fromJson 解析。
  ///
  /// 示例:
  /// ```dart
  /// final input = {'sourceUrl': 'http://example.com', 'sourceName': '测试源'};
  /// final normalized = RssSourceCompat.normalizeMap(input);
  /// // normalized = {'source_url': 'http://example.com', 'source_name': '测试源'}
  /// ```
  static Map<String, dynamic> normalizeMap(Map<String, dynamic> input) {
    final result = <String, dynamic>{};

    for (final entry in input.entries) {
      final key = entry.key;
      final value = entry.value;

      // 如果是驼峰字段,转换为下划线字段
      if (_fieldMap.containsKey(key)) {
        final normalizedKey = _fieldMap[key]!;
        result[normalizedKey] = value;
      } else {
        // 已经是下划线命名或未知字段,保持原样
        result[key] = value;
      }
    }

    return result;
  }

  /// 批量归一化 RSS 订阅源列表
  ///
  /// 用于处理数组格式的导入文件,如 example/rss_48.json
  static List<Map<String, dynamic>> normalizeMaps(
    List<Map<String, dynamic>> inputs,
  ) {
    return inputs.map((map) => normalizeMap(map)).toList();
  }

  /// 检查 Map 中是否包含必填字段 sourceUrl(支持两种命名)
  ///
  /// 返回 true 表示至少存在一种命名的 sourceUrl 字段
  static bool hasSourceUrl(Map<String, dynamic> map) {
    return map.containsKey('sourceUrl') || map.containsKey('source_url');
  }

  /// 从 Map 中提取 sourceUrl 值(优先驼峰命名)
  ///
  /// 如果两种命名都不存在,返回 null
  static String? getSourceUrl(Map<String, dynamic> map) {
    return map['sourceUrl'] as String? ?? map['source_url'] as String?;
  }

  /// 将任意值转换为 bool
  ///
  /// 支持以下输入类型：
  /// - bool: 直接返回
  /// - int/num: 0 为 false，非 0 为 true
  /// - String: "true"/"1" 为 true，"false"/"0"/空字符串 为 false
  /// - null: 返回 null
  ///
  /// 示例:
  /// ```dart
  /// normalizeBool(1) // true
  /// normalizeBool(0) // false
  /// normalizeBool("true") // true
  /// normalizeBool("0") // false
  /// ```
  static bool? normalizeBool(dynamic value) {
    if (value == null) return null;
    if (value is bool) return value;
    if (value is num) return value != 0;
    if (value is String) {
      final lower = value.toLowerCase().trim();
      if (lower == 'true' || lower == '1') return true;
      if (lower == 'false' || lower == '0' || lower.isEmpty) return false;
      // 无法识别的字符串返回 null
      return null;
    }
    return null;
  }

  /// 将任意值转换为 int
  ///
  /// 支持以下输入类型：
  /// - int: 直接返回
  /// - num: 转换为 int
  /// - String: 尝试解析为 int
  /// - null: 返回 null
  ///
  /// 示例:
  /// ```dart
  /// normalizeInt("123") // 123
  /// normalizeInt(45.6) // 45
  /// ```
  static int? normalizeInt(dynamic value) {
    if (value == null) return null;
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) {
      return int.tryParse(value.trim());
    }
    return null;
  }

  /// 将 RSS 订阅源 Map 的字段名和值都归一化
  ///
  /// 1. 将驼峰字段名转为下划线命名
  /// 2. 将 bool 字段从 0/1/"true"/"false" 转换为 bool
  /// 3. 将 int 字段从字符串转换为 int
  ///
  /// 这是导入 RSS 源时的推荐入口，确保键名和值类型都符合 RssSource.fromJson 的要求。
  ///
  /// 示例:
  /// ```dart
  /// final input = {'sourceUrl': 'http://example.com', 'enabled': 1, 'enableJs': '0'};
  /// final normalized = RssSourceCompat.normalizeMapWithValues(input);
  /// // normalized = {'source_url': 'http://example.com', 'enabled': true, 'enable_js': false}
  /// ```
  static Map<String, dynamic> normalizeMapWithValues(
    Map<String, dynamic> input,
  ) {
    final result = <String, dynamic>{};

    for (final entry in input.entries) {
      final key = entry.key;
      final value = entry.value;

      // 确定归一化后的键名
      String normalizedKey;
      if (_fieldMap.containsKey(key)) {
        normalizedKey = _fieldMap[key]!;
      } else {
        normalizedKey = key;
      }

      // 根据字段类型转换值
      dynamic normalizedValue;
      if (_boolFields.contains(normalizedKey)) {
        normalizedValue = normalizeBool(value);
      } else if (_intFields.contains(normalizedKey)) {
        normalizedValue = normalizeInt(value);
      } else {
        normalizedValue = value;
      }

      result[normalizedKey] = normalizedValue;
    }

    return result;
  }

  /// 处理任意结构的 RSS 源数据载荷
  ///
  /// 支持以下三种格式：
  /// 1. 单个订阅源对象: {sourceUrl: "...", ...}
  /// 2. 订阅源数组: [{...}, {...}]
  /// 3. 同步封包: {rss_sources: [...], ...}
  ///
  /// 返回归一化后的 Map 列表，每个 Map 都已完成键名和值类型的转换。
  /// 数组中的非对象条目会被跳过，onSkipped 接收其从零开始的索引。
  ///
  /// 示例:
  /// ```dart
  /// // 单个对象
  /// final sources1 = RssSourceCompat.prepareSources({'sourceUrl': '...', 'enabled': 1});
  ///
  /// // 数组
  /// final sources2 = RssSourceCompat.prepareSources([{'sourceUrl': '...'}, {...}]);
  ///
  /// // 同步封包
  /// final sources3 = RssSourceCompat.prepareSources({'rss_sources': [...]});
  /// ```
  static List<Map<String, dynamic>> prepareSources(
    dynamic payload, {
    void Function(int index)? onSkipped,
  }) {
    if (payload is Map<String, dynamic>) {
      if (!payload.containsKey('rss_sources')) {
        return [normalizeMapWithValues(payload)];
      }
      payload = payload['rss_sources'];
      if (payload is! List) throw ArgumentError('rss_sources 必须是数组');
    }
    if (payload is! List) {
      throw ArgumentError('不支持的数据格式: ${payload.runtimeType}');
    }

    final sourceMaps = <Map<String, dynamic>>[];
    for (var index = 0; index < payload.length; index++) {
      final row = payload[index];
      if (row is Map<String, dynamic>) {
        sourceMaps.add(normalizeMapWithValues(row));
      } else {
        onSkipped?.call(index);
      }
    }
    return sourceMaps;
  }
}
