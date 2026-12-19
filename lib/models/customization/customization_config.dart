/// 自定义配置数据模型
class CustomizationConfig {
  /// 配置名称
  final String configName;

  /// 是否启用
  final bool enabled;

  /// 配置类型
  final CustomizationType type;

  /// 配置内容（JSON字符串）
  final String content;

  /// 创建时间
  final DateTime createdAt;

  /// 修改时间
  final DateTime updatedAt;

  /// 描述
  final String? description;

  /// 作者
  final String? author;

  /// 版本
  final String? version;

  const CustomizationConfig({
    required this.configName,
    required this.enabled,
    required this.type,
    required this.content,
    required this.createdAt,
    required this.updatedAt,
    this.description,
    this.author,
    this.version,
  });

  /// 从JSON创建配置
  factory CustomizationConfig.fromJson(Map<String, dynamic> json) {
    return CustomizationConfig(
      configName: json['configName'] ?? '',
      enabled: json['enabled'] ?? true,
      type: CustomizationType.values[json['type'] ?? 0],
      content: json['content'] ?? '{}',
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      updatedAt: json['updatedAt'] != null
          ? DateTime.parse(json['updatedAt'])
          : DateTime.now(),
      description: json['description'],
      author: json['author'],
      version: json['version'],
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return {
      'configName': configName,
      'enabled': enabled,
      'type': type.index,
      'content': content,
      'createdAt': createdAt.toIso8601String(),
      'updatedAt': updatedAt.toIso8601String(),
      'description': description,
      'author': author,
      'version': version,
    };
  }

  /// 复制并修改配置
  CustomizationConfig copyWith({
    String? configName,
    bool? enabled,
    CustomizationType? type,
    String? content,
    DateTime? createdAt,
    DateTime? updatedAt,
    String? description,
    String? author,
    String? version,
  }) {
    return CustomizationConfig(
      configName: configName ?? this.configName,
      enabled: enabled ?? this.enabled,
      type: type ?? this.type,
      content: content ?? this.content,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? DateTime.now(),
      description: description ?? this.description,
      author: author ?? this.author,
      version: version ?? this.version,
    );
  }

  /// 验证配置是否有效
  bool validate() {
    return configName.isNotEmpty && content.isNotEmpty;
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is CustomizationConfig &&
        other.configName == configName &&
        other.type == type;
  }

  @override
  int get hashCode {
    return Object.hash(configName, type);
  }

  @override
  String toString() {
    return 'CustomizationConfig(configName: $configName, type: $type, enabled: $enabled)';
  }
}

/// 自定义类型枚举
enum CustomizationType {
  /// 阅读样式
  readingStyle,

  /// 书架样式
  bookshelfStyle,

  /// 字体配置
  fontConfig,

  /// 快捷键配置
  shortcutConfig,

  /// 其他自定义
  other,
}

/// 预定义自定义配置
class DefaultCustomizationConfigs {
  static List<CustomizationConfig> get configs => [
    CustomizationConfig(
      configName: '默认阅读样式',
      enabled: true,
      type: CustomizationType.readingStyle,
      content: '{}',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      description: '默认的阅读样式配置',
    ),
    CustomizationConfig(
      configName: '默认书架样式',
      enabled: true,
      type: CustomizationType.bookshelfStyle,
      content: '{}',
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      description: '默认的书架样式配置',
    ),
  ];
}
