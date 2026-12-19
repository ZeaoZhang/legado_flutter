import 'package:flutter_test/flutter_test.dart';

/// Cookie 模板格式正则表达式测试
///
/// 测试扩展后的 Cookie 模板格式是否能正确匹配
void main() {
  group('Cookie 模板格式正则表达式测试', () {
    // 这是 AnalyzeUrl 中使用的正则表达式
    final cookiePattern = RegExp(
      r'''(?:cookie\.(\w+)\s*\(\s*["']([^"']+)["']\s*,\s*["']([^"']+)["']\s*\)|cookie\[["']([^"']+)["']\])''',
      caseSensitive: false,
    );

    group('函数调用格式测试', () {
      test('应该匹配 cookie.getKey() 格式', () {
        const url =
            r'https://example.com?token={{cookie.getKey("https://example.com", "authToken")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('getKey')); // 方法名
        expect(match.group(2), equals('https://example.com')); // 域名
        expect(match.group(3), equals('authToken')); // 键名
        expect(match.group(4), isNull); // 数组格式的键名应该为 null
      });

      test('应该匹配 cookie.getCookie() 格式', () {
        const url =
            r'https://example.com?csrf={{cookie.getCookie("example.com", "_csrfToken")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('getCookie'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('_csrfToken'));
        expect(match.group(4), isNull);
      });

      test('应该匹配 cookie.get() 格式（新增支持）', () {
        const url =
            r'https://example.com?token={{cookie.get("example.com", "sessionId")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('get'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('sessionId'));
        expect(match.group(4), isNull);
      });

      test('应该匹配 cookie.value() 格式（新增支持）', () {
        const url =
            r'https://example.com?uid={{cookie.value("example.com", "userId")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('value'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('userId'));
        expect(match.group(4), isNull);
      });

      test('应该匹配任意方法名（通用支持）', () {
        const url =
            r'https://example.com?x={{cookie.customMethod("example.com", "customKey")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('customMethod'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('customKey'));
        expect(match.group(4), isNull);
      });

      test('应该支持单引号', () {
        const url =
            r"https://example.com?token={{cookie.get('example.com', 'token')}}";
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('get'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('token'));
      });

      test('应该支持混合引号（域名单引号，键名双引号）', () {
        const url =
            r'''https://example.com?token={{cookie.get('example.com', "token")}}''';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('get'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('token'));
      });
    });

    group('数组访问格式测试', () {
      test('应该匹配 cookie["key"] 格式（新增支持）', () {
        const url = r'https://example.com?token={{cookie["authToken"]}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), isNull); // 方法名应该为 null
        expect(match.group(2), isNull); // 域名应该为 null
        expect(match.group(3), isNull); // 函数格式的键名应该为 null
        expect(match.group(4), equals('authToken')); // 数组格式的键名
      });

      test('应该匹配 cookie[\'key\'] 格式（单引号）', () {
        const url = r"https://example.com?token={{cookie['authToken']}}";
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), isNull);
        expect(match.group(2), isNull);
        expect(match.group(3), isNull);
        expect(match.group(4), equals('authToken'));
      });
    });

    group('真实场景测试', () {
      test('应该匹配起点书源的 cookie.getKey() 格式', () {
        const url =
            r'/majax/rank/yuepiaolist?gender=male&pageNum={{page}}&_csrfToken={{cookie.getKey("https://qidian.com","_csrfToken")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('getKey'));
        expect(match.group(2), equals('https://qidian.com'));
        expect(match.group(3), equals('_csrfToken'));
      });

      test('应该处理 URL 中有多个 cookie 模板的情况', () {
        const url =
            r'https://example.com?a={{cookie.get("example.com", "tokenA")}}&b={{cookie["tokenB"]}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(2));

        // 第一个匹配：函数调用格式
        final match1 = matches[0];
        expect(match1.group(1), equals('get'));
        expect(match1.group(2), equals('example.com'));
        expect(match1.group(3), equals('tokenA'));
        expect(match1.group(4), isNull);

        // 第二个匹配：数组访问格式
        final match2 = matches[1];
        expect(match2.group(1), isNull);
        expect(match2.group(2), isNull);
        expect(match2.group(3), isNull);
        expect(match2.group(4), equals('tokenB'));
      });
    });

    group('边界情况测试', () {
      test('不应该匹配不完整的格式', () {
        const url = r'https://example.com?token={{cookie.get("example.com")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(0));
      });

      test('不应该匹配错误的数组格式', () {
        const url = r'https://example.com?token={{cookie[authToken]}}'; // 缺少引号
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(0));
      });

      test('应该处理空白字符', () {
        const url =
            r'https://example.com?token={{cookie.get(  "example.com"  ,  "token"  )}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('get'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('token'));
      });

      test('应该忽略大小写（caseSensitive: false）', () {
        const url =
            r'https://example.com?token={{COOKIE.GET("example.com", "token")}}';
        final matches = cookiePattern.allMatches(url).toList();

        expect(matches.length, equals(1));
        final match = matches.first;

        expect(match.group(1), equals('GET'));
        expect(match.group(2), equals('example.com'));
        expect(match.group(3), equals('token'));
      });
    });
  });
}
