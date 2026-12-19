@Tags(['network', 'integration'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/network/adaptive_fetcher.dart';
import 'package:legado_ios/services/rss/rss_content_service.dart';
import 'package:legado_ios/services/rss/rss_parser.dart';
import 'package:legado_ios/services/rss/rss_sort_url_resolver.dart';
import 'package:legado_ios/services/rss/rss_video_extractor.dart';
import 'package:legado_ios/services/rss/readability_service.dart';
import 'package:legado_ios/utils/lenient_json_decoder.dart';
import 'package:legado_ios/utils/network_utils.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

/// 允许真实 HTTP 请求，绕过 TestWidgets 默认 400 拦截。
class _AllowRealHttpOverrides extends HttpOverrides {}

/// 是否执行需要真实网络的回归测试。
///
/// 运行方式：
/// `flutter test --dart-define=RUN_LIVE_TESTS=true test/integration/rss_reader_regression_test.dart`
const bool _runLiveTests = bool.fromEnvironment(
  'RUN_LIVE_TESTS',
  defaultValue: false,
);

void main() {
  group('RSS 回归 fixture', () {
    test('仓库内置 RSS fixture 可用于活体回归抽样', () async {
      final repoDir = _findRepoRoot();
      final fixturePaths = <String>[
        _existingFixturePath(repoDir, 'rss_5.json'),
        _existingFixturePath(repoDir, 'rss_48.json'),
        _existingFixturePath(repoDir, 'rss_127.json'),
      ];

      final selectedSources = <RssSource>[];
      for (final filePath in fixturePaths) {
        final file = File(filePath);
        expect(file.existsSync(), isTrue, reason: '缺少 RSS fixture: $filePath');
        final raw = jsonDecode(await file.readAsString()) as List<dynamic>;
        selectedSources.addAll(
          raw
              .whereType<Map<String, dynamic>>()
              .map((item) => RssSource.fromJson(_normalizeSourceJson(item)))
              .where(
                (source) =>
                    source.enabled && source.sourceUrl.trim().isNotEmpty,
              ),
        );
      }

      expect(selectedSources, isNotEmpty, reason: 'RSS fixture 未解析出可用源');
    });
  });

  if (!_runLiveTests) return;

  HttpOverrides.global = _AllowRealHttpOverrides();
  TestWidgetsFlutterBinding.ensureInitialized();

  group('RSS 阅读器专项回归', () {
    test('样例源抓取/正文提取/视频识别回归', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});

      final repoDir = _findRepoRoot();
      final exampleFiles = <String>[
        _existingFixturePath(repoDir, 'rss_5.json'),
        _existingFixturePath(repoDir, 'rss_48.json'),
        _existingFixturePath(repoDir, 'rss_127.json'),
      ];

      final selectedSources = <RssSource>[];
      for (final filePath in exampleFiles) {
        final file = File(filePath);
        if (!file.existsSync()) continue;

        final raw = jsonDecode(await file.readAsString()) as List<dynamic>;
        final parsed = raw
            .map(
              (item) => RssSource.fromJson(
                _normalizeSourceJson(item as Map<String, dynamic>),
              ),
            )
            .where(
              (source) => source.enabled && source.sourceUrl.trim().isNotEmpty,
            )
            .toList();

        final likelySources = parsed.where(_isLikelyReadableSource).toList();
        if (likelySources.isNotEmpty) {
          // 每个样例文件最多抽 3 个更像“可阅读”的源。
          selectedSources.addAll(likelySources.take(3));
        } else {
          // 兜底至少保留 1 个源，便于定位样本问题。
          selectedSources.addAll(parsed.take(1));
        }
      }

      final dedupedSources = <RssSource>[];
      final seenKeys = <String>{};
      for (final source in selectedSources) {
        final key = '${source.sourceName}|${source.sourceUrl}';
        if (seenKeys.add(key)) {
          dedupedSources.add(source);
        }
      }

      expect(dedupedSources.isNotEmpty, true, reason: '样例源为空，无法执行回归');

      final benchmarkSources = _buildBenchmarkSources();
      final allSources = <RssSource>[
        ...dedupedSources.take(4),
        ...benchmarkSources,
      ];
      final benchmarkUrlSet = benchmarkSources.map((s) => s.sourceUrl).toSet();

      final fetcher = AdaptiveFetcher.instance;
      final resolver = RssSortUrlResolver.instance;
      final contentService = RssContentService();
      final videoExtractor = RssVideoExtractor();
      final readabilityService = ReadabilityService();

      final resultCases = <Map<String, dynamic>>[];
      var parseSuccessCount = 0;
      var contentSuccessCount = 0;
      var videoDetectedCount = 0;

      for (final source in allSources) {
        final caseResult = <String, dynamic>{
          'sourceName': source.sourceName,
          'sourceUrl': source.sourceUrl,
          'sourceType': benchmarkUrlSet.contains(source.sourceUrl)
              ? 'benchmark'
              : 'example',
          'status': 'failed',
          'error': '',
          'listUrl': '',
          'responseStatusCode': 0,
          'responsePreview': '',
          'fetchStrategy': '',
          'parsedArticles': 0,
          'contentExtracted': false,
          'contentLength': 0,
          'contentSource': '',
          'videoCount': 0,
          'adMarkerResidual': false,
        };

        try {
          final sortEntries = await resolver.resolve(source);
          final entry = sortEntries.firstWhere((item) {
            final url = item.url.trim();
            return url.startsWith('http://') || url.startsWith('https://');
          }, orElse: () => sortEntries.first);

          final listUrl = _normalizePageUrl(entry.url);
          final requestUrl = _toAbsoluteUrl(source.sourceUrl, listUrl);
          caseResult['listUrl'] = requestUrl;

          final headers = _buildHeaders(source.header);
          var fetchStrategy = 'adaptive_fetcher';
          final fetchResult = await fetcher.fetch(
            url: requestUrl,
            headers: headers.isEmpty ? null : headers,
            timeout: const Duration(seconds: 15),
          );
          var responseStatusCode = fetchResult.response.statusCode;
          var body = fetchResult.response.body ?? '';

          // 在 flutter test 环境中，AdaptiveFetcher 常见返回 400 + 空体，回归时用 Dio 兜底。
          if ((responseStatusCode >= 400 || body.trim().isEmpty) &&
              requestUrl.startsWith('http')) {
            final dioResponse = await _fetchByDio(requestUrl, headers);
            responseStatusCode = dioResponse.statusCode;
            body = dioResponse.body;
            fetchStrategy = 'dio_fallback';
          }

          caseResult['responseStatusCode'] = responseStatusCode;
          caseResult['responsePreview'] = body.length <= 120
              ? body
              : body.substring(0, 120);
          caseResult['fetchStrategy'] = fetchStrategy;

          final parsed = await RssParser.parse(
            source: source,
            sortName: entry.name,
            sortUrl: requestUrl,
            responseUrl: fetchResult.response.url,
            body: body,
          );
          caseResult['parsedArticles'] = parsed.articles.length;

          var hasParsedArticle = false;
          if (parsed.articles.isNotEmpty) {
            parseSuccessCount++;
            hasParsedArticle = true;
          }

          final article = _pickCandidateArticle(parsed.articles);
          if (article != null) {
            String normalizedContent = '';
            String contentSource = '';

            try {
              final fetchedContent = await contentService.fetchContent(
                article: article,
                source: source,
                useReadability: true,
              );
              normalizedContent = fetchedContent?.trim() ?? '';
              if (normalizedContent.isNotEmpty) {
                contentSource = 'fetch_content';
              }
            } catch (_) {
              // 忽略正文抓取异常，继续尝试使用列表内已有正文。
            }

            if (normalizedContent.isEmpty) {
              final absoluteArticleUrl = _toAbsoluteUrl(
                source.sourceUrl,
                article.link,
              );
              final articleResponse = await _fetchByDio(
                absoluteArticleUrl,
                headers,
              );
              final articleHtml = articleResponse.body.trim();
              if (articleHtml.isNotEmpty &&
                  articleResponse.statusCode >= 200 &&
                  articleResponse.statusCode < 300) {
                final readabilityResult = readabilityService.parse(
                  articleHtml,
                  baseUrl: absoluteArticleUrl,
                );
                normalizedContent = readabilityResult.content?.trim() ?? '';
                if (normalizedContent.isNotEmpty) {
                  contentSource = 'dio_readability';
                }
              }
            }

            if (normalizedContent.isEmpty) {
              normalizedContent = (article.content ?? '').trim();
              if (normalizedContent.isNotEmpty) {
                contentSource = 'article_content';
              }
            }

            caseResult['contentExtracted'] = normalizedContent.isNotEmpty;
            caseResult['contentLength'] = normalizedContent.length;
            caseResult['contentSource'] = contentSource;

            if (normalizedContent.isNotEmpty) {
              contentSuccessCount++;
              final videos = videoExtractor.extractVideos(
                normalizedContent,
                baseUrl: article.link,
              );
              caseResult['videoCount'] = videos.length;
              if (videos.isNotEmpty) {
                videoDetectedCount++;
              }
              caseResult['adMarkerResidual'] = _containsAdMarkers(
                normalizedContent,
              );
            }
          }

          final hasContent = caseResult['contentExtracted'] == true;
          if (hasContent) {
            caseResult['status'] = 'ok';
          } else if (hasParsedArticle) {
            caseResult['status'] = 'parsed_only';
          } else {
            caseResult['status'] = 'no_articles';
          }
        } catch (error) {
          caseResult['error'] = error.toString();
        }

        resultCases.add(caseResult);
      }

      final report = <String, dynamic>{
        'generatedAt': DateTime.now().toIso8601String(),
        'totalSources': allSources.length,
        'exampleSourceCount': allSources.length - benchmarkSources.length,
        'benchmarkSourceCount': benchmarkSources.length,
        'parseSuccessCount': parseSuccessCount,
        'contentSuccessCount': contentSuccessCount,
        'videoDetectedCount': videoDetectedCount,
        'cases': resultCases,
      };

      final reportDir = Directory(p.join(repoDir.path, 'docs', 'test_results'));
      if (!reportDir.existsSync()) {
        reportDir.createSync(recursive: true);
      }

      final fileName =
          'rss_reader_regression_${DateTime.now().toIso8601String().split('T').first.replaceAll('-', '')}.json';
      final reportFile = File(p.join(reportDir.path, fileName));
      await reportFile.writeAsString(
        const JsonEncoder.withIndent('  ').convert(report),
      );

      // 输出报告文件路径，便于本地排查。
      // ignore: avoid_print
      print('RSS 回归报告已生成: ${reportFile.path}');

      expect(resultCases.isNotEmpty, true);
    }, timeout: const Timeout(Duration(minutes: 12)));
  });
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

