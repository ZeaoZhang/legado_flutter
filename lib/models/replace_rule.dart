import 'package:json_annotation/json_annotation.dart';

part 'replace_rule.g.dart';

@JsonSerializable(constructor: '_internal')
class ReplaceRule {
  // ID
  final int id;

  // 名称
  final String name;

  // 分组
  final String? group;

  // 替换内容（正则表达式或普通文本）
  final String pattern;

  // 替换为
  final String replacement;

  // 作用范围
  final String? scope;

  // 作用于标题
  @JsonKey(name: 'scope_title')
  final bool scopeTitle;

  // 作用于正文
  @JsonKey(name: 'scope_content')
  final bool scopeContent;

  // 排除范围
  @JsonKey(name: 'exclude_scope')
  final String? excludeScope;

  // 是否启用
  @JsonKey(name: 'is_enabled')
  final bool isEnabled;

  // 是否正则
  @JsonKey(name: 'is_regex')
  final bool isRegex;

  // 超时时间（毫秒）
  @JsonKey(name: 'timeout_millisecond')
  final int timeoutMillisecond;

  // 排序
  final int order;

  // 兼容性 getter
  String? get ruleGroup => group;
  int get sortOrder => order;
  int get timeout => timeoutMillisecond;

  const ReplaceRule._internal({
    required this.id,
    this.name = '',
    this.group,
    this.pattern = '',
    this.replacement = '',
    this.scope,
    this.scopeTitle = false,
    this.scopeContent = true,
    this.excludeScope,
    this.isEnabled = true,
    this.isRegex = true,
    this.timeoutMillisecond = 3000,
    this.order = 0,
  });

  /// Factory constructor with alternative parameter names for compatibility
  factory ReplaceRule({
    required int id,
    String name = '',
    String? group,
    String? ruleGroup,
    String pattern = '',
    String replacement = '',
    String? scope,
    bool scopeTitle = false,
    bool scopeContent = true,
    String? excludeScope,
    bool isEnabled = true,
    bool isRegex = true,
    int? timeoutMillisecond,
    int? timeout,
    int? order,
    int? sortOrder,
  }) => ReplaceRule._internal(
    id: id,
    name: name,
    group: ruleGroup ?? group,
    pattern: pattern,
    replacement: replacement,
    scope: scope,
    scopeTitle: scopeTitle,
    scopeContent: scopeContent,
    excludeScope: excludeScope,
    isEnabled: isEnabled,
    isRegex: isRegex,
    timeoutMillisecond: timeout ?? timeoutMillisecond ?? 3000,
    order: sortOrder ?? order ?? 0,
  );

  factory ReplaceRule.fromJson(Map<String, dynamic> json) =>
      _$ReplaceRuleFromJson(json);

  Map<String, dynamic> toJson() => _$ReplaceRuleToJson(this);

  ReplaceRule copyWith({
    int? id,
    String? name,
    String? group,
    String? pattern,
    String? replacement,
    String? scope,
    bool? scopeTitle,
    bool? scopeContent,
    String? excludeScope,
    bool? isEnabled,
    bool? isRegex,
    int? timeoutMillisecond,
    int? order,
  }) {
    return ReplaceRule._internal(
      id: id ?? this.id,
      name: name ?? this.name,
      group: group ?? this.group,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      scope: scope ?? this.scope,
      scopeTitle: scopeTitle ?? this.scopeTitle,
      scopeContent: scopeContent ?? this.scopeContent,
      excludeScope: excludeScope ?? this.excludeScope,
      isEnabled: isEnabled ?? this.isEnabled,
      isRegex: isRegex ?? this.isRegex,
      timeoutMillisecond: timeoutMillisecond ?? this.timeoutMillisecond,
      order: order ?? this.order,
    );
  }

  // 获取显示名称和分组
  String getDisplayNameGroup() {
    if (group == null || group!.isEmpty) {
      return name;
    } else {
      return '$name ($group)';
    }
  }

