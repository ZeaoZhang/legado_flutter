import 'package:legado_ios/models/book_source.dart';

/// 书源校验结果
class BookSourceValidationResult {
  /// 是否通过校验（errors为空时通过）
  bool get isValid => errors.isEmpty;

  /// 阻止导入的错误列表
  final List<String> errors;

  /// 不阻止导入的警告列表
  final List<String> warnings;

  BookSourceValidationResult({
    this.errors = const [],
    this.warnings = const [],
  });

  /// 合并两个校验结果
  BookSourceValidationResult merge(BookSourceValidationResult other) {
    return BookSourceValidationResult(
      errors: [...errors, ...other.errors],
      warnings: [...warnings, ...other.warnings],
    );
  }
}

/// 书源规则校验器
///
/// 用于导入阶段的规则校验，分为两个级别：
/// - 错误（errors）：阻止导入，如必填字段缺失、语法错误
/// - 警告（warnings）：不阻止导入，如缺少可选规则
class BookSourceRuleValidator {
  /// 校验单个书源，返回校验结果
  static BookSourceValidationResult validate(BookSource source) {
    final errors = <String>[];
    final warnings = <String>[];

    // 1. 必填字段校验（阻止导入）
    if (source.bookSourceUrl.trim().isEmpty) {
      errors.add('书源地址(bookSourceUrl)不能为空');
    }
    if (source.bookSourceName.trim().isEmpty) {
      errors.add('书源名称(bookSourceName)不能为空');
    }

    // 2. 规则语法校验（阻止导入）
    void checkRuleField(String fieldName, String? value) {
      if (value == null || value.trim().isEmpty) return;
      final issues = _validateRuleString(value);
      if (issues.isNotEmpty) {
        errors.add('$fieldName: ${issues.join('；')}');
      }
    }

    checkRuleField('searchUrl', source.searchUrl);

    if (source.exploreUrl != null && source.exploreUrl!.isNotEmpty) {
      errors.addAll(_validateExploreUrl(source.exploreUrl!));
    }

    // 校验搜索规则
    final searchRule = source.ruleSearch;
    if (searchRule != null) {
      checkRuleField('ruleSearch.bookList', searchRule.bookList);
      checkRuleField('ruleSearch.bookUrl', searchRule.bookUrl);
      checkRuleField('ruleSearch.name', searchRule.name);
      checkRuleField('ruleSearch.author', searchRule.author);
      checkRuleField('ruleSearch.kind', searchRule.kind);
      checkRuleField('ruleSearch.intro', searchRule.intro);
      checkRuleField('ruleSearch.coverUrl', searchRule.coverUrl);
      checkRuleField('ruleSearch.lastChapter', searchRule.lastChapter);
      checkRuleField('ruleSearch.updateTime', searchRule.updateTime);
      checkRuleField('ruleSearch.wordCount', searchRule.wordCount);
      checkRuleField('ruleSearch.checkKeyWord', searchRule.checkKeyWord);
    }

    // 校验发现规则
    final exploreRule = source.ruleExplore;
    if (exploreRule != null) {
      checkRuleField('ruleExplore.bookList', exploreRule.bookList);
      checkRuleField('ruleExplore.bookUrl', exploreRule.bookUrl);
      checkRuleField('ruleExplore.name', exploreRule.name);
      checkRuleField('ruleExplore.author', exploreRule.author);
      checkRuleField('ruleExplore.kind', exploreRule.kind);
      checkRuleField('ruleExplore.intro', exploreRule.intro);
      checkRuleField('ruleExplore.coverUrl', exploreRule.coverUrl);
      checkRuleField('ruleExplore.lastChapter', exploreRule.lastChapter);
      checkRuleField('ruleExplore.updateTime', exploreRule.updateTime);
      checkRuleField('ruleExplore.wordCount', exploreRule.wordCount);
    }

    // 校验书籍详情规则
    final bookInfoRule = source.ruleBookInfo;
    if (bookInfoRule != null) {
      checkRuleField('ruleBookInfo.init', bookInfoRule.init);
      checkRuleField('ruleBookInfo.name', bookInfoRule.name);
      checkRuleField('ruleBookInfo.author', bookInfoRule.author);
      checkRuleField('ruleBookInfo.kind', bookInfoRule.kind);
      checkRuleField('ruleBookInfo.intro', bookInfoRule.intro);
      checkRuleField('ruleBookInfo.coverUrl', bookInfoRule.coverUrl);
      checkRuleField('ruleBookInfo.tocUrl', bookInfoRule.tocUrl);
      checkRuleField('ruleBookInfo.wordCount', bookInfoRule.wordCount);
      checkRuleField('ruleBookInfo.lastChapter', bookInfoRule.lastChapter);
      checkRuleField('ruleBookInfo.updateTime', bookInfoRule.updateTime);
      checkRuleField('ruleBookInfo.canReName', bookInfoRule.canReName);
      checkRuleField('ruleBookInfo.downloadUrls', bookInfoRule.downloadUrls);
    }

    // 校验目录规则
    final tocRule = source.ruleToc;
    if (tocRule != null) {
      checkRuleField('ruleToc.preUpdateJs', tocRule.preUpdateJs);
      checkRuleField('ruleToc.chapterList', tocRule.chapterList);
      checkRuleField('ruleToc.chapterName', tocRule.chapterName);
      checkRuleField('ruleToc.chapterUrl', tocRule.chapterUrl);
      checkRuleField('ruleToc.formatJs', tocRule.formatJs);
      checkRuleField('ruleToc.isVolume', tocRule.isVolume);
      checkRuleField('ruleToc.isVip', tocRule.isVip);
      checkRuleField('ruleToc.isPay', tocRule.isPay);
      checkRuleField('ruleToc.updateTime', tocRule.updateTime);
      checkRuleField('ruleToc.nextTocUrl', tocRule.nextTocUrl);
    }

    // 校验正文规则
    final contentRule = source.ruleContent;
    if (contentRule != null) {
      checkRuleField('ruleContent.content', contentRule.content);
      checkRuleField('ruleContent.title', contentRule.title);
      checkRuleField('ruleContent.nextContentUrl', contentRule.nextContentUrl);
      checkRuleField('ruleContent.webJs', contentRule.webJs);
      checkRuleField('ruleContent.sourceRegex', contentRule.sourceRegex);
      checkRuleField('ruleContent.replaceRegex', contentRule.replaceRegex);
      checkRuleField('ruleContent.imageStyle', contentRule.imageStyle);
      checkRuleField('ruleContent.imageDecode', contentRule.imageDecode);
      checkRuleField('ruleContent.payAction', contentRule.payAction);
    }

    // 3. 警告级别校验（不阻止导入）
    // 检查搜索功能
    if (source.searchUrl == null || source.searchUrl!.isEmpty) {
      warnings.add('缺少搜索地址(searchUrl)，无法执行搜索');
    } else if (searchRule == null) {
      warnings.add('缺少搜索规则(ruleSearch)，搜索可能无结果');
    }

    // 检查目录规则
    if (tocRule == null) {
      warnings.add('缺少目录规则(ruleToc)，无法获取章节列表');
    }

    // 检查正文规则
    if (contentRule == null) {
      warnings.add('缺少正文规则(ruleContent)，无法获取章节内容');
    }

    return BookSourceValidationResult(errors: errors, warnings: warnings);
  }