String _existingFixturePath(Directory repoDir, String fileName) {
  final candidates = <String>[
    p.join(repoDir.path, 'test', 'fixtures', fileName),
    p.join(repoDir.path, 'sources', fileName),
    p.join(repoDir.parent.path, 'example', fileName),
  ];

  // 从 git worktree 解析主仓库根目录，补充主仓库 sources/ 候选
  final mainRepoRoot = _findMainRepoRoot();
  if (mainRepoRoot != null) {
    candidates.add(p.join(mainRepoRoot, 'sources', fileName));
  }

  for (final candidate in candidates) {
    if (File(candidate).existsSync()) {
      return candidate;
    }
  }

  return candidates.first;
}

String? _findMainRepoRoot() {
  final gitFile = File(p.join(Directory.current.path, '.git'));
  if (!gitFile.existsSync()) return null;
  final content = gitFile.readAsStringSync().trim();
  if (!content.startsWith('gitdir: ')) return null;
  final gitDir = content.substring(7).trim();
  return p.dirname(p.dirname(p.dirname(gitDir)));
}

String _normalizePageUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return trimmed;
  return trimmed.replaceAll('{{page}}', '1');
}

String _toAbsoluteUrl(String baseUrl, String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return trimmed;
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  if (trimmed.startsWith('//')) {
    return 'https:$trimmed';
  }
  return NetworkUtils.getAbsoluteURL(baseUrl, trimmed);
}

