// test/integration/booksource_18/fixture_loader.dart
// 书源 fixture 加载器 - 用于加载测试用 HTML/JSON fixture 文件

import 'dart:convert';
import 'dart:io';

/// Fixture 加载器，用于从文件系统加载测试 fixture
class FixtureLoader {
  final String _basePath;

  FixtureLoader(this._basePath);

  /// 获取 fixture 文件的完整路径
  String _getFixturePath(String sourceName, String fileName) {
    return '$_basePath/fixtures/$sourceName/$fileName';
  }

  /// 加载 HTML fixture 文件内容
  Future<String> loadHtml(String sourceName, String fileName) async {
    final path = _getFixturePath(sourceName, fileName);
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('Fixture not found: $path');
    }
    return await file.readAsString();
  }

  /// 加载 JSON fixture 文件并解析为 Map
  Future<Map<String, dynamic>> loadJson(
    String sourceName,
    String fileName,
  ) async {
    final content = await loadHtml(sourceName, fileName);
    return jsonDecode(content) as Map<String, dynamic>;
  }

  /// 检查 fixture 是否存在
  Future<bool> fixtureExists(String sourceName, String fileName) async {
    final path = _getFixturePath(sourceName, fileName);
    return await File(path).exists();
  }

  /// 加载书源状态配置
  Future<Map<String, dynamic>> loadSourceStatus() async {
    final path = '$_basePath/fixtures/source_status.json';
    final file = File(path);
    if (!await file.exists()) {
      throw FileSystemException('Source status not found: $path');
    }
    final content = await file.readAsString();
    return jsonDecode(content) as Map<String, dynamic>;
  }

  /// 获取所有已完成的书源列表
  Future<List<String>> getCompletedSources() async {
    final status = await loadSourceStatus();
    final sources = status['sources'] as Map<String, dynamic>;
    return sources.entries
        .where((e) => (e.value as Map)['status'] == 'completed')
        .map((e) => e.key)
        .toList();
  }

  /// 获取书源的 fixture 文件列表
  Future<List<String>> getSourceFixtures(String sourceName) async {
    final status = await loadSourceStatus();
    final sources = status['sources'] as Map<String, dynamic>;
    final source = sources[sourceName] as Map<String, dynamic>?;
    if (source == null) return [];
    return List<String>.from(source['fixtures'] ?? []);
  }
}

/// 书源规则测试配置
class BookSourceTestConfig {
  final String sourceName;
  final String displayName;
  final String baseUrl;
  final List<String> ruleTypes;
  final Map<String, dynamic> searchRule;
  final Map<String, dynamic> bookInfoRule;
  final Map<String, dynamic> tocRule;
  final Map<String, dynamic> contentRule;

  BookSourceTestConfig({
    required this.sourceName,
    required this.displayName,
    required this.baseUrl,
    required this.ruleTypes,
    required this.searchRule,
    required this.bookInfoRule,
    required this.tocRule,
    required this.contentRule,
  });
}

/// 测试预期结果
class ExpectedResult {
  final String? bookName;
  final String? author;
  final String? coverUrl;
  final String? intro;
  final String? lastChapter;
  final List<String>? chapterNames;
  final String? content;

  ExpectedResult({
    this.bookName,
    this.author,
    this.coverUrl,
    this.intro,
    this.lastChapter,
    this.chapterNames,
    this.content,
  });
}
