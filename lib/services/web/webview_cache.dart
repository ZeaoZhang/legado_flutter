/// WebView结果缓存条目
class _CacheEntry {
  final String result;
  final DateTime timestamp;

  _CacheEntry(this.result, this.timestamp);

  bool isExpired(Duration ttl) {
    return DateTime.now().difference(timestamp) > ttl;
  }
}

/// WebView结果的LRU缓存
///
/// 特性：
/// - LRU淘汰策略（最近最少使用）
/// - TTL过期机制（默认5分钟）
/// - 最大容量限制（默认50条）
class WebViewCache {
  final int maxSize;
  final Duration defaultTtl;

  /// LRU队列（最旧的在前，最新的在后）
  final _cache = <String, _CacheEntry>{};

  WebViewCache({
    this.maxSize = 50,
    this.defaultTtl = const Duration(minutes: 5),
  });

  /// 生成缓存键
  String _generateKey(String? url, String? html) {
    if (url != null && url.isNotEmpty) {
      return 'url:$url';
    } else if (html != null && html.isNotEmpty) {
      // 使用HTML内容的哈希作为键（取前100字符+长度）
      final preview = html.length > 100 ? html.substring(0, 100) : html;
      return 'html:$preview:${html.length}';
    }
    throw ArgumentError('Either url or html must be provided');
  }

  /// 获取缓存结果
  ///
  /// 返回缓存的HTML，如果未命中或已过期则返回null
  String? get(String? url, String? html, {Duration? ttl}) {
    final key = _generateKey(url, html);
    final entry = _cache[key];

    if (entry == null) {
      return null; // 缓存未命中
    }

    final effectiveTtl = ttl ?? defaultTtl;
    if (entry.isExpired(effectiveTtl)) {
      _cache.remove(key); // 过期，移除
      return null;
    }

    // 缓存命中，移动到队列末尾（标记为最近使用）
    _cache.remove(key);
    _cache[key] = entry;

    return entry.result;
  }

  /// 保存结果到缓存
  void put(String? url, String? html, String result) {
    final key = _generateKey(url, html);

    // 如果已存在，先移除（将在后面重新添加到末尾）
    if (_cache.containsKey(key)) {
      _cache.remove(key);
    }

    // 如果达到最大容量，移除最旧的条目（队列头部）
    if (_cache.length >= maxSize) {
      final oldestKey = _cache.keys.first;
      _cache.remove(oldestKey);
    }

    // 添加新条目到队列末尾
    _cache[key] = _CacheEntry(result, DateTime.now());
  }

  /// 清除所有缓存
  void clear() {
    _cache.clear();
  }

  /// 清除过期缓存
  void clearExpired({Duration? ttl}) {
    final effectiveTtl = ttl ?? defaultTtl;
    final keysToRemove = <String>[];

    _cache.forEach((key, entry) {
      if (entry.isExpired(effectiveTtl)) {
        keysToRemove.add(key);
      }
    });

    for (final key in keysToRemove) {
      _cache.remove(key);
    }
  }

  /// 获取缓存统计信息
  Map<String, dynamic> getStats() {
    return {
      'size': _cache.length,
      'maxSize': maxSize,
      'defaultTtl': defaultTtl.inSeconds,
    };
  }
}
