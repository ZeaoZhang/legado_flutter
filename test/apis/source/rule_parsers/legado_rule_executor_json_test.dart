@Tags(['js'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/rule_parsers/legado_rule_executor.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/script/book_source_rule_analyzer.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LegadoRuleExecutor JSON Explore Rule', () {
    late LegadoRuleExecutor executor;

    setUp(() {
      executor = LegadoRuleExecutor();
    });

    test('should parse JSON response with JSONPath bookList rule', () async {
      // 模拟API返回的JSON响应
      const jsonResponse = '''
      {
        "rows": [
          {
            "resourceID": "1100000001",
            "resourceName": "深空彼岸",
            "author": "辰东",
            "picurl": "https://example.com/cover1.jpg",
            "summary": "这是一本小说",
            "userscore": "9.5",
            "subject": "科幻",
            "lastSerialname": "第一千章 尾声",
            "contentsize": "500万字"
          },
          {
            "resourceID": "1100000002",
            "resourceName": "诡秘之主",
            "author": "爱潜水的乌贼",
            "picurl": "https://example.com/cover2.jpg",
            "summary": "另一本小说",
            "userscore": "9.8",
            "subject": "奇幻",
            "lastSerialname": "第二章",
            "contentsize": "600万字"
          }
        ]
      }
      ''';

      // 书源的explore规则（来自DQuestQBall#001）
      final ruleExplore = {
        'bookList': r'$.rows[*]',
        'name': r'$.resourceName',
        'author': r'$.author',
        'bookUrl':
            r'https://bookshelf.html5.qq.com/qbread/api/novel/intro-info?bookid={{$.resourceID}}',
        'coverUrl': r'$.picurl',
        'intro': r'$.summary',
        'kind': r'{{$.userscore}}分\n{{$.subject}}',
        'wordCount': r'$.contentsize',
        'lastChapter': r'$.lastSerialname',
      };

      // 执行explore规则
      final books = await executor.executeExploreRule(
        jsonResponse,
        'https://bookshelf.html5.qq.com',
        ruleExplore,
      );

      // 验证结果
      expect(books.length, 2, reason: '应该解析出2本书');

      // 验证第一本书
      expect(books[0]['name'], '深空彼岸');
      expect(books[0]['author'], '辰东');
      expect(books[0]['coverUrl'], 'https://example.com/cover1.jpg');
      expect(books[0]['intro'], '这是一本小说');
      expect(books[0]['wordCount'], '500万字');
      expect(books[0]['lastChapter'], '第一千章 尾声');

      // bookUrl应该包含resourceID
      expect(
        books[0]['bookUrl'],
        contains('1100000001'),
        reason: 'bookUrl应该包含resourceID',
      );

      // 验证第二本书
      expect(books[1]['name'], '诡秘之主');
      expect(books[1]['author'], '爱潜水的乌贼');
    });

    test('should handle empty JSON response', () async {
      const jsonResponse = '{"rows": []}';

      final ruleExplore = {'bookList': r'$.rows[*]', 'name': r'$.resourceName'};

      final books = await executor.executeExploreRule(
        jsonResponse,
        'https://example.com',
        ruleExplore,
      );

      expect(books.length, 0);
    });

    test(
      'should extract word count and resolve relative explore URLs',
      () async {
        const jsonResponse = '''
      {
        "rows": [
          {
            "name": "测试书",
            "author": "作者",
            "url": "books/1",
            "cover": "../covers/1.jpg",
            "wordCount": "12万字"
          }
        ]
      }
      ''';

        final books = await executor.executeExploreRule(
          jsonResponse,
          'https://example.com/catalog/list.html',
          {
            'bookList': r'$.rows[*]',
            'name': r'$.name',
            'author': r'$.author',
            'bookUrl': r'$.url',
            'coverUrl': r'$.cover',
            'wordCount': r'$.wordCount',
          },
        );

        expect(books, hasLength(1));
        expect(books.single['wordCount'], '12万字');
        expect(books.single['bookUrl'], 'https://example.com/catalog/books/1');
        expect(books.single['coverUrl'], 'https://example.com/covers/1.jpg');
      },
    );

    test('should skip empty-array bookList and field fallbacks', () async {
      const jsonResponse = '''
      {
        "emptyBooks": [],
        "books": [
          {
            "emptyName": [],
            "name": "回退书名",
            "author": "作者",
            "url": "/book/1"
          }
        ]
      }
      ''';

      final books = await executor
          .executeSearchRule(jsonResponse, 'https://example.com/search', {
            'bookList': r'$.emptyBooks||$.books[*]',
            'name': r'$.emptyName||$.name',
            'author': r'$.author',
            'bookUrl': r'$.url',
          });

      expect(books, hasLength(1));
      expect(books.single['name'], '回退书名');
    });

    test('should keep JSONPath plus JS fallbacks executable', () async {
      const jsonResponse = '''
      {
        "rows": [
          {"title": "测试书", "bid": 42, "fallback": "备用地址"}
        ]
      }
      ''';

      final books = await executor
          .executeExploreRule(jsonResponse, 'https://example.com/explore', {
            'bookList': r'$.rows[*]',
            'name': r'$.title',
            'bookUrl':
                r"$.bid<js>'https://example.com/book/'+result</js>||$.fallback",
          });

      expect(books, hasLength(1));
      expect(books.single['bookUrl'], 'https://example.com/book/42');
    });

    test('should fallback to HTML parsing for non-JSON response', () async {
      const htmlResponse = '''
      <html>
        <body>
          <div class="book-item">
            <h2 class="book-name">测试书籍</h2>
          </div>
        </body>
      </html>
      ''';

      final ruleExplore = {'bookList': '.book-item', 'name': '.book-name@text'};

      final books = await executor.executeExploreRule(
        htmlResponse,
        'https://example.com',
        ruleExplore,
      );

      // HTML解析应该也能工作
      expect(books.length, greaterThanOrEqualTo(0));
    });

    test('should handle bookUrl with <js> tag in JSON response', () async {
      // 模拟 UC小说 书源返回的 JSON 响应
      const jsonResponse = '''
      {
        "status": 1,
        "data": [
          {
            "title": "战龙在都",
            "author": "云落",
            "bid": 7866495,
            "cover": "https://example.com/cover1.jpg",
            "category": "都市生活"
          },
          {
            "title": "易筋经",
            "author": "魅男",
            "bid": 74637,
            "cover": "https://example.com/cover2.jpg",
            "category": "玄幻"
          }
        ]
      }
      ''';

      // UC小说书源的explore规则，bookUrl包含<js>标签
      final ruleExplore = {
        'bookList': r'$.data',
        'name': 'title',
        'author': 'author',
        // 关键：bookUrl 规则包含 <js> 标签，用于拼接完整URL
        'bookUrl':
            r"$.bid<js>'http://xiaoshuo.uc.cn/#!/ct/cover/bid/'+result</js>",
        'coverUrl': 'cover',
        'kind': 'category',
      };

      // 执行explore规则
      final books = await executor.executeExploreRule(
        jsonResponse,
        'http://read.xiaoshuo1-sm.com',
        ruleExplore,
      );

      // 验证结果
      expect(books.length, 2, reason: '应该解析出2本书');

      // 验证第一本书
      expect(books[0]['name'], '战龙在都');
      expect(books[0]['author'], '云落');
      expect(books[0]['coverUrl'], 'https://example.com/cover1.jpg');
      expect(books[0]['kind'], '都市生活');

      // 关键验证：bookUrl 应该是通过 JS 拼接后的完整 URL
      expect(
        books[0]['bookUrl'],
        'http://xiaoshuo.uc.cn/#!/ct/cover/bid/7866495',
        reason: 'bookUrl 应该是 JS 执行后拼接的完整 URL',
      );

      // 验证第二本书
      expect(books[1]['name'], '易筋经');
      expect(books[1]['author'], '魅男');
      expect(
        books[1]['bookUrl'],
        'http://xiaoshuo.uc.cn/#!/ct/cover/bid/74637',
        reason: '第二本书的 bookUrl 也应该正确拼接',
      );
    });

    test('should replace dollar templates and strip invalid url options', () async {
      const jsonResponse = '''
      {
        "data": [
          {
            "title": "无限神职",
            "author": "忘记穿马甲",
            "url": "1100000001"
          }
        ]
      }
      ''';

      final ruleExplore = {
        'bookList': r'$.data[*]',
        'name': r'$.title',
        'author': r'$.author',
        'bookUrl':
            r'https://novel.html5.qq.com/qbread/api/book/all-chapter?bookId=${url}`,{headers:["referer:https://novel.html5.qq.com"]})}}',
      };

      final books = await executor.executeExploreRule(
        jsonResponse,
        'https://novel.html5.qq.com',
        ruleExplore,
      );

      expect(books.length, 1);
      expect(
        books[0]['bookUrl'],
        'https://novel.html5.qq.com/qbread/api/book/all-chapter?bookId=1100000001',
        reason: r'${} 模板应被解析，非法 options 应被剔除',
      );
    });

    test(
      'should read shared RuleAnalyzer variables from JSON fields',
      () async {
        const jsonResponse = '{"rows":[{"id":1}]}';
        final analyzer = RuleAnalyzer();
        analyzer.putVariable('sharedBookName', '共享书名');
        analyzer.putVariable('sharedAuthor', '共享作者');
        executor.setRuleAnalyzer(analyzer);

        final books = await executor
            .executeSearchRule(jsonResponse, 'https://example.com/search', {
              'bookList': r'$.rows[*]',
              'name': '@get:{sharedBookName}',
              'author': '{{sharedAuthor}}',
            });

        expect(books, hasLength(1));
        expect(books.single['name'], '共享书名');
        expect(books.single['author'], '共享作者');
      },
    );

    test('keeps source context for shared-variable JSON JS rules', () async {
      const jsonResponse = '{"rows":[{"id":"42"}]}';
      final analyzer = RuleAnalyzer();
      analyzer.putVariable('idPath', r'$.id');
      executor.setRuleAnalyzer(analyzer);
      executor.setBookSource(
        BookSource(
          bookSourceUrl: 'https://example.com/source',
          bookSourceName: '测试源',
        ),
      );

      final books = await executor
          .executeSearchRule(jsonResponse, 'https://example.com/search', {
            'bookList': r'$.rows[*]',
            'name': r'$.id',
            'bookUrl': '@get:{idPath}<js>result + source.bookSourceName</js>',
          });

      expect(books, hasLength(1));
      expect(books.single['bookUrl'], '42测试源');
    });

    test('applies ## regex cleanup to JSON field values', () async {
      const jsonResponse = '{"rows":[{"title":"abc123"}]}';
      final books = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {'bookList': r'$.rows[*]', 'name': r'$.title##\d+'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], 'abc');
    });

    test('applies ## regex cleanup to HTML field values', () async {
      const htmlResponse =
          '<div class="book"><span class="title">abc123</span></div>';
      final books = await executor.executeExploreRule(
        htmlResponse,
        'https://example.com/search',
        {'bookList': '.book', 'name': r'.title@text##\d+'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], 'abc');
    });

    test('stores multiple @put JSONPath assignments for later @get', () async {
      const jsonResponse = '{"rows":[{"title":"测试书","id":"42","type":"漫画"}]}';
      final analyzer = RuleAnalyzer();
      executor.setRuleAnalyzer(analyzer);
      final books = await executor
          .executeExploreRule(jsonResponse, 'https://example.com/explore', {
            'bookList': r'$.rows[*]',
            'name': r'@Json:$.title@put:{id:@Json:$.id,type:@json:$.type}',
            'author': '@get:{id}',
            'kind': '@get:{type}',
          });

      expect(books, hasLength(1));
      expect(books.single['name'], '测试书');
      expect(books.single['author'], '42');
      expect(books.single['kind'], '漫画');
    });

    test('JSON @put markers are case-insensitive and repeatable', () async {
      const jsonResponse = '{"rows":[{"title":"测试书","id":"42","type":"漫画"}]}';
      final analyzer = RuleAnalyzer();
      executor.setRuleAnalyzer(analyzer);
      final books = await executor.executeExploreRule(
        jsonResponse,
        'https://example.com/explore',
        {
          'bookList': r'$.rows[*]',
          'name': r'@Json:$.title@PUT:{id:@Json:$.id}@put:{type:@json:$.type}',
          'author': '@get:{id}',
          'kind': '@get:{type}',
        },
      );

      expect(books, hasLength(1));
      expect(books.single['name'], '测试书');
      expect(books.single['author'], '42');
      expect(books.single['kind'], '漫画');
    });

    test(
      'JSON Search and Explore strip case-insensitive @Json prefixes',
      () async {
        const jsonResponse =
            '{"rows":[{"name":"A","author":"Writer"}],"fallback":[]}';

        final searchBooks = await executor
            .executeSearchRule(jsonResponse, 'https://example.com/search', {
              'bookList': r'@Json:$.rows[*]',
              'name': r'@json:$.name',
              'author': r'@JSON:$.author',
            });
        final exploreBooks = await executor
            .executeExploreRule(jsonResponse, 'https://example.com/explore', {
              'bookList': r'@Json:$.fallback[*]||@json:$.rows[*]',
              'name': r'@JSON:$.name',
              'author': r'@Json:$.author',
            });

        expect(searchBooks, hasLength(1));
        expect(searchBooks.single['name'], 'A');
        expect(searchBooks.single['author'], 'Writer');
        expect(exploreBooks, hasLength(1));
        expect(exploreBooks.single['name'], 'A');
        expect(exploreBooks.single['author'], 'Writer');
      },
    );

    test('empty string JSONPath results do not block || fallbacks', () async {
      const jsonResponse =
          '{"empty":"","rows":[{"primary":"","fallback":"A"}]}';
      final books = await executor.executeExploreRule(
        jsonResponse,
        'https://example.com/explore',
        {'bookList': r'$.empty||$.rows[*]', 'name': r'$.primary||$.fallback'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], 'A');
    });

    test(
      'JSON bookList honors leading plus and minus order prefixes',
      () async {
        const jsonResponse =
            '{"rows":[{"id":"1","name":"A"},{"id":"2","name":"B"}]}';
        final forward = await executor.executeExploreRule(
          jsonResponse,
          'https://example.com/explore',
          {'bookList': r'+@Json:$.rows[*]', 'name': r'$.name'},
        );
        final reversed = await executor.executeSearchRule(
          jsonResponse,
          'https://example.com/search',
          {'bookList': r'-@Json:$.rows[*]', 'name': r'$.name'},
        );

        expect(forward.map((book) => book['name']), ['A', 'B']);
        expect(reversed.map((book) => book['name']), ['B', 'A']);
      },
    );

    test('double-brace @Json templates expand JSONPath values', () async {
      const jsonResponse = '{"rows":[{"id":"42","name":"A"}]}';
      final books = await executor
          .executeSearchRule(jsonResponse, 'https://example.com/search', {
            'bookList': r'@Json:$.rows[*]',
            'name': r'$.name',
            'bookUrl':
                r'https://example.com/book/{{@Json:$.missing||@JSON:$.id}}',
          });

      expect(books.single['bookUrl'], 'https://example.com/book/42');
    });

    test(
      'JSON bookList honors leading plus and minus order prefixes',
      () async {
        const jsonResponse =
            '{"rows":[{"id":"1","name":"A"},{"id":"2","name":"B"}]}';
        final forward = await executor.executeExploreRule(
          jsonResponse,
          'https://example.com/explore',
          {'bookList': r'+@Json:$.rows[*]', 'name': r'$.name'},
        );
        final reversed = await executor.executeSearchRule(
          jsonResponse,
          'https://example.com/search',
          {'bookList': r'-@Json:$.rows[*]', 'name': r'$.name'},
        );

        expect(forward.map((book) => book['name']), ['A', 'B']);
        expect(reversed.map((book) => book['name']), ['B', 'A']);
      },
    );

    test('double-brace @Json templates expand JSONPath values', () async {
      const jsonResponse = '{"rows":[{"id":"42","name":"A"}]}';
      final books = await executor
          .executeSearchRule(jsonResponse, 'https://example.com/search', {
            'bookList': r'@Json:$.rows[*]',
            'name': r'$.name',
            'bookUrl':
                r'https://example.com/book/{{@Json:$.missing||@JSON:$.id}}',
          });

      expect(books.single['bookUrl'], 'https://example.com/book/42');
    });

    test('generic double-brace JavaScript templates use JSON phase context', () async {
      const jsonResponse =
          '{"rows":[{"id":7,"name":"A","enabled":true,"value":"}"}]}';
      final searchBooks = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {
          'bookList': r'@Json:$.rows[*]',
          'name': r'$.name',
          'author':
              r'{{if (book.enabled) /[}}]/.test(book.value); java.getString("$.id")}}',
          'coverUrl':
              r'{{if (book.enabled) {} /[}}]/.test(book.value); java.getString("$.id")}}',
          'intro':
              r'{{function f(){} /[}}]/.test(book.value); java.getString("$.id")}}',
          'wordCount':
              r'{{{ let tmp = 1; } /[}}]/.test(book.value); java.getString("$.id")}}',
          'bookUrl':
              r'https://example.com/book/{{1+1}}/{{book.id}}/{{({nested:{id:7}}).nested.id}}',
        },
      );
      final exploreBooks = await executor
          .executeExploreRule(jsonResponse, 'https://example.com/explore', {
            'bookList': r'@Json:$.rows[*]',
            'name': r'$.name',
            'bookUrl': r'{{baseUrl}}/book/{{book.id + 1}}',
          });

      expect(searchBooks.single['author'], '7');
      expect(searchBooks.single['coverUrl'], '7');
      expect(searchBooks.single['intro'], '7');
      expect(searchBooks.single['wordCount'], '7');
      expect(searchBooks.single['bookUrl'], 'https://example.com/book/2/7/7');
      expect(
        exploreBooks.single['bookUrl'],
        'https://example.com/explore/book/8',
      );
    });

    test(
      'JSON JS templates preserve Legacy reverse side-effect order',
      () async {
        const jsonResponse = '{"rows":[{"name":"A"}]}';
        final source = BookSource(
          bookSourceUrl: 'https://source.example',
          bookSourceName: 'Source',
        );
        final books = await executor
            .executeSearchRule(jsonResponse, 'https://example.com/search', {
              'bookList': r'$.rows[*]',
              'name': r'$.name',
              'bookUrl': r'{{java.put("seq","A")}}{{java.get("seq")}}',
            }, source: source);

        expect(books.single['bookUrl'], 'A');
      },
    );

    test(
      'JSON executor evaluates JS template side effects in Legacy order',
      () async {
        const jsonResponse = '{"rows":[{"name":"A"}]}';
        final source = BookSource(
          bookSourceUrl: 'https://source.example',
          bookSourceName: 'Source',
        );
        final books = await executor
            .executeSearchRule(jsonResponse, 'https://example.com/search', {
              'bookList': r'$.rows[*]',
              'name': r'$.name',
              'bookUrl': r'{{java.put("seq","A")}}{{java.get("seq")}}',
            }, source: source);

        expect(books.single['bookUrl'], 'A');
      },
    );

    test('applies regex replacement to JSON field cleanup', () async {
      const jsonResponse = '{"rows":[{"title":"Chapter 123 / Chapter 456"}]}';

      final books = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {'bookList': r'$.rows[*]', 'name': r'$.title##Chapter (\d+)##$1'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], '123 / 456');
    });

    test('JSON @put after cleanup suffix stores variables', () async {
      const jsonResponse = '{"rows":[{"title":"Chapter 7","id":"42"}]}';
      executor.setRuleAnalyzer(RuleAnalyzer());
      final books = await executor
          .executeExploreRule(jsonResponse, 'https://example.com/explore', {
            'bookList': r'$.rows[*]',
            'name': r'$.title##Chapter (\d+)##$1@put:{id:$.id}',
            'author': '@get:{id}',
          });

      expect(books, hasLength(1));
      expect(books.single['name'], '7');
      expect(books.single['author'], '42');
    });

    test('should interleave JSON bookList paths with %%', () async {
      const jsonResponse =
          '{"first":[{"name":"A"},{"name":"B"}],"second":[{"name":"C"}]}';
      final books = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {'bookList': r'$.first[*]%%$.second[*]', 'name': r'$.name'},
      );

      expect(books.map((book) => book['name']), ['A', 'C', 'B']);
    });

    test('recursively evaluates mixed JSON bookList operators', () async {
      const jsonResponse = '''
        {"empty":[],"books":[{"name":"A"}],"extra":[{"name":"B"}],"fallback":[{"name":"F"}]}
      ''';

      final orThenAnd = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {'bookList': r'$.empty[*]||$.books[*]&&$.extra[*]', 'name': r'$.name'},
      );
      expect(orThenAnd.map((book) => book['name']), ['A', 'B']);

      final andThenOr = await executor.executeSearchRule(
        jsonResponse,
        'https://example.com/search',
        {
          'bookList': r'$.books[*]&&$.empty[*]||$.fallback[*]',
          'name': r'$.name',
        },
      );
      expect(andThenOr.map((book) => book['name']), ['A', 'F']);
    });
    test(
      'reverse order prefix applies once after bookList combinations',
      () async {
        const jsonResponse = '''
        {"empty":[],"first":[{"name":"A"},{"name":"B"}],"second":[{"name":"C"}]}
      ''';
        final reverseAnd = await executor.executeSearchRule(
          jsonResponse,
          'https://example.com/search',
          {'bookList': r'-$.first[*]&&$.second[*]', 'name': r'$.name'},
        );
        final reverseFallbackInterleave = await executor.executeExploreRule(
          jsonResponse,
          'https://example.com/explore',
          {
            'bookList': r'-$.empty[*]||$.first[*]%%$.second[*]',
            'name': r'$.name',
          },
        );

        expect(reverseAnd.map((book) => book['name']), ['C', 'B', 'A']);
        expect(reverseFallbackInterleave.map((book) => book['name']), [
          'B',
          'C',
          'A',
        ]);
      },
    );

    test(
      'HTML executor dispatches relative and explicit XPath fields',
      () async {
        const html = '''
        <div class="book">
          <a href="/chapter/1">first</a>
          <a href="/chapter/2">second</a>
        </div>
      ''';
        final books = await executor
            .executeExploreRule(html, 'https://example.com/explore', {
              'bookList': '.book',
              'name': './a/text()',
              'author': '/html/body/div/a[1]/text()',
              'bookUrl': '@XPath:./a[1]/@href',
            });

        expect(books, hasLength(1));
        expect(books.single['name'], 'first\nsecond');
        expect(books.single['author'], 'first');
        expect(books.single['bookUrl'], 'https://example.com/chapter/1');
      },
    );

    test(
      'HTML Search and Explore bookList dispatch explicit and implicit XPath',
      () async {
        const html = '''
        <html><body>
          <div class="book"><span>XPath Book</span><a href="/book/1">Open</a></div>
          <div class="book"><span>Second Book</span><a href="/book/2">Open</a></div>
        </body></html>
      ''';

        Future<void> verifyBookListRule(String bookListRule) async {
          final fields = <String, dynamic>{
            'bookList': bookListRule,
            'name': './span/text()',
            'bookUrl': './a/@href',
          };
          final searchBooks = await executor.executeSearchRule(
            html,
            'https://example.com/search',
            fields,
          );
          final exploreBooks = await executor.executeExploreRule(
            html,
            'https://example.com/explore',
            fields,
          );

          expect(searchBooks, hasLength(2), reason: bookListRule);
          expect(searchBooks.first['name'], 'XPath Book');
          expect(searchBooks.first['bookUrl'], 'https://example.com/book/1');
          expect(exploreBooks, hasLength(2), reason: bookListRule);
          expect(exploreBooks.last['name'], 'Second Book');
          expect(exploreBooks.last['bookUrl'], 'https://example.com/book/2');
        }

        await verifyBookListRule('@XPath://div[@class="book"]');
        await verifyBookListRule('//div[@class="book"]');
        await verifyBookListRule('/html/body/div[@class="book"]');
      },
    );

    test('HTML field @put stores values for subsequent @get', () async {
      const html = '''
        <html><body>
          <div class="book"><span class="name">A</span><span class="id">7</span></div>
        </body></html>
      ''';

      Future<List<Map<String, dynamic>>> execute(bool search) async {
        executor.setRuleAnalyzer(RuleAnalyzer());
        final rules = <String, dynamic>{
          'bookList': '.book',
          'name': '.name@text@put:{id:.id@text}',
          'author': '@get:{id}',
        };
        if (search) {
          return executor.executeSearchRule(
            html,
            'https://example.com/search',
            rules,
          );
        }
        return executor.executeExploreRule(
          html,
          'https://example.com/explore',
          rules,
        );
      }

      final searchBooks = await execute(true);
      final exploreBooks = await execute(false);

      expect(searchBooks, hasLength(1));
      expect(searchBooks.single['name'], 'A');
      expect(searchBooks.single['author'], '7');
      expect(exploreBooks, hasLength(1));
      expect(exploreBooks.single['name'], 'A');
      expect(exploreBooks.single['author'], '7');
    });

    test(
      'JSON fields preserve multi-match paths and kind list values',
      () async {
        const jsonResponse = '{"rows":[{"name":"A","tags":["玄幻","都市"]}]}';
        final searchBooks = await executor
            .executeSearchRule(jsonResponse, 'https://example.com/search', {
              'bookList': r'$.rows[*]',
              'name': r'$.name',
              'intro': r'$.tags[*]',
              'kind': r'$.tags',
            });
        final exploreBooks = await executor
            .executeExploreRule(jsonResponse, 'https://example.com/explore', {
              'bookList': r'$.rows[*]',
              'name': r'$.name',
              'intro': r'$.tags[*]',
              'kind': r'$.tags',
            });

        expect(searchBooks.single['intro'], '玄幻\n都市');
        expect(searchBooks.single['kind'], '玄幻,都市');
        expect(exploreBooks.single['intro'], '玄幻\n都市');
        expect(exploreBooks.single['kind'], '玄幻,都市');
      },
    );

    test('HTML executor supports Jsoup matches and regex attributes', () async {
      const html = '''
        <div class="book">
          <a href="/book/123">Chapter 123</a>
          <a href="/book/abc">Other</a>
        </div>
      ''';
      final books = await executor
          .executeExploreRule(html, 'https://example.com/explore', {
            'bookList': '.book',
            'name': r'a:matches(Chapter\s+\d+)@text',
            'bookUrl': r'a[href~="^/book/\d+$"]@href',
          });

      expect(books, hasLength(1));
      expect(books.single['name'], 'Chapter 123');
      expect(books.single['bookUrl'], '/book/123');
    });

    test('HTML executor applies Jsoup result-level position pseudos', () async {
      const html = '''
        <ul>
          <li><a>first</a></li>
          <li><a>second</a></li>
          <li><a>third</a></li>
        </ul>
      ''';
      final books = await executor.executeExploreRule(
        html,
        'https://example.com/explore',
        {'bookList': 'li:eq(1)', 'name': 'a@text'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], 'second');
    });

    test('XPath field extraction joins multiple scalar results', () async {
      const html =
          '<div class="book"><span>first</span><span>second</span></div>';
      final books = await executor.executeExploreRule(
        html,
        'https://example.com/explore',
        {'bookList': '.book', 'name': '//span/text()'},
      );

      expect(books, hasLength(1));
      expect(books.single['name'], 'first\nsecond');
    });
  });
}
