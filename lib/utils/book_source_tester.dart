import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/apis/network/http_client.dart';
import 'package:legado_ios/apis/network/network_str_response.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';
import 'package:html/parser.dart' show parse;

/// 书源测试工具
///
/// 用于诊断和测试书源的完整功能（搜索、详情、目录、正文）
class BookSourceTester {
  final HttpClient _httpClient;
  final RuleAnalyzer _ruleAnalyzer;
  final BookSourceEngine _engine;

  BookSourceTester({
    HttpClient? httpClient,
    RuleAnalyzer? ruleAnalyzer,
    BookSourceEngine? engine,
  }) : _httpClient = httpClient ?? HttpClient(),
       _ruleAnalyzer = ruleAnalyzer ?? RuleAnalyzer(),
       _engine =
           engine ??
           BookSourceEngine(httpClient: httpClient, ruleAnalyzer: ruleAnalyzer);

  /// 测试发现URL
  ///
  /// 返回详细的诊断信息
  Future<Map<String, dynamic>> testExploreUrl(
    BookSource source,
    String exploreUrl,
  ) async {
    final result = <String, dynamic>{
      'success': false,
      'url': exploreUrl,
      'steps': <String>[],
      'errors': <String>[],
      'warnings': <String>[],
      'books': <Map<String, dynamic>>[],
    };

    try {
      result['steps'].add('步骤1: 发送HTTP请求');
      AppLogger.instance.debug('[TEST] Testing URL: $exploreUrl');

      // 发送请求
      final response = await _httpClient.request(
        url: exploreUrl,
        headers: {
          'User-Agent':
              'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36',
          'Accept':
              'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        },
      );

      final networkResponse = NetworkStrResponse.fromResponse(response);

      if (!networkResponse.isSuccess) {
        result['errors'].add('HTTP请求失败: ${networkResponse.error}');
        return result;
      }

      result['steps'].add('步骤2: HTTP请求成功 (${response.statusCode})');
      result['httpStatus'] = response.statusCode;
      result['contentLength'] = networkResponse.body?.length ?? 0;

      // 检查响应内容
      if (networkResponse.body == null || networkResponse.body!.isEmpty) {
        result['errors'].add('响应内容为空');
        return result;
      }

      result['steps'].add('步骤3: 解析HTML结构');

      // 解析HTML
      final document = parse(networkResponse.body!);
      final bodyText = document.body?.text ?? '';

      result['steps'].add('步骤4: 检测内容类型');

      // 检测是否需要登录
      if (bodyText.contains('登录') &&
          bodyText.contains('注册') &&
          bodyText.length < 5000) {
        result['warnings'].add('⚠️ 页面可能需要登录才能访问完整内容');
      }

      // 测试书源规则
      if (source.ruleExplore != null) {
        result['steps'].add('步骤5: 测试解析规则');

        final rule = source.ruleExplore!;

        // 测试 bookList 规则
        if (rule.bookList != null && rule.bookList!.isNotEmpty) {
          result['steps'].add('  5.1: 测试 bookList 规则: ${rule.bookList}');

          try {
            final bookElements = await _ruleAnalyzer.analyze(
              rule.bookList!,
              networkResponse.body!,
              baseUrl: networkResponse.url,
            );

            if (bookElements is List) {
              result['bookListCount'] = bookElements.length;
              result['steps'].add('    ✅ 找到 ${bookElements.length} 个书籍元素');

              if (bookElements.isEmpty) {
                result['warnings'].add('bookList 规则未匹配到任何元素');

                // 尝试诊断原因
                await _diagnoseBookListIssue(
                  networkResponse.body!,
                  rule.bookList!,
                  result,
                );
              } else {
                // 测试提取第一个书籍的信息
                await _testBookExtraction(
                  bookElements[0],
                  rule,
                  networkResponse.url,
                  result,
                );
              }
            } else {
              result['warnings'].add(
                'bookList 规则返回了非列表类型: ${bookElements.runtimeType}',
              );
            }
          } catch (e, stackTrace) {
            result['errors'].add('bookList 规则执行失败: $e');
            AppLogger.instance.debug('[TEST] Stack trace: $stackTrace');
          }
        } else {
          result['errors'].add('书源未配置 bookList 规则');
        }
      } else {
        result['errors'].add('书源未配置发现规则 (ruleExplore)');
      }

      result['success'] = (result['errors'] as List).isEmpty;
    } catch (e, stackTrace) {
      result['errors'].add('测试过程出错: $e');
      AppLogger.instance.debug('[TEST] Error: $e');
      AppLogger.instance.debug('[TEST] Stack trace: $stackTrace');
    }

    return result;
  }

  /// 诊断 bookList 规则问题
  Future<void> _diagnoseBookListIssue(
    String html,
    String bookListRule,
    Map<String, dynamic> result,
  ) async {
    result['steps'].add('  5.2: 诊断 bookList 规则');

    // 解析HTML
    final document = parse(html);

    // 检查常见的列表容器
    final possibleContainers = [
      'ol',
      'ul',
      'div.book-list',
      'div.booklist',
      'div.list',
      '.book-item',
      '.item',
    ];

    result['diagnosis'] = <String, dynamic>{};

    for (final selector in possibleContainers) {
      try {
        final elements = document.querySelectorAll(selector);
        if (elements.isNotEmpty) {
          result['diagnosis'][selector] = elements.length;
        }
      } catch (e) {
        // Ignore
      }
    }

    // 检查 li 元素
    final liElements = document.querySelectorAll('li');
    if (liElements.isNotEmpty) {
      result['steps'].add('    💡 发现 ${liElements.length} 个 <li> 元素');

      // 检查第一个 li 的结构
      if (liElements.isNotEmpty) {
        final firstLi = liElements.first;
        final hasH3 = firstLi.querySelector('h3') != null;
        final hasLink = firstLi.querySelector('a') != null;
        final hasImg = firstLi.querySelector('img') != null;

        result['steps'].add('    第一个 <li> 结构:');
        result['steps'].add('      - 包含 <h3>: $hasH3');
        result['steps'].add('      - 包含 <a>: $hasLink');
        result['steps'].add('      - 包含 <img>: $hasImg');

        if (hasH3 && hasLink) {
          result['suggestions'] = [
            '建议使用 CSS 选择器: li',
            '或者: ol > li',
            '或者: tag.li',
          ];
        }
      }
    }

    // 检查 ol 元素
    final olElements = document.querySelectorAll('ol');
    if (olElements.isNotEmpty) {
      result['steps'].add('    💡 发现 ${olElements.length} 个 <ol> 元素');
    }
  }

  /// 测试书籍信息提取
  Future<void> _testBookExtraction(
    dynamic bookElement,
    ExploreRule rule,
    String baseUrl,
    Map<String, dynamic> result,
  ) async {
    result['steps'].add('  5.3: 测试提取第一本书的信息');

    final bookInfo = <String, dynamic>{};

    // 测试书名提取
    if (rule.name != null && rule.name!.isNotEmpty) {
      try {
        final name = await _ruleAnalyzer.analyze(
          rule.name!,
          bookElement,
          baseUrl: baseUrl,
        );
        bookInfo['name'] = name?.toString() ?? '';
        result['steps'].add('    ✅ 书名: ${bookInfo['name']}');
      } catch (e) {
        result['warnings'].add('提取书名失败: $e');
      }
    }

    // 测试作者提取
    if (rule.author != null && rule.author!.isNotEmpty) {
      try {
        final author = await _ruleAnalyzer.analyze(
          rule.author!,
          bookElement,
          baseUrl: baseUrl,
        );
        bookInfo['author'] = author?.toString() ?? '';
        result['steps'].add('    ✅ 作者: ${bookInfo['author']}');
      } catch (e) {
        result['warnings'].add('提取作者失败: $e');
      }
    }

    // 测试书籍URL提取
    if (rule.bookUrl != null && rule.bookUrl!.isNotEmpty) {
      try {
        final bookUrl = await _ruleAnalyzer.analyze(
          rule.bookUrl!,
          bookElement,
          baseUrl: baseUrl,
        );
        bookInfo['bookUrl'] = bookUrl?.toString() ?? '';
        result['steps'].add('    ✅ 书籍URL: ${bookInfo['bookUrl']}');
      } catch (e) {
        result['warnings'].add('提取书籍URL失败: $e');
      }
    }

    if (bookInfo.isNotEmpty) {
      result['books'].add(bookInfo);
    }
  }

  /// 打印测试结果
  void printTestResult(Map<String, dynamic> result) {
    AppLogger.instance.debug('\n========================================');
    AppLogger.instance.debug('  书源发现功能测试结果');
    AppLogger.instance.debug('========================================\n');

    AppLogger.instance.debug('URL: ${result['url']}\n');

    if (result['httpStatus'] != null) {
      AppLogger.instance.debug('HTTP 状态: ${result['httpStatus']}');
      AppLogger.instance.debug('内容长度: ${result['contentLength']} 字节\n');
    }

    AppLogger.instance.debug('执行步骤:');
    for (final step in result['steps'] as List) {
      AppLogger.instance.debug('  $step');
    }

    if ((result['warnings'] as List).isNotEmpty) {
      AppLogger.instance.debug('\n⚠️ 警告:');
      for (final warning in result['warnings'] as List) {
        AppLogger.instance.debug('  $warning');
      }
    }

    if ((result['errors'] as List).isNotEmpty) {
      AppLogger.instance.debug('\n❌ 错误:');
      for (final error in result['errors'] as List) {
        AppLogger.instance.debug('  $error');
      }
    }

    if (result['diagnosis'] != null) {
      AppLogger.instance.debug('\n🔍 诊断信息:');
      final diagnosis = result['diagnosis'] as Map<String, dynamic>;
      diagnosis.forEach((key, value) {
        AppLogger.instance.debug('  $key: $value 个元素');
      });
    }

    if (result['suggestions'] != null) {
      AppLogger.instance.debug('\n💡 建议:');
      for (final suggestion in result['suggestions'] as List) {
        AppLogger.instance.debug('  $suggestion');
      }
    }

    if ((result['books'] as List).isNotEmpty) {
      AppLogger.instance.debug('\n📚 提取的书籍信息:');
      for (final book in result['books'] as List) {
        final bookMap = book as Map<String, dynamic>;
        AppLogger.instance.debug('  书名: ${bookMap['name']}');
        AppLogger.instance.debug('  作者: ${bookMap['author']}');
        AppLogger.instance.debug('  URL: ${bookMap['bookUrl']}');
      }
    }

    AppLogger.instance.debug('\n========================================');
    if (result['success'] == true) {
      AppLogger.instance.debug('✅ 测试通过');
    } else {
      AppLogger.instance.debug('❌ 测试失败');
    }
    AppLogger.instance.debug('========================================\n');
  }

  /// 测试搜索功能
  ///
  /// 返回详细的诊断信息
  Future<Map<String, dynamic>> testSearchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
  }) async {
    final result = <String, dynamic>{
      'success': false,
      'phase': 'search',
      'steps': <String>[],
      'errors': <String>[],
      'warnings': <String>[],
      'booksCount': 0,
      'books': <Map<String, dynamic>>[],
    };

    try {
      result['steps'].add('步骤1: 检查搜索配置');
      if (source.searchUrl == null || source.searchUrl!.isEmpty) {
        result['errors'].add('书源未配置搜索URL');
        return result;
      }

      result['steps'].add('步骤2: 执行搜索 (关键词: $keyword, 页码: $page)');
      final books = await _engine.searchBooks(source, keyword, page: page);

      result['booksCount'] = books.length;
      result['steps'].add('步骤3: 搜索完成，找到 ${books.length} 本书');

      if (books.isEmpty) {
        result['warnings'].add('搜索结果为空');
      } else {
        // 提取前3本书的摘要信息
        final booksToShow = books.take(3);
        for (final book in booksToShow) {
          result['books'].add({
            'name': book.name,
            'author': book.author,
            'bookUrl': book.bookUrl,
            'coverUrl': book.coverUrl,
            'intro': book.intro?.substring(
              0,
              book.intro!.length > 50 ? 50 : book.intro!.length,
            ),
          });
        }
        result['steps'].add('步骤4: 提取了前 ${booksToShow.length} 本书的信息');
      }

      result['success'] = books.isNotEmpty;
    } catch (e, stackTrace) {
      result['errors'].add('搜索过程出错: $e');
      AppLogger.instance.debug('[TEST SEARCH] Error: $e');
      AppLogger.instance.debug('[TEST SEARCH] Stack trace: $stackTrace');
    }

    return result;
  }

  /// 测试书籍详情功能
  ///
  /// 返回详细的诊断信息
  Future<Map<String, dynamic>> testBookInfo(
    BookSource source,
    String bookUrl,
  ) async {
    final result = <String, dynamic>{
      'success': false,
      'phase': 'bookInfo',
      'steps': <String>[],
      'errors': <String>[],
      'warnings': <String>[],
      'book': <String, dynamic>{},
    };

    try {
      result['steps'].add('步骤1: 检查详情配置');
      if (source.ruleBookInfo == null) {
        result['errors'].add('书源未配置详情规则');
        return result;
      }

      result['steps'].add(
        '步骤2: 获取书籍详情 (URL: ${bookUrl.substring(0, bookUrl.length > 50 ? 50 : bookUrl.length)}...)',
      );

      final book = await _engine.getBookInfo(source, bookUrl);

      result['steps'].add('步骤3: 详情获取完成');

      // 检查关键字段
      final bookInfo = <String, dynamic>{
        'name': book.name,
        'author': book.author,
        'intro': book.intro?.substring(
          0,
          book.intro!.length > 100 ? 100 : book.intro!.length,
        ),
        'kind': book.kind,
        'coverUrl': book.coverUrl,
        'tocUrl': book.tocUrl,
        'latestChapterTitle': book.latestChapterTitle,
        'wordCount': book.wordCount,
      };

      result['book'] = bookInfo;

      // 验证必要字段
      if (book.name.isEmpty) {
        result['warnings'].add('书名为空');
      }
      if (book.author.isEmpty) {
        result['warnings'].add('作者为空');
      }
      if (book.tocUrl.isEmpty) {
        result['warnings'].add('目录URL为空');
      }

      result['success'] = book.name.isNotEmpty && book.author.isNotEmpty;
      result['steps'].add('步骤4: 验证完成 (书名: ${book.name}, 作者: ${book.author})');
    } catch (e, stackTrace) {
      result['errors'].add('获取详情过程出错: $e');
      AppLogger.instance.debug('[TEST BOOKINFO] Error: $e');
      AppLogger.instance.debug('[TEST BOOKINFO] Stack trace: $stackTrace');
    }

    return result;
  }

  /// 测试章节目录功能
  ///
  /// 返回详细的诊断信息
  Future<Map<String, dynamic>> testBookChapters(
    BookSource source,
    Book book,
  ) async {
    final result = <String, dynamic>{
      'success': false,
      'phase': 'chapters',
      'steps': <String>[],
      'errors': <String>[],
      'warnings': <String>[],
      'chaptersCount': 0,
      'chapters': <Map<String, dynamic>>[],
    };

    try {
      result['steps'].add('步骤1: 检查目录配置');
      if (source.ruleToc == null) {
        result['errors'].add('书源未配置目录规则');
        return result;
      }

      if (book.tocUrl.isEmpty) {
        result['errors'].add('书籍没有目录URL');
        return result;
      }

      result['steps'].add(
        '步骤2: 获取章节列表 (URL: ${book.tocUrl.substring(0, book.tocUrl.length > 50 ? 50 : book.tocUrl.length)}...)',
      );
      final chapters = await _engine.getBookChapters(source, book);

      result['chaptersCount'] = chapters.length;
      result['steps'].add('步骤3: 获取完成，找到 ${chapters.length} 章');

      if (chapters.isEmpty) {
        result['warnings'].add('章节列表为空');
      } else {
        // 提取前5章和最后3章的摘要
        final chaptersToShow = <BookChapter>[];
        if (chapters.length <= 8) {
          chaptersToShow.addAll(chapters);
        } else {
          chaptersToShow.addAll(chapters.take(5));
          chaptersToShow.addAll(chapters.skip(chapters.length - 3));
        }

        for (final chapter in chaptersToShow) {
          result['chapters'].add({
            'title': chapter.title,
            'url': chapter.url,
            'index': chapter.index,
          });
        }
        result['steps'].add('步骤4: 提取了 ${chaptersToShow.length} 章的信息');
      }

      result['success'] = chapters.isNotEmpty;
    } catch (e, stackTrace) {
      result['errors'].add('获取章节过程出错: $e');
      AppLogger.instance.debug('[TEST CHAPTERS] Error: $e');
      AppLogger.instance.debug('[TEST CHAPTERS] Stack trace: $stackTrace');
    }

    return result;
  }

  /// 测试章节正文功能
  ///
  /// 返回详细的诊断信息
  Future<Map<String, dynamic>> testChapterContent(
    BookSource source,
    BookChapter chapter,
  ) async {
    final result = <String, dynamic>{
      'success': false,
      'phase': 'content',
      'steps': <String>[],
      'errors': <String>[],
      'warnings': <String>[],
      'contentLength': 0,
      'contentPreview': '',
    };

    try {
      result['steps'].add('步骤1: 检查正文配置');
      if (source.ruleContent == null) {
        result['errors'].add('书源未配置正文规则');
        return result;
      }

      result['steps'].add('步骤2: 获取章节正文 (${chapter.title})');
      final content = await _engine.getChapterContent(source, chapter);

      result['contentLength'] = content.length;
      result['steps'].add('步骤3: 正文获取完成，共 ${content.length} 字');

      if (content.isEmpty) {
        result['warnings'].add('正文为空');
      } else {
        // 提取前200字作为预览
        final previewLength = content.length > 200 ? 200 : content.length;
        result['contentPreview'] = content.substring(0, previewLength);
        result['steps'].add('步骤4: 提取了前 $previewLength 字作为预览');
      }

      result['success'] = content.isNotEmpty && content.length > 50;
    } catch (e, stackTrace) {
      result['errors'].add('获取正文过程出错: $e');
      AppLogger.instance.debug('[TEST CONTENT] Error: $e');
      AppLogger.instance.debug('[TEST CONTENT] Stack trace: $stackTrace');
    }

    return result;
  }

  /// 测试完整管线（搜索→详情→目录→正文）
  ///
  /// 返回详细的诊断信息和分类结果
  Future<Map<String, dynamic>> testFullPipeline(
    BookSource source,
    String keyword, {
    int page = 1,
  }) async {
    final result = <String, dynamic>{
      'sourceName': source.bookSourceName,
      'sourceUrl': source.bookSourceUrl,
      'classification':
          'unknown', // 'fully_working', 'partially_working', 'completely_failed'
      'passedPhases': <String>[],
      'failedPhases': <String>[],
      'phases': <String, dynamic>{},
      'errors': <String>[],
      'warnings': <String>[],
    };

    AppLogger.instance.debug('\n🧪 开始测试书源: ${source.bookSourceName}');
    AppLogger.instance.debug('=' * 50);

    try {
      // 阶段1：搜索
      AppLogger.instance.debug('\n📝 阶段1/4: 测试搜索功能...');
      final searchResult = await testSearchBooks(source, keyword, page: page);
      result['phases']['search'] = searchResult;

      if (searchResult['success'] == true) {
        result['passedPhases'].add('search');
        AppLogger.instance.debug(
          '  ✅ 搜索成功: 找到 ${searchResult['booksCount']} 本书',
        );
      } else {
        result['failedPhases'].add('search');
        // 收集搜索阶段的错误信息
        final searchErrors = searchResult['errors'] as List? ?? [];
        for (final error in searchErrors) {
          result['errors'].add('搜索阶段: $error');
        }
        AppLogger.instance.debug('  ❌ 搜索失败');
        result['classification'] = 'completely_failed';
        return result;
      }

      // 阶段2：详情
      AppLogger.instance.debug('\n📘 阶段2/4: 测试详情功能...');
      final firstBook = searchResult['books'][0] as Map<String, dynamic>;
      final bookInfoResult = await testBookInfo(
        source,
        firstBook['bookUrl'] as String,
      );
      result['phases']['bookInfo'] = bookInfoResult;

      if (bookInfoResult['success'] == true) {
        result['passedPhases'].add('bookInfo');
        final bookData = bookInfoResult['book'] as Map<String, dynamic>;
        AppLogger.instance.debug(
          '  ✅ 详情成功: ${bookData['name']} (${bookData['author']})',
        );
      } else {
        result['failedPhases'].add('bookInfo');
        // 收集详情阶段的错误信息
        final bookInfoErrors = bookInfoResult['errors'] as List? ?? [];
        for (final error in bookInfoErrors) {
          result['errors'].add('详情阶段: $error');
        }
        AppLogger.instance.debug('  ❌ 详情失败');
      }

      // 阶段3：目录
      AppLogger.instance.debug('\n📚 阶段3/4: 测试目录功能...');
      final bookData = bookInfoResult['book'] as Map<String, dynamic>;
      final testBook = Book(
        bookUrl: firstBook['bookUrl'] as String,
        name: bookData['name'] as String? ?? '',
        author: bookData['author'] as String? ?? '',
        tocUrl: bookData['tocUrl'] as String? ?? '',
      );

      final chaptersResult = await testBookChapters(source, testBook);
      result['phases']['chapters'] = chaptersResult;

      if (chaptersResult['success'] == true) {
        result['passedPhases'].add('chapters');
        AppLogger.instance.debug(
          '  ✅ 目录成功: 找到 ${chaptersResult['chaptersCount']} 章',
        );
      } else {
        result['failedPhases'].add('chapters');
        // 收集目录阶段的错误信息
        final chaptersErrors = chaptersResult['errors'] as List? ?? [];
        for (final error in chaptersErrors) {
          result['errors'].add('目录阶段: $error');
        }
        AppLogger.instance.debug('  ❌ 目录失败');
      }

      // 阶段4：正文
      AppLogger.instance.debug('\n📖 阶段4/4: 测试正文功能...');
      if (chaptersResult['success'] == true &&
          (chaptersResult['chapters'] as List).isNotEmpty) {
        final firstChapterData =
            (chaptersResult['chapters'] as List)[0] as Map<String, dynamic>;
        final testChapter = BookChapter(
          bookUrl: testBook.bookUrl,
          title: firstChapterData['title'] as String,
          url: firstChapterData['url'] as String,
          index: firstChapterData['index'] as int,
        );

        final contentResult = await testChapterContent(source, testChapter);
        result['phases']['content'] = contentResult;

        if (contentResult['success'] == true) {
          result['passedPhases'].add('content');
          AppLogger.instance.debug(
            '  ✅ 正文成功: ${contentResult['contentLength']} 字',
          );
        } else {
          result['failedPhases'].add('content');
          // 收集正文阶段的错误信息
          final contentErrors = contentResult['errors'] as List? ?? [];
          for (final error in contentErrors) {
            result['errors'].add('正文阶段: $error');
          }
          AppLogger.instance.debug('  ❌ 正文失败');
        }
      } else {
        result['failedPhases'].add('content');
        result['phases']['content'] = {
          'success': false,
          'errors': ['无法测试：章节列表为空'],
        };
        AppLogger.instance.debug('  ⏭️  正文跳过: 章节列表为空');
      }

      // 分类
      final passedCount = (result['passedPhases'] as List).length;
      if (passedCount == 4) {
        result['classification'] = 'fully_working';
        AppLogger.instance.debug('\n✅ 分类: 完全正常 (4/4)');
      } else if (passedCount > 0) {
        result['classification'] = 'partially_working';
        AppLogger.instance.debug('\n⚠️  分类: 部分正常 ($passedCount/4)');
      } else {
        result['classification'] = 'completely_failed';
        AppLogger.instance.debug('\n❌ 分类: 完全失败 (0/4)');
      }
    } catch (e, stackTrace) {
      result['errors'].add('测试过程出错: $e');
      result['classification'] = 'completely_failed';
      AppLogger.instance.debug('\n❌ 测试异常: $e');
      AppLogger.instance.debug('Stack trace: $stackTrace');
    }

    AppLogger.instance.debug('=' * 50);
    return result;
  }

  /// 打印完整管线测试结果
  void printFullPipelineResult(Map<String, dynamic> result) {
    AppLogger.instance.debug('\n========================================');
    AppLogger.instance.debug('  完整管线测试结果');
    AppLogger.instance.debug('========================================\n');

    AppLogger.instance.debug('书源: ${result['sourceName']}');
    AppLogger.instance.debug('URL: ${result['sourceUrl']}\n');

    // 分类
    final classification = result['classification'] as String;
    String classificationText;
    String classificationEmoji;

    switch (classification) {
      case 'fully_working':
        classificationText = '完全正常';
        classificationEmoji = '✅';
        break;
      case 'partially_working':
        classificationText = '部分正常';
        classificationEmoji = '⚠️';
        break;
      case 'completely_failed':
        classificationText = '完全失败';
        classificationEmoji = '❌';
        break;
      default:
        classificationText = '未知';
        classificationEmoji = '❓';
    }

    AppLogger.instance.debug('$classificationEmoji 分类: $classificationText\n');

    // 通过的阶段
    final passedPhases = result['passedPhases'] as List;
    final failedPhases = result['failedPhases'] as List;

    AppLogger.instance.debug('通过阶段 (${passedPhases.length}/4):');
    for (final phase in passedPhases) {
      AppLogger.instance.debug('  ✅ $phase');
    }

    if (failedPhases.isNotEmpty) {
      AppLogger.instance.debug('\n失败阶段 (${failedPhases.length}/4):');
      for (final phase in failedPhases) {
        AppLogger.instance.debug('  ❌ $phase');
      }
    }

    AppLogger.instance.debug('\n========================================\n');
  }
}