RssArticle? _pickCandidateArticle(List<RssArticle> articles) {
  for (final article in articles) {
    if (article.link.trim().isNotEmpty) {
      return article;
    }
  }
  return null;
}

Map<String, String> _buildHeaders(String? rawHeader) {
  if (rawHeader == null || rawHeader.trim().isEmpty) {
    return <String, String>{};
  }

  final trimmed = rawHeader.trim();
  final decoded = LenientJsonDecoder.decode(trimmed);
  final headers = <String, String>{};

  if (decoded is Map) {
    for (final entry in decoded.entries) {
      final key = entry.key.toString().trim();
      final value = entry.value?.toString() ?? '';
      if (key.isNotEmpty && value.isNotEmpty) {
        headers[key] = value;
      }
    }
    return headers;
  }

  final lines = trimmed.split(RegExp(r'\r?\n'));
  for (final line in lines) {
    final index = line.indexOf(':');
    if (index <= 0) continue;
    final key = line.substring(0, index).trim();
    final value = line.substring(index + 1).trim();
    if (key.isNotEmpty && value.isNotEmpty) {
      headers[key] = value;
    }
  }

  return headers;
}

bool _containsAdMarkers(String html) {
  final lower = html.toLowerCase();
  const markers = <String>[
    'googlesyndication',
    'doubleclick',
    'adservice',
    'ad-',
    'advert',
    'sponsor',
    'tracker',
    'popup',
  ];

  for (final marker in markers) {
    if (lower.contains(marker)) {
      return true;
    }
  }
  return false;
}

