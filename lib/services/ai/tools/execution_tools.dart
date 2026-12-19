import 'package:langchain/langchain.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/utils/logger.dart';

/// 规则执行工具集
///
/// 封装 BookSourceEngine 和 RssSourceEngine，用于测试和验证生成的规则
class ExecutionTools {
  final BookSourceEngine _bookSourceEngine;

  ExecutionTools({BookSourceEngine? bookSourceEngine})
    : _bookSourceEngine = bookSourceEngine ?? BookSourceEngine();

  /// 获取所有工具
  List<Tool> getTools() {
    return [
      _createValidateSourceStructureTool(),
      _createExecuteSearchTestTool(),
      _createExecuteInfoTestTool(),
      _createExecuteTocTestTool(),
      _createExecuteContentTestTool(),
      _createValidateRssSourceTool(),
    ];
  }

  /// 工具1: 验证书源结构
  Tool _createValidateSourceStructureTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'validate_source_structure',
      description: '''验证书源 JSON 结构是否完整有效。

输入: {"source": {书源JSON对象}, "sourceType": "book|rss"}
输出: 验证结果，包括缺失字段、格式错误等

用途: 在执行测试前先验证结构是否正确''',
      func: _validateSourceStructure,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '书源或RSS源 JSON 对象'},
          'sourceType': {
            'type': 'string',
            'enum': ['book', 'rss'],
            'description': '源类型',
          },
        },
        'required': ['source'],
      },
    );
  }

  /// 工具2: 执行搜索测试
  Tool _createExecuteSearchTestTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'execute_search_test',
      description: '''使用书源执行搜索测试。

输入: {"source": {书源JSON}, "keyword": "搜索关键词", "maxResults": 5}
输出: 搜索结果列表或错误信息

注意: 这会发起真实的网络请求，请确保书源配置正确''',
      func: _executeSearchTest,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '书源 JSON 对象'},
          'keyword': {'type': 'string', 'description': '搜索关键词'},
          'maxResults': {'type': 'integer', 'description': '最大结果数量'},
        },
        'required': ['source', 'keyword'],
      },
    );
  }

  /// 工具3: 执行书籍详情测试
  Tool _createExecuteInfoTestTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'execute_info_test',
      description: '''使用书源获取书籍详情。

输入: {"source": {书源JSON}, "bookUrl": "书籍详情页URL"}
输出: 书籍详情信息或错误信息

注意: bookUrl 应该是书籍详情页的完整URL''',
      func: _executeInfoTest,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '书源 JSON 对象'},
          'bookUrl': {'type': 'string', 'description': '书籍详情页 URL'},
        },
        'required': ['source', 'bookUrl'],
      },
    );
  }

  /// 工具4: 执行目录测试
  Tool _createExecuteTocTestTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'execute_toc_test',
      description: '''使用书源获取章节目录。

输入: {"source": {书源JSON}, "tocUrl": "目录页URL", "bookName": "书名(可选)"}
输出: 章节列表或错误信息

注意: tocUrl 应该是目录页的完整URL''',
      func: _executeTocTest,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '书源 JSON 对象'},
          'tocUrl': {'type': 'string', 'description': '目录页 URL'},
          'bookName': {'type': 'string', 'description': '书名 (可选)'},
        },
        'required': ['source', 'tocUrl'],
      },
    );
  }

  /// 工具5: 执行正文测试
  Tool _createExecuteContentTestTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'execute_content_test',
      description: '''使用书源获取章节正文。

输入: {"source": {书源JSON}, "chapterUrl": "章节URL", "chapterTitle": "章节名(可选)"}
输出: 章节正文内容或错误信息

注意: chapterUrl 应该是章节正文页的完整URL''',
      func: _executeContentTest,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': '书源 JSON 对象'},
          'chapterUrl': {'type': 'string', 'description': '章节正文页 URL'},
          'chapterTitle': {'type': 'string', 'description': '章节标题 (可选)'},
        },
        'required': ['source', 'chapterUrl'],
      },
    );
  }

  /// 工具6: 验证 RSS 源
  Tool _createValidateRssSourceTool() {
    return Tool.fromFunction<Map<String, dynamic>, String>(
      name: 'validate_rss_source',
      description: '''验证 RSS 源 JSON 结构是否完整有效。

输入: {"source": {RSS源JSON}}
输出: 验证结果

用于验证 RSS 源结构完整性''',
      func: _validateRssSource,
      getInputFromJson: (json) => json,
      inputJsonSchema: {
        'type': 'object',
        'properties': {
          'source': {'type': 'object', 'description': 'RSS 源 JSON 对象'},
        },
        'required': ['source'],
      },
    );
  }

  // ============ 工具实现 ============

  /// 验证书源结构
  Future<String> _validateSourceStructure(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;
    final sourceType = input['sourceType'] as String? ?? 'book';

    try {
      AppLogger.instance.info(
        '[ExecutionTools] 验证${sourceType == 'book' ? '书' : 'RSS'}源结构',
      );

      if (sourceType == 'rss') {
        return _validateRssSourceStructure(sourceJson);
      }

      return _validateBookSourceStructure(sourceJson);
    } catch (e) {
      return '验证失败: $e';
    }
  }

  /// 验证书源结构
  String _validateBookSourceStructure(Map<String, dynamic> json) {
    final errors = <String>[];
    final warnings = <String>[];

    // 必填字段
    final requiredFields = ['bookSourceUrl', 'bookSourceName'];
    for (final field in requiredFields) {
      if (!json.containsKey(field) ||
          json[field] == null ||
          json[field].toString().isEmpty) {
        errors.add('缺少必填字段: $field');
      }
    }

    // 验证 bookSourceUrl 格式
    final bookSourceUrl = json['bookSourceUrl'] as String?;
    if (bookSourceUrl != null && !bookSourceUrl.startsWith('http')) {
      errors.add('bookSourceUrl 必须以 http 或 https 开头');
    }

    // 功能字段检查
    final searchUrl = json['searchUrl'] as String?;
    if (searchUrl == null || searchUrl.isEmpty) {
      warnings.add('未配置 searchUrl，书源无法搜索');
    } else if (!searchUrl.contains('{{key}}') &&
        !searchUrl.contains('\${key}')) {
      warnings.add('searchUrl 中未找到关键词变量 {{key}}');
    }

    // 规则字段检查
    final ruleSearch = json['ruleSearch'] as Map<String, dynamic>?;
    if (ruleSearch == null) {
      warnings.add('未配置 ruleSearch，无法解析搜索结果');
    } else {
      if (ruleSearch['bookList'] == null) {
        warnings.add('ruleSearch.bookList 未配置');
      }
      if (ruleSearch['name'] == null) {
        warnings.add('ruleSearch.name 未配置');
      }
      if (ruleSearch['bookUrl'] == null) {
        warnings.add('ruleSearch.bookUrl 未配置');
      }
    }

    final ruleBookInfo = json['ruleBookInfo'] as Map<String, dynamic>?;
    if (ruleBookInfo == null) {
      warnings.add('未配置 ruleBookInfo');
    }

    final ruleToc = json['ruleToc'] as Map<String, dynamic>?;
    if (ruleToc == null) {
      warnings.add('未配置 ruleToc');
    } else {
      if (ruleToc['chapterList'] == null) {
        warnings.add('ruleToc.chapterList 未配置');
      }
      if (ruleToc['chapterName'] == null) {
        warnings.add('ruleToc.chapterName 未配置');
      }
      if (ruleToc['chapterUrl'] == null) {
        warnings.add('ruleToc.chapterUrl 未配置');
      }
    }

    final ruleContent = json['ruleContent'] as Map<String, dynamic>?;
    if (ruleContent == null) {
      warnings.add('未配置 ruleContent');
    } else {
      if (ruleContent['content'] == null) {
        warnings.add('ruleContent.content 未配置');
      }
    }

    // 生成报告
    final buffer = StringBuffer();
    buffer.writeln('=== 书源结构验证报告 ===\n');

    if (errors.isEmpty && warnings.isEmpty) {
      buffer.writeln('✅ 验证通过，书源结构完整');
    } else {
      if (errors.isNotEmpty) {
        buffer.writeln('❌ 错误 (${errors.length}):');
        for (final error in errors) {
          buffer.writeln('  - $error');
        }
        buffer.writeln();
      }

      if (warnings.isNotEmpty) {
        buffer.writeln('⚠️ 警告 (${warnings.length}):');
        for (final warning in warnings) {
          buffer.writeln('  - $warning');
        }
      }
    }

    buffer.writeln('\n基本信息:');
    buffer.writeln('- 书源名称: ${json['bookSourceName']}');
    buffer.writeln('- 书源URL: ${json['bookSourceUrl']}');
    buffer.writeln('- 书源类型: ${json['bookSourceType'] ?? 0}');

    return buffer.toString();
  }

  /// 验证 RSS 源结构
  String _validateRssSourceStructure(Map<String, dynamic> json) {
    final errors = <String>[];
    final warnings = <String>[];

    // 必填字段
    final requiredFields = ['sourceUrl', 'sourceName'];
    for (final field in requiredFields) {
      if (!json.containsKey(field) ||
          json[field] == null ||
          json[field].toString().isEmpty) {
        errors.add('缺少必填字段: $field');
      }
    }

    // 验证 sourceUrl 格式
    final sourceUrl = json['sourceUrl'] as String?;
    if (sourceUrl != null && !sourceUrl.startsWith('http')) {
      errors.add('sourceUrl 必须以 http 或 https 开头');
    }

    // 规则字段检查
    final ruleArticles = json['ruleArticles'] as String?;
    if (ruleArticles == null || ruleArticles.isEmpty) {
      warnings.add('未配置 ruleArticles');
    }

    final ruleTitle = json['ruleTitle'] as String?;
    if (ruleTitle == null || ruleTitle.isEmpty) {
      warnings.add('未配置 ruleTitle');
    }

    final ruleLink = json['ruleLink'] as String?;
    if (ruleLink == null || ruleLink.isEmpty) {
      warnings.add('未配置 ruleLink');
    }

    final ruleContent = json['ruleContent'] as String?;
    if (ruleContent == null || ruleContent.isEmpty) {
      warnings.add('未配置 ruleContent');
    }

    // 生成报告
    final buffer = StringBuffer();
    buffer.writeln('=== RSS源结构验证报告 ===\n');

    if (errors.isEmpty && warnings.isEmpty) {
      buffer.writeln('✅ 验证通过，RSS源结构完整');
    } else {
      if (errors.isNotEmpty) {
        buffer.writeln('❌ 错误 (${errors.length}):');
        for (final error in errors) {
          buffer.writeln('  - $error');
        }
        buffer.writeln();
      }

      if (warnings.isNotEmpty) {
        buffer.writeln('⚠️ 警告 (${warnings.length}):');
        for (final warning in warnings) {
          buffer.writeln('  - $warning');
        }
      }
    }

    buffer.writeln('\n基本信息:');
    buffer.writeln('- 源名称: ${json['sourceName']}');
    buffer.writeln('- 源URL: ${json['sourceUrl']}');

    return buffer.toString();
  }

  /// 执行搜索测试
  Future<String> _executeSearchTest(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;
    final keyword = input['keyword'] as String;
    final maxResults = input['maxResults'] as int? ?? 5;

    try {
      AppLogger.instance.info('[ExecutionTools] 执行搜索测试: 关键词="$keyword"');

      // 转换为 BookSource 对象
      final source = BookSource.fromJson(sourceJson);

      // 执行搜索
      final results = await _bookSourceEngine.searchBooks(
        source,
        keyword,
        maxResults: maxResults,
        timeout: const Duration(seconds: 30),
      );

      if (results.isEmpty) {
        return '搜索完成但无结果。\n\n可能原因:\n1. 关键词无匹配\n2. 搜索规则配置错误\n3. 网站结构变化';
      }

      // 格式化结果
      final buffer = StringBuffer();
      buffer.writeln('=== 搜索测试结果 ===\n');
      buffer.writeln('关键词: $keyword');
      buffer.writeln('结果数: ${results.length}\n');

      for (int i = 0; i < results.length; i++) {
        final book = results[i];
        buffer.writeln('【结果 ${i + 1}】');
        buffer.writeln('- 书名: ${book.name}');
        buffer.writeln('- 作者: ${book.author}');
        buffer.writeln('- 书籍URL: ${book.bookUrl}');
        if (book.intro != null && book.intro!.isNotEmpty) {
          final intro = book.intro!.length > 100
              ? '${book.intro!.substring(0, 100)}...'
              : book.intro;
          buffer.writeln('- 简介: $intro');
        }
        if (book.coverUrl != null) {
          buffer.writeln('- 封面: ${book.coverUrl}');
        }
        buffer.writeln();
      }

      return buffer.toString();
    } catch (e) {
      return '搜索测试失败: $e\n\n请检查:\n1. 书源URL是否正确\n2. searchUrl配置是否正确\n3. ruleSearch规则是否正确';
    }
  }

  /// 执行书籍详情测试
  Future<String> _executeInfoTest(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;
    final bookUrl = input['bookUrl'] as String;

    try {
      AppLogger.instance.info('[ExecutionTools] 执行详情测试: $bookUrl');

      // 转换为 BookSource 对象
      final source = BookSource.fromJson(sourceJson);

      // 获取书籍详情
      final result = await _bookSourceEngine.getBookInfo(source, bookUrl);

      // 格式化结果
      final buffer = StringBuffer();
      buffer.writeln('=== 书籍详情测试结果 ===\n');
      buffer.writeln('- 书名: ${result.name}');
      buffer.writeln('- 作者: ${result.author}');
      buffer.writeln('- 分类: ${result.kind}');
      buffer.writeln('- 最新章节: ${result.latestChapterTitle}');
      buffer.writeln('- 目录URL: ${result.tocUrl}');

      if (result.intro != null && result.intro!.isNotEmpty) {
        final intro = result.intro!.length > 200
            ? '${result.intro!.substring(0, 200)}...'
            : result.intro;
        buffer.writeln('- 简介: $intro');
      }

      if (result.coverUrl != null) {
        buffer.writeln('- 封面: ${result.coverUrl}');
      }

      return buffer.toString();
    } catch (e) {
      return '详情测试失败: $e\n\n请检查:\n1. bookUrl 是否正确\n2. ruleBookInfo 规则是否正确';
    }
  }

  /// 执行目录测试
  Future<String> _executeTocTest(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;
    final tocUrl = input['tocUrl'] as String;
    final bookName = input['bookName'] as String? ?? '测试书籍';

    try {
      AppLogger.instance.info('[ExecutionTools] 执行目录测试: $tocUrl');

      // 转换为 BookSource 对象
      final source = BookSource.fromJson(sourceJson);

      // 创建一个临时 Book 对象
      final book = Book(
        name: bookName,
        author: '',
        bookUrl: tocUrl,
        tocUrl: tocUrl,
        origin: source.bookSourceUrl,
      );

      // 获取章节列表
      final chapters = await _bookSourceEngine.getBookChapters(source, book);

      if (chapters.isEmpty) {
        return '目录解析完成但无章节。\n\n可能原因:\n1. ruleToc.chapterList 配置错误\n2. 页面结构变化';
      }

      // 格式化结果
      final buffer = StringBuffer();
      buffer.writeln('=== 目录测试结果 ===\n');
      buffer.writeln('总章节数: ${chapters.length}\n');

      // 显示前10章
      buffer.writeln('前10章:');
      for (int i = 0; i < chapters.length && i < 10; i++) {
        final chapter = chapters[i];
        buffer.writeln('${i + 1}. ${chapter.title}');
        buffer.writeln('   URL: ${chapter.url}');
      }

      if (chapters.length > 10) {
        buffer.writeln('...\n');

        // 显示最后3章
        buffer.writeln('最后3章:');
        for (int i = chapters.length - 3; i < chapters.length; i++) {
          final chapter = chapters[i];
          buffer.writeln('${i + 1}. ${chapter.title}');
          buffer.writeln('   URL: ${chapter.url}');
        }
      }

      return buffer.toString();
    } catch (e) {
      return '目录测试失败: $e\n\n请检查:\n1. tocUrl 是否正确\n2. ruleToc 规则是否正确';
    }
  }

  /// 执行正文测试
  Future<String> _executeContentTest(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;
    final chapterUrl = input['chapterUrl'] as String;
    final chapterTitle = input['chapterTitle'] as String? ?? '测试章节';

    try {
      AppLogger.instance.info('[ExecutionTools] 执行正文测试: $chapterUrl');

      // 转换为 BookSource 对象
      final source = BookSource.fromJson(sourceJson);

      // 创建一个临时 BookChapter 对象
      final chapter = BookChapter(
        bookUrl: chapterUrl,
        url: chapterUrl,
        title: chapterTitle,
        index: 0,
      );

      // 获取章节内容
      final content = await _bookSourceEngine.getChapterContent(
        source,
        chapter,
      );

      if (content.isEmpty) {
        return '正文解析完成但内容为空。\n\n可能原因:\n1. ruleContent.content 配置错误\n2. 页面结构变化\n3. 内容需要登录访问';
      }

      // 格式化结果
      final buffer = StringBuffer();
      buffer.writeln('=== 正文测试结果 ===\n');
      buffer.writeln('章节: $chapterTitle');
      buffer.writeln('内容长度: ${content.length} 字符\n');

      // 显示内容预览
      buffer.writeln('内容预览 (前500字):');
      buffer.writeln('---');
      final preview = content.length > 500
          ? '${content.substring(0, 500)}...'
          : content;
      buffer.writeln(preview);
      buffer.writeln('---');

      return buffer.toString();
    } catch (e) {
      return '正文测试失败: $e\n\n请检查:\n1. chapterUrl 是否正确\n2. ruleContent 规则是否正确';
    }
  }

  /// 验证 RSS 源
  Future<String> _validateRssSource(Map<String, dynamic> input) async {
    final sourceJson = input['source'] as Map<String, dynamic>;

    try {
      return _validateRssSourceStructure(sourceJson);
    } catch (e) {
      return '验证失败: $e';
    }
  }
}

