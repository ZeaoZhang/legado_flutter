/// 自定义CSS配置
class CustomCssConfig {
  /// CSS配置名称
  final String name;

  /// CSS描述
  final String description;

  /// CSS作用域（global, reading, bookshelf, etc.）
  final String scope;

  /// CSS内容
  final String content;

  /// 是否启用
  final bool enabled;

  /// 优先级（数字越大优先级越高）
  final int priority;

  /// 创建时间
  final DateTime createdAt;

  /// 修改时间
  final DateTime updatedAt;

  const CustomCssConfig({
    required this.name,
    required this.description,
    required this.scope,
    required this.content,
    this.enabled = true,
    this.priority = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  factory CustomCssConfig.fromJson(Map<String, dynamic> json) {
    return CustomCssConfig(
      name: json['name'] ?? '',
      description: json['description'] ?? '',
      scope: json['scope'] ?? 'global',
      content: json['content'] ?? '',
      enabled: json['enabled'] ?? true,
      priority: json['priority'] ?? 0,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'description': description,
      'scope': scope,
      'content': content,
      'enabled': enabled,
      'priority': priority,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  CustomCssConfig copyWith({
    String? name,
    String? description,
    String? scope,
    String? content,
    bool? enabled,
    int? priority,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return CustomCssConfig(
      name: name ?? this.name,
      description: description ?? this.description,
      scope: scope ?? this.scope,
      content: content ?? this.content,
      enabled: enabled ?? this.enabled,
      priority: priority ?? this.priority,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CustomCssConfig &&
        other.name == name &&
        other.scope == scope;
  }

  @override
  int get hashCode => Object.hash(name, scope);

  @override
  String toString() => 'CustomCssConfig(name: $name, scope: $scope)';
}

/// JavaScript插件配置
class JavaScriptPluginConfig {
  /// 插件名称
  final String name;

  /// 插件描述
  final String description;

  /// 插件版本
  final String version;

  /// 插件作者
  final String author;

  /// 插件主页
  final String? homepage;

  /// JavaScript代码
  final String code;

  /// 是否启用
  final bool enabled;

  /// 权限列表
  final List<String> permissions;

  /// 插件图标
  final String? icon;

  /// 插件分类
  final String category;

  /// 最低版本要求
  final String minVersion;

  /// 创建时间
  final DateTime createdAt;

  /// 修改时间
  final DateTime updatedAt;

  const JavaScriptPluginConfig({
    required this.name,
    required this.description,
    required this.version,
    required this.author,
    this.homepage,
    required this.code,
    this.enabled = true,
    this.permissions = const [],
    this.icon,
    this.category = 'general',
    this.minVersion = '1.0.0',
    required this.createdAt,
    required this.updatedAt,
  });

  factory JavaScriptPluginConfig.fromJson(Map<String, dynamic> json) {
    return JavaScriptPluginConfig(
      name: json['name'] ?? '',
      description: json['description'] ?? '',
      version: json['version'] ?? '1.0.0',
      author: json['author'] ?? '',
      homepage: json['homepage'],
      code: json['code'] ?? '',
      enabled: json['enabled'] ?? true,
      permissions: List<String>.from(json['permissions'] ?? []),
      icon: json['icon'],
      category: json['category'] ?? 'general',
      minVersion: json['minVersion'] ?? '1.0.0',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'description': description,
      'version': version,
      'author': author,
      'homepage': homepage,
      'code': code,
      'enabled': enabled,
      'permissions': permissions,
      'icon': icon,
      'category': category,
      'minVersion': minVersion,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  JavaScriptPluginConfig copyWith({
    String? name,
    String? description,
    String? version,
    String? author,
    String? homepage,
    String? code,
    bool? enabled,
    List<String>? permissions,
    String? icon,
    String? category,
    String? minVersion,
    DateTime? createdAt,
    DateTime? updatedAt,
  }) {
    return JavaScriptPluginConfig(
      name: name ?? this.name,
      description: description ?? this.description,
      version: version ?? this.version,
      author: author ?? this.author,
      homepage: homepage ?? this.homepage,
      code: code ?? this.code,
      enabled: enabled ?? this.enabled,
      permissions: permissions ?? this.permissions,
      icon: icon ?? this.icon,
      category: category ?? this.category,
      minVersion: minVersion ?? this.minVersion,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is JavaScriptPluginConfig &&
        other.name == name &&
        other.version == version;
  }

  @override
  int get hashCode => Object.hash(name, version);

  @override
  String toString() => 'JavaScriptPluginConfig(name: $name, version: $version)';
}

/// 扩展系统配置
class ExtensionConfig {
  /// 扩展ID
  final String id;

  /// 扩展名称
  final String name;

  /// 扩展描述
  final String description;

  /// 扩展类型（theme, plugin, css, layout）
  final String type;

  /// 扩展配置数据
  final Map<String, dynamic> config;

  /// 是否启用
  final bool enabled;

  /// 扩展源URL
  final String? sourceUrl;

  /// 安装时间
  final DateTime installedAt;

  /// 最后更新时间
  final DateTime updatedAt;

  const ExtensionConfig({
    required this.id,
    required this.name,
    required this.description,
    required this.type,
    required this.config,
    this.enabled = true,
    this.sourceUrl,
    required this.installedAt,
    required this.updatedAt,
  });

  factory ExtensionConfig.fromJson(Map<String, dynamic> json) {
    return ExtensionConfig(
      id: json['id'] ?? '',
      name: json['name'] ?? '',
      description: json['description'] ?? '',
      type: json['type'] ?? 'theme',
      config: Map<String, dynamic>.from(json['config'] ?? {}),
      enabled: json['enabled'] ?? true,
      sourceUrl: json['sourceUrl'],
      installedAt: json['installedAt'] != null
          ? DateTime.parse(json['installedAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'type': type,
      'config': config,
      'enabled': enabled,
      'sourceUrl': sourceUrl,
      'installedAt': installedAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  ExtensionConfig copyWith({
    String? id,
    String? name,
    String? description,
    String? type,
    Map<String, dynamic>? config,
    bool? enabled,
    String? sourceUrl,
    DateTime? installedAt,
    DateTime? updatedAt,
  }) {
    return ExtensionConfig(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      type: type ?? this.type,
      config: config ?? this.config,
      enabled: enabled ?? this.enabled,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      installedAt: installedAt ?? this.installedAt,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ExtensionConfig && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => 'ExtensionConfig(id: $id, name: $name, type: $type)';
}
