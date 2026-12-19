/// 搜索引擎配置模型
class SearchEngine {
  SearchEngine({
    required this.id,
    required this.name,
    required this.urlTemplate,
    this.isEnabled = true,
    this.order = 0,
  });

  factory SearchEngine.fromJson(Map<String, dynamic> json) {
    return SearchEngine(
      id: json['id'] as String,
      name: json['name'] as String,
      urlTemplate: json['urlTemplate'] as String,
      isEnabled: json['isEnabled'] as bool? ?? true,
      order: json['order'] as int? ?? 0,
    );
  }

  final String id;
  final String name;
  final String urlTemplate;
  final bool isEnabled;
  final int order;

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'name': name,
      'urlTemplate': urlTemplate,
      'isEnabled': isEnabled,
      'order': order,
    };
  }

  /// 生成搜索URL
  String generateUrl(String keyword) {
    return urlTemplate.replaceAll('{keyword}', Uri.encodeComponent(keyword));
  }

  SearchEngine copyWith({
    String? id,
    String? name,
    String? urlTemplate,
    bool? isEnabled,
    int? order,
  }) {
    return SearchEngine(
      id: id ?? this.id,
      name: name ?? this.name,
      urlTemplate: urlTemplate ?? this.urlTemplate,
      isEnabled: isEnabled ?? this.isEnabled,
      order: order ?? this.order,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) {
      return true;
    }
    if (other.runtimeType != runtimeType) {
      return false;
    }
    return other is SearchEngine && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() {
    return 'SearchEngine{id: $id, name: $name, isEnabled: $isEnabled}';
  }
}

/// 预设搜索引擎
class DefaultSearchEngines {
  static List<SearchEngine> get all => <SearchEngine>[
    baidu,
    google,
    bing,
    duckduckgo,
  ];

  static SearchEngine baidu = SearchEngine(
    id: 'baidu',
    name: '百度',
    urlTemplate: 'https://www.baidu.com/s?wd={keyword}',
    order: 0,
  );

  static SearchEngine google = SearchEngine(
    id: 'google',
    name: 'Google',
    urlTemplate: 'https://www.google.com/search?q={keyword}',
    order: 1,
  );

  static SearchEngine bing = SearchEngine(
    id: 'bing',
    name: 'Bing',
    urlTemplate: 'https://www.bing.com/search?q={keyword}',
    order: 2,
  );

  static SearchEngine duckduckgo = SearchEngine(
    id: 'duckduckgo',
    name: 'DuckDuckGo',
    urlTemplate: 'https://duckduckgo.com/?q={keyword}',
    order: 3,
  );
}
