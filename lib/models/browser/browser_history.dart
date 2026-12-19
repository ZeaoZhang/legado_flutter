/// 浏览器历史记录
class BrowserHistory {
  /// 构造函数
  const BrowserHistory({
    required this.url,
    required this.title,
    required this.timestamp,
    this.favicon,
  });

  /// URL地址
  final String url;

  /// 页面标题
  final String title;

  /// 访问时间
  final DateTime timestamp;

  /// 网站图标
  final String? favicon;

  /// 从JSON创建
  factory BrowserHistory.fromJson(Map<String, dynamic> json) {
    return BrowserHistory(
      url: json['url'] as String,
      title: json['title'] as String,
      timestamp: DateTime.parse(json['timestamp'] as String),
      favicon: json['favicon'] as String?,
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'url': url,
      'title': title,
      'timestamp': timestamp.toIso8601String(),
      if (favicon != null) 'favicon': favicon,
    };
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;

    return other is BrowserHistory &&
        other.url == url &&
        other.title == title &&
        other.timestamp == timestamp;
  }

  @override
  int get hashCode => Object.hash(url, title, timestamp);
}