  /// 兼容旧API：校验单个书源，返回错误列表（空表示通过）
  static List<String> validateSource(BookSource source) {
    return validate(source).errors;
  }

  /// 校验单个规则字段，供编辑器做字段级反馈。
  static List<String> validateRuleText(
    String? value, {
    bool isExploreUrl = false,
  }) {
    if (value == null || value.trim().isEmpty) {
      return const [];
    }
    if (isExploreUrl) {
      return _validateExploreUrl(value);
    }
    return _validateRuleString(value);
  }

  /// 批量校验，返回汇总错误列表
  static List<String> validateSources(List<BookSource> sources) {
    final errors = <String>[];
    for (final source in sources) {
      final issues = validateSource(source);
      if (issues.isNotEmpty) {
        final name = source.bookSourceName.isNotEmpty
            ? source.bookSourceName
            : source.bookSourceUrl;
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

    // 含 JS 片段时跳过模板/操作符等校验，避免误判 JS 字符串内容。
    // 仅保留 JS 标签配对等基础校验。
    if (_containsJsBlock(trimmed)) {
      return issues;
    }

    // JSON 配置字符串（例如 exploreUrl 的数组/对象）不按规则语法校验。
    if (_looksLikeJsonConfig(trimmed)) {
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
      // 如果 @js: 后面是空的或者只有空白字符直到行尾/规则结束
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

  static bool _looksLikeJsonConfig(String text) {
    final trimmed = text.trimLeft();
    if (trimmed.startsWith('[')) {
      return true;
    }
    if (trimmed.startsWith('{')) {
      // 模板语法以 {{ 开头，不应被识别为 JSON 配置。
      if (trimmed.startsWith('{{')) {
        return false;
      }
      return trimmed.contains(':');
    }
    return false;
  }

  /// 校验发现页规则。
  ///
  /// 兼容两种格式：
  /// 1. 传统多行格式：标题::URL
  /// 2. JSON/JS 配置格式：整段字符串校验（避免逐行误判）
  static List<String> _validateExploreUrl(String exploreUrl) {
    final issues = <String>[];
    final trimmed = exploreUrl.trim();
    if (trimmed.isEmpty) return issues;

    if (_shouldValidateExploreUrlAsWhole(trimmed)) {
      final wholeIssues = _validateRuleString(trimmed);
      if (wholeIssues.isNotEmpty) {
        issues.add('exploreUrl: ${wholeIssues.join('；')}');
      }
      return issues;
    }

    final lines = trimmed.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty) continue;

      final parts = line.split('::');
      final rulePart = parts.length >= 2
          ? parts.sublist(1).join('::').trim()
          : line;
      final lineIssues = _validateRuleString(rulePart);
      if (lineIssues.isNotEmpty) {
        issues.add('exploreUrl[${i + 1}]: ${lineIssues.join('；')}');
      }
    }

    return issues;
  }

  static bool _shouldValidateExploreUrlAsWhole(String exploreUrl) {
    final trimmed = exploreUrl.trimLeft();
    return _containsJsBlock(trimmed) ||
        _looksLikeJsonConfig(trimmed) ||
        !trimmed.contains('::');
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