/// 简单的书源验证器（不需要网络请求）
class SourceValidator {
  /// 验证书源 JSON 是否可以正确反序列化
  static ValidationResult validateBookSource(Map<String, dynamic> json) {
    final errors = <String>[];
    final warnings = <String>[];

    try {
      final source = BookSource.fromJson(json);

      // 检查基本字段
      if (source.bookSourceUrl.isEmpty) {
        errors.add('bookSourceUrl 为空');
      }
      if (source.bookSourceName.isEmpty) {
        errors.add('bookSourceName 为空');
      }

      // 检查搜索配置
      if (source.searchUrl?.isEmpty ?? true) {
        warnings.add('未配置 searchUrl');
      }

      // 检查规则配置
      if (source.ruleSearch == null) {
        warnings.add('未配置 ruleSearch');
      }
      if (source.ruleBookInfo == null) {
        warnings.add('未配置 ruleBookInfo');
      }
      if (source.ruleToc == null) {
        warnings.add('未配置 ruleToc');
      }
      if (source.ruleContent == null) {
        warnings.add('未配置 ruleContent');
      }

      return ValidationResult(
        isValid: errors.isEmpty,
        errors: errors,
        warnings: warnings,
        source: source,
      );
    } catch (e) {
      errors.add('JSON 反序列化失败: $e');
      return ValidationResult(
        isValid: false,
        errors: errors,
        warnings: warnings,
      );
    }
  }