bool _isLikelyReadableSource(RssSource source) {
  final sourceUrl = source.sourceUrl.trim();
  if (!sourceUrl.startsWith('http://') && !sourceUrl.startsWith('https://')) {
    return false;
  }

  final name = source.sourceName.toLowerCase();
  if (name.contains('仓库') ||
      name.contains('教程') ||
      name.contains('软件') ||
      name.contains('导航')) {
    return false;
  }

  final hasRuleArticles = source.ruleArticles?.trim().isNotEmpty == true;
  final hasRuleLink = source.ruleLink?.trim().isNotEmpty == true;
  final sortUrl = source.sortUrl?.toLowerCase() ?? '';

  if (hasRuleArticles && hasRuleLink) return true;
  if (sourceUrl.contains('rss') || sourceUrl.contains('feed')) return true;
  if (sortUrl.contains('rss') || sortUrl.contains('feed')) return true;

  return !source.singleUrl;
}

List<RssSource> _buildBenchmarkSources() {
  return const <RssSource>[
    RssSource(
      sourceName: 'Ars Technica RSS',
      sourceUrl: 'https://feeds.arstechnica.com/arstechnica/index',
      enabled: true,
      enableJs: true,
    ),
    RssSource(
      sourceName: 'Engadget RSS',
      sourceUrl: 'https://www.engadget.com/rss.xml',
      enabled: true,
      enableJs: true,
    ),
    RssSource(
      sourceName: 'The Verge RSS',
      sourceUrl: 'https://www.theverge.com/rss/index.xml',
      enabled: true,
      enableJs: true,
    ),
    RssSource(
      sourceName: 'TED Talks Daily (SD video)',
      sourceUrl: 'https://feeds.feedburner.com/tedtalks_video',
      enabled: true,
      enableJs: true,
    ),
  ];
}

Map<String, dynamic> _normalizeSourceJson(Map<String, dynamic> source) {
  final normalized = Map<String, dynamic>.from(source);
  const mapping = <String, String>{
    'sourceUrl': 'source_url',
    'sourceName': 'source_name',
    'sourceIcon': 'source_icon',
    'sourceGroup': 'source_group',
    'sourceComment': 'source_comment',
    'variableComment': 'variable_comment',
    'jsLib': 'js_lib',
    'enabledCookieJar': 'enabled_cookie_jar',
    'concurrentRate': 'concurrent_rate',
    'loginUrl': 'login_url',
    'loginUi': 'login_ui',
    'loginCheckJs': 'login_check_js',
    'coverDecodeJs': 'cover_decode_js',
    'sortUrl': 'sort_url',
    'singleUrl': 'single_url',
    'articleStyle': 'article_style',
    'ruleArticles': 'rule_articles',
    'ruleNextPage': 'rule_next_page',
    'ruleTitle': 'rule_title',
    'rulePubDate': 'rule_pub_date',
    'ruleDescription': 'rule_description',
    'ruleImage': 'rule_image',
    'ruleLink': 'rule_link',
    'ruleContent': 'rule_content',
    'contentWhitelist': 'content_whitelist',
    'contentBlacklist': 'content_blacklist',
    'shouldOverrideUrlLoading': 'should_override_url_loading',
    'enableJs': 'enable_js',
    'loadWithBaseUrl': 'load_with_base_url',
    'injectJs': 'inject_js',
    'contentRenderMode': 'content_render_mode',
    'lastUpdateTime': 'last_update_time',
    'customOrder': 'custom_order',
  };

  mapping.forEach((camel, snake) {
    if (normalized.containsKey(camel) && !normalized.containsKey(snake)) {
      normalized[snake] = normalized[camel];
    }
  });

  return normalized;
}

class _SimpleHttpResponse {
  _SimpleHttpResponse({required this.statusCode, required this.body});

  final int statusCode;
  final String body;
}

Future<_SimpleHttpResponse> _fetchByDio(
  String url,
  Map<String, String> headers,
) async {
  try {
    final response = await Dio().get<String>(
      url,
      options: Options(
        responseType: ResponseType.plain,
        headers: headers.isEmpty ? null : headers,
        validateStatus: (_) => true,
      ),
    );
    return _SimpleHttpResponse(
      statusCode: response.statusCode ?? 0,
      body: response.data ?? '',
    );
  } catch (_) {
    return _SimpleHttpResponse(statusCode: 0, body: '');
  }
}
