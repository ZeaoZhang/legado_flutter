import 'package:legado_ios/models/rss_source.dart';

/// RSS源校验结果
class RssSourceValidationResult {
  /// 是否通过校验（errors为空时通过）
  bool get isValid => errors.isEmpty;

  /// 阻止导入的错误列表
  final List<String> errors;

  /// 不阻止导入的警告列表
  final List<String> warnings;

  RssSourceValidationResult({this.errors = const [], this.warnings = const []});

  /// 合并两个校验结果
  RssSourceValidationResult merge(RssSourceValidationResult other) {
    return RssSourceValidationResult(
      errors: [...errors, ...other.errors],
      warnings: [...warnings, ...other.warnings],
    );
  }
}

/// RSS源规则校验器
///
/// 用于导入阶段的规则校验，分为两个级别：
/// - 错误（errors）：阻止导入，如必填字段缺失、语法错误
/// - 警告（warnings）：不阻止导入，如缺少可选规则
class RssSourceRuleValidator {
  /// 校验单个RSS源，返回校验结果
  static RssSourceValidationResult validate(RssSource source) {
    final errors = <String>[];
    final warnings = <String>[];

    // 1. 必填字段校验（阻止导入）
    if (source.sourceUrl.trim().isEmpty) {
      errors.add('源地址(sourceUrl)不能为空');
    }
    if (source.sourceName.trim().isEmpty) {
      errors.add('源名称(sourceName)不能为空');
    }

    // 2. 规则语法校验（阻止导入）
    void checkRuleField(String fieldName, String? value) {
      if (value == null || value.trim().isEmpty) return;
      final issues = _validateRuleString(value);
      if (issues.isNotEmpty) {
        errors.add('$fieldName: ${issues.join('；')}');
      }
    }

    // 校验分类URL
    if (source.sortUrl != null && source.sortUrl!.isNotEmpty) {
      final lines = source.sortUrl!.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trim();
        if (line.isEmpty) continue;
        final parts = line.split('::');
        final urlPart = parts.length >= 2 ? parts[1].trim() : line;
        final issues = _validateRuleString(urlPart);
        if (issues.isNotEmpty) {
          errors.add('sortUrl[${i + 1}]: ${issues.join('；')}');
        }
      }
    }

    // 校验各规则字段
    checkRuleField('ruleArticles', source.ruleArticles);
    checkRuleField('ruleNextPage', source.ruleNextPage);
    checkRuleField('ruleTitle', source.ruleTitle);
    checkRuleField('rulePubDate', source.rulePubDate);
    checkRuleField('ruleDescription', source.ruleDescription);
    checkRuleField('ruleImage', source.ruleImage);
    checkRuleField('ruleLink', source.ruleLink);
    checkRuleField('ruleContent', source.ruleContent);
    checkRuleField('loginUrl', source.loginUrl);
    checkRuleField('loginCheckJs', source.loginCheckJs);
    checkRuleField('coverDecodeJs', source.coverDecodeJs);
    checkRuleField('injectJs', source.injectJs);

    // 3. 警告级别校验（不阻止导入）
    // 标准RSS源不需要自定义规则，所以只对非标准源检查
    if (!source.isStandardRssFeed) {
      if (source.ruleTitle == null || source.ruleTitle!.isEmpty) {
        warnings.add('缺少标题规则(ruleTitle)');
      }
      if (source.ruleLink == null || source.ruleLink!.isEmpty) {
        warnings.add('缺少链接规则(ruleLink)');
      }
    }