  /// 验证 RSS 源 JSON 是否可以正确反序列化
  static ValidationResult validateRssSource(Map<String, dynamic> json) {
    final errors = <String>[];
    final warnings = <String>[];

    try {
      final source = RssSource.fromJson(json);

      // 检查基本字段
      if (source.sourceUrl.isEmpty) {
        errors.add('sourceUrl 为空');
      }
      if (source.sourceName.isEmpty) {
        errors.add('sourceName 为空');
      }

      // 检查规则配置
      if (source.ruleArticles?.isEmpty ?? true) {
        warnings.add('未配置 ruleArticles');
      }
      if (source.ruleTitle?.isEmpty ?? true) {
        warnings.add('未配置 ruleTitle');
      }
      if (source.ruleLink?.isEmpty ?? true) {
        warnings.add('未配置 ruleLink');
      }

      return ValidationResult(
        isValid: errors.isEmpty,
        errors: errors,
        warnings: warnings,
        rssSource: source,
      );
    } catch (e) {
      errors.add('JSON 反序列化失败: $e');
      return ValidationResult(
        isValid: false,
        errors: errors,
        warnings: warnings,
      );
    }
  }
}

/// 验证结果
class ValidationResult {
  final bool isValid;
  final List<String> errors;
  final List<String> warnings;
  final BookSource? source;
  final RssSource? rssSource;

  const ValidationResult({
    required this.isValid,
    required this.errors,
    required this.warnings,
    this.source,
    this.rssSource,
  });

  @override
  String toString() {
    final buffer = StringBuffer();
    buffer.writeln('验证结果: ${isValid ? "通过" : "失败"}');
    if (errors.isNotEmpty) {
      buffer.writeln('错误: ${errors.join(", ")}');
    }
    if (warnings.isNotEmpty) {
      buffer.writeln('警告: ${warnings.join(", ")}');
    }
    return buffer.toString();
  }
}
