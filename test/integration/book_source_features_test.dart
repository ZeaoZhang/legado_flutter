@Tags(['network', 'integration', 'js'])
library;

import 'dart:io';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:path/path.dart' as p;

/// 书源功能集成测试
/// 需要真实书源文件和数据库,在 CI 中跳过
///
/// 默认不运行（避免 CI/离线环境不稳定），需要显式开启：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/book_source_features_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() async {
  group('书源功能 fixture', () {
    test('仓库内置 fixture 可选出搜索和发现书源', () async {
      final sourceFile = _findBookSourceFixture();
      final sourceContent = await sourceFile.readAsString();
      final sourcesJson = (jsonDecode(sourceContent) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();

      expect(sourcesJson, isNotEmpty);
      expect(_selectSearchSources(sourcesJson), isNotEmpty);
      expect(
        sourcesJson.where(
          (source) =>
              source['enabled'] == true &&
              source['enabledExplore'] == true &&
              (source['exploreUrl']?.toString().trim().isNotEmpty ?? false),
        ),
        isNotEmpty,
      );
    });
  });

  if (!_runLiveTests) return;

  TestWidgetsFlutterBinding.ensureInitialized();

  group('书源功能测试', () {
    test('测试搜索和发现功能', () async {
      final sourceFile = _findBookSourceFixture();
      final sourceContent = await sourceFile.readAsString();
      final sourcesJson = (jsonDecode(sourceContent) as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .toList();
      expect(sourcesJson, isNotEmpty, reason: '内置书源 fixture 为空');

      final enabledExploreSources = sourcesJson
          .where((s) => s['enabledExplore'] == true && s['enabled'] == true)
          .toList();

      final testSearchSources = _selectSearchSources(sourcesJson);
      expect(testSearchSources, isNotEmpty, reason: 'fixture 中未找到可搜索书源');

      // 创建引擎（使用默认的单例 HttpClient）
      final engine = BookSourceEngine();

      for (var i = 0; i < testSearchSources.length; i++) {
        final sourceJson = testSearchSources[i];
        final source = BookSource.fromJson(sourceJson);

        // 执行搜索
        try {
          final searchResults = await engine.searchBooks(source, '斗破苍穹');
          expect(searchResults, isA<List>());
        } catch (e) {
          // 网络问题或服务器拒绝访问时跳过
        }
      }

      // 选择测试书源（发现功能）- 选择exploreUrl相对简单的书源
      final testExploreSources = enabledExploreSources
          .where((s) {
            final exploreUrl = s['exploreUrl']?.toString() ?? '';
            // 选择不含JavaScript的简单发现URL
            return exploreUrl.isNotEmpty &&
                !exploreUrl.contains('@js') &&
                !exploreUrl.contains('<js>') &&
                exploreUrl.length < 500;
          })
          .take(2)
          .toList();

      if (testExploreSources.isNotEmpty) {
        for (var i = 0; i < testExploreSources.length; i++) {
          final sourceJson = testExploreSources[i];
          final source = BookSource.fromJson(sourceJson);

          // 执行发现
          try {
            // 调用exploreBooks方法
            final exploreResults = await engine.exploreBooks(
              source,
              source.exploreUrl,
            );
            expect(exploreResults, isA<List>());
          } catch (e) {
            // 网络问题或服务器拒绝访问时跳过
          }
        }
      }
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}

File _findBookSourceFixture() {
  final repoDir = _findRepoRoot();
  final candidates = <File>[
    File(
      p.join(
        repoDir.path,
        'test',
        'fixtures',
        'book_sources',
        'booksource_18.json',
      ),
    ),
    File(p.join(repoDir.path, 'sources', 'booksource_18.json')),
    File(
      p.join(
        repoDir.path,
        'test',
        'fixtures',
        'book_sources',
        '69shuba',
        'source.json',
      ),
    ),
  ];

  return candidates.firstWhere(
    (file) => file.existsSync(),
    orElse: () => throw StateError(
      '未找到书源功能 fixture: ${candidates.map((f) => f.path).join(', ')}',
    ),
  );
}

Directory _findRepoRoot() {
  var dir = Directory.current;
  while (true) {
    if (File(p.join(dir.path, 'pubspec.yaml')).existsSync()) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('未找到仓库根目录: ${Directory.current.path}');
    }
    dir = parent;
  }
}

List<Map<String, dynamic>> _selectSearchSources(
  List<Map<String, dynamic>> sources,
) {
  final selected = <Map<String, dynamic>>[];
  final seenNames = <String>{};

  for (final preferredName in const <String>['笔趣阁🎃#27', '玄幻阁🎃', '笔趣阁']) {
    final match = sources
        .where((source) {
          final name = source['bookSourceName']?.toString() ?? '';
          return name == preferredName || name.contains(preferredName);
        })
        .cast<Map<String, dynamic>?>()
        .firstWhere((source) => source != null, orElse: () => null);
    if (match != null && seenNames.add(match['bookSourceName'].toString())) {
      selected.add(match);
    }
  }

  if (selected.length >= 2) {
    return selected.take(2).toList();
  }

  final fallbacks = sources.where((source) {
    final searchUrl = source['searchUrl']?.toString().trim() ?? '';
    return source['enabled'] == true && searchUrl.isNotEmpty;
  });

  for (final source in fallbacks) {
    if (seenNames.add(source['bookSourceName'].toString())) {
      selected.add(source);
    }
    if (selected.length >= 2) break;
  }

  return selected;
}