    return RssSourceValidationResult(errors: errors, warnings: warnings);
  }

  /// 兼容旧API：校验单个RSS源，返回错误列表（空表示通过）
  static List<String> validateSource(RssSource source) {
    return validate(source).errors;
  }

  /// 批量校验，返回汇总错误列表
  static List<String> validateSources(List<RssSource> sources) {
    final errors = <String>[];
    for (final source in sources) {
      final issues = validateSource(source);
      if (issues.isNotEmpty) {
        final name = source.sourceName.isNotEmpty
            ? source.sourceName
            : source.sourceUrl;
        errors.add('$name: ${issues.join('；')}');
      }
    }
    return errors;
  }

  static List<String> _validateRuleString(String rule) {
    final issues = <String>[];
    final trimmed = rule.trim();
    if (trimmed.isEmpty) return issues;

    // 1. JavaScript 规则校验
    final jsIssues = _validateJsRule(trimmed);
    issues.addAll(jsIssues);

    // 如果是纯 JS 规则，跳过其他校验（避免误判 JS 字符串内容）
    if (_isPureJsRule(trimmed)) {
      return issues;
    }

    // 2. 模板语法校验
    if (trimmed.contains(r'${')) {
      issues.add(r'包含不支持的 ${} 模板');
    }

    if (!_isDoubleBraceBalanced(trimmed)) {
      issues.add('{{}} 模板不成对');
    }

    // 3. 规则前缀校验
    final prefixIssues = _validateRulePrefix(trimmed);
    issues.addAll(prefixIssues);

    // 4. 正则替换语法校验
    final regexIssues = _validateRegexReplacement(trimmed);
    issues.addAll(regexIssues);

    // 5. 操作符校验
    final operatorIssues = _validateOperators(trimmed);
    issues.addAll(operatorIssues);

    return issues;
  }

  /// 判断是否为纯 JS 规则（整条规则都是 JS）
  static bool _isPureJsRule(String rule) {
    return rule.startsWith('@js:') ||
        (rule.startsWith('<js>') && rule.endsWith('</js>'));
  }

  /// 校验 JavaScript 规则语法
  static List<String> _validateJsRule(String rule) {
    final issues = <String>[];

    // 检查 <js>...</js> 是否成对
    final openCount = _countOccurrences(rule, '<js>');
    final closeCount = _countOccurrences(rule, '</js>');
    if (openCount != closeCount) {
      issues.add('<js> 和 </js> 标签不成对');
    }

    // 检查 @js: 后是否有内容
    if (rule.contains('@js:')) {
      final jsIndex = rule.indexOf('@js:');
      final afterJs = rule.substring(jsIndex + 4).trim();
      if (afterJs.isEmpty) {
        issues.add('@js: 后缺少 JavaScript 代码');
      }
    }

    return issues;
  }

  /// 校验规则前缀语法
  static List<String> _validateRulePrefix(String rule) {
    final issues = <String>[];
    final lowerRule = rule.toLowerCase();

    // @css: 后必须有内容
    if (lowerRule.startsWith('@css:')) {
      final afterPrefix = rule.substring(5).trim();
      if (afterPrefix.isEmpty) {
        issues.add('@css: 后缺少 CSS 选择器');
      }
    }

    // @xpath: 后必须有内容
    if (lowerRule.startsWith('@xpath:')) {
      final afterPrefix = rule.substring(7).trim();
      if (afterPrefix.isEmpty) {
        issues.add('@xpath: 后缺少 XPath 表达式');
      }
    }

    // @json: 后必须有内容
    if (lowerRule.startsWith('@json:')) {
      final afterPrefix = rule.substring(6).trim();
      if (afterPrefix.isEmpty) {
        issues.add('@json: 后缺少 JSONPath 表达式');
      }
    }

    // @get: 后必须有变量名
    if (rule.contains('@get:')) {
      final getPattern = RegExp(r'@get:\{([^}]*)\}');
      final matches = getPattern.allMatches(rule);
      for (final match in matches) {
        final varName = match.group(1)?.trim() ?? '';
        if (varName.isEmpty) {
          issues.add('@get:{} 中缺少变量名');
        }
      }
    }

    // @put: 后必须有内容
    if (rule.contains('@put:')) {
      final putPattern = RegExp(r'@put:\{([^}]*)\}');
      final matches = putPattern.allMatches(rule);
      for (final match in matches) {
        final content = match.group(1)?.trim() ?? '';
        if (content.isEmpty) {
          issues.add('@put:{} 中缺少内容');
        }
      }
    }

    return issues;
  }

  /// 校验正则替换语法
  static List<String> _validateRegexReplacement(String rule) {
    final issues = <String>[];

    // 跳过 JS 规则中的 ##
    if (_containsJsBlock(rule)) {
      return issues;
    }

    // 检查 ## 正则替换语法
    if (rule.contains('##')) {
      final parts = rule.split('##');
      if (parts.length >= 2) {
        final regexPart = parts[1];
        // 尝试编译正则表达式
        if (regexPart.isNotEmpty) {
          try {
            RegExp(regexPart);
          } catch (e) {
            issues.add('## 后的正则表达式语法错误: $regexPart');
          }
        }
      }
    }

    return issues;
  }

  /// 校验操作符语法
  static List<String> _validateOperators(String rule) {
    final issues = <String>[];

    // 跳过 JS 规则
    if (_containsJsBlock(rule)) {
      return issues;
    }

    // 检查 @@ 链式操作符
    if (rule.contains('@@')) {
      final parts = rule.split('@@');
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i].trim();
        // 第一个和最后一个部分不能为空
        if (part.isEmpty && (i == 0 || i == parts.length - 1)) {
          issues.add('@@ 操作符前后不能为空');
          break;
        }
      }
    }

    // 检查 && 并列操作符
    if (rule.contains('&&')) {
      final parts = rule.split('&&');
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i].trim();
        if (part.isEmpty) {
          issues.add('&& 操作符前后不能为空');
          break;
        }
      }
    }

    // 检查 || 或操作符
    if (rule.contains('||')) {
      final parts = rule.split('||');
      for (var i = 0; i < parts.length; i++) {
        final part = parts[i].trim();
        if (part.isEmpty) {
          issues.add('|| 操作符前后不能为空');
          break;
        }
      }
    }

    return issues;
  }

  static bool _containsJsBlock(String text) {
    return text.contains('@js:') ||
        text.contains('<js>') ||
        text.contains('</js>');
  }

  static bool _isDoubleBraceBalanced(String text) {
    final left = _countOccurrences(text, '{{');
    final right = _countOccurrences(text, '}}');
    return left == right;
  }

  static int _countOccurrences(String text, String pattern) {
    var count = 0;
    var index = 0;
    while (true) {
      final found = text.indexOf(pattern, index);
      if (found == -1) break;
      count++;
      index = found + pattern.length;
    }
    return count;
  }
}