  // 验证规则是否有效
  bool isValid() {
    // 检查pattern是否为空
    if (pattern.isEmpty) {
      return false;
    }

    // 如果是正则表达式，验证正则语法
    if (isRegex) {
      try {
        RegExp(pattern);
      } catch (e) {
        return false;
      }

      // 检查是否以单独的|结尾（但不是转义的\|）
      if (pattern.endsWith('|') && !pattern.endsWith(r'\|')) {
        return false;
      }
    }

    return true;
  }

  // 获取有效的超时时间
  int getValidTimeoutMillisecond() {
    if (timeoutMillisecond <= 0) {
      return 3000;
    }
    return timeoutMillisecond;
  }

  // 获取有效的超时时间（兼容性getter）
  int get validTimeoutMillisecond => getValidTimeoutMillisecond();

  // 执行替换操作
  String applyReplace(String text) {
    if (!isEnabled || !isValid() || text.isEmpty) {
      return text;
    }

    try {
      if (isRegex) {
        final regex = RegExp(pattern);
        return text.replaceAll(regex, replacement);
      } else {
        return text.replaceAll(pattern, replacement);
      }
    } catch (e) {
      // 如果替换失败，返回原文本
      return text;
    }
  }

  // 根据作用域执行替换（支持标题和内容区分）
  String replace(String text, {bool isTitle = false}) {
    if (!isEnabled || !isValid() || text.isEmpty) {
      return text;
    }

    // 检查作用域
    if (isTitle && !scopeTitle) {
      return text;
    }
    if (!isTitle && !scopeContent) {
      return text;
    }

    try {
      if (isRegex) {
        final regex = RegExp(pattern, multiLine: true);
        return text.replaceAll(regex, replacement);
      } else {
        return text.replaceAll(pattern, replacement);
      }
    } catch (e) {
      // 如果替换失败，返回原文本
      return text;
    }
  }

  // 检查规则是否适用于指定书籍
  bool isApplicableToBook(String bookName, String bookAuthor) {
    // 如果没有设置作用范围，则适用于所有书籍
    if (scope == null || scope!.isEmpty) {
      return true;
    }

    // 检查排除范围
    if (excludeScope != null && excludeScope!.isNotEmpty) {
      if (_matchesScope(excludeScope!, bookName, bookAuthor)) {
        return false;
      }
    }

    // 检查包含范围
    return _matchesScope(scope!, bookName, bookAuthor);
  }

  // 匹配作用域
  bool _matchesScope(String scopePattern, String bookName, String bookAuthor) {
    // 作用域格式可以是：书名、作者名、书名::作者名
    final parts = scopePattern.split('::');

    if (parts.length == 1) {
      // 只有一个部分，同时匹配书名和作者名
      final pattern = parts[0].trim();
      return bookName.contains(pattern) || bookAuthor.contains(pattern);
    } else if (parts.length == 2) {
      // 两个部分，分别匹配书名和作者名
      final namePattern = parts[0].trim();
      final authorPattern = parts[1].trim();

      final nameMatches = namePattern.isEmpty || bookName.contains(namePattern);
      final authorMatches =
          authorPattern.isEmpty || bookAuthor.contains(authorPattern);

      return nameMatches && authorMatches;
    }

    return false;
  }

  // 统计匹配次数
  int countMatches(String text, {bool isTitle = false}) {
    if (!isEnabled || !isValid() || text.isEmpty) {
      return 0;
    }

    // 检查作用域
    if (isTitle && !scopeTitle) {
      return 0;
    }
    if (!isTitle && !scopeContent) {
      return 0;
    }

    try {
      if (isRegex) {
        final regex = RegExp(pattern, multiLine: true);
        return regex.allMatches(text).length;
      } else {
        return pattern.allMatches(text).length;
      }
    } catch (e) {
      return 0;
    }
  }

  @override
  String toString() {
    return 'ReplaceRule(id: $id, name: $name, pattern: $pattern)';
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is ReplaceRule && other.id == id;
  }

  @override
  int get hashCode => id.hashCode;
}
