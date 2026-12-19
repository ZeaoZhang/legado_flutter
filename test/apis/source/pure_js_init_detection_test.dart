/// 纯 JS init 规则检测测试
///
/// 测试 BookSourceEngine 中新增的辅助方法：
/// - _isPureJsInitRule: 检测是否为纯 JS init 规则
/// - _jsInitNeedsResponseContent: 检测 JS 是否依赖 HTTP 响应内容

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('纯 JS init 规则检测', () {
    group('_isPureJsInitRule 检测', () {
      test('以 <js> 开头的规则应返回 true', () {
        expect(_isPureJsInitRule('<js>var a = 1; a</js>'), isTrue);
        expect(
          _isPureJsInitRule('<js>\nvar bookId=java.get("bid");\nlist\n</js>'),
          isTrue,
        );
      });

      test('以 @js: 开头的规则应返回 true', () {
        expect(_isPureJsInitRule('@js:var a = 1; a'), isTrue);
        expect(_isPureJsInitRule('@js:java.get("bid")'), isTrue);
      });

      test('带前导空格的 JS 规则应返回 true', () {
        expect(_isPureJsInitRule('  <js>code</js>'), isTrue);
        expect(_isPureJsInitRule('\n@js:code'), isTrue);
      });

      test('非 JS 规则应返回 false', () {
        expect(_isPureJsInitRule(r'$.data.bookInfo'), isFalse);
        expect(_isPureJsInitRule('.book-info@text'), isFalse);
        expect(_isPureJsInitRule('//div[@class="info"]'), isFalse);
        expect(_isPureJsInitRule(''), isFalse);
        expect(_isPureJsInitRule(null), isFalse);
      });

      test('包含 <js> 但不以 <js> 开头的规则应返回 false', () {
        expect(_isPureJsInitRule(r'$.data<js>result</js>'), isFalse);
        expect(_isPureJsInitRule('.title@text<js>result.trim()</js>'), isFalse);
      });
    });

    group('_jsInitNeedsResponseContent 检测', () {
      test('使用 result 变量的 JS 应返回 true', () {
        expect(_jsInitNeedsResponseContent('<js>result</js>'), isTrue);
        expect(_jsInitNeedsResponseContent('<js>result.trim()</js>'), isTrue);
        expect(_jsInitNeedsResponseContent('@js:JSON.parse(result)'), isTrue);
      });

      test('使用非字符串内 JSONPath 的 JS 应返回 true', () {
        // 直接使用 $.xxx 作为变量（非字符串内）
        expect(
          _jsInitNeedsResponseContent(r'<js>$.data.bookInfo</js>'),
          isTrue,
        );
      });

      test('只使用 java.get/getString 的 JS 应返回 false', () {
        // UC小说书源的 init 规则模式
        final ucNovelInit = '''<js>
var bookId=java.get('bid');
var encryptKey="00000000000000000000000000000000",user_id="100000001",timestamp=parseInt((new Date).getTime()/1e3);
var o=bookId+timestamp+user_id+encryptKey;
var sign=java.md5Encode(o);
var list={'turl':'https://ocean.shuqireader.com/api/bcspub/qswebapi/book/chapterlist?_=&bookId='+bookId+'&user_id=test-only&sign='+sign+'&timestamp='+timestamp};list
</js>''';
        expect(_jsInitNeedsResponseContent(ucNovelInit), isFalse);
      });

      test('java.getString 内的 JSONPath 字符串不应触发检测', () {
        // java.getString('$.data.xxx') 中的 $.data 是字符串参数，不是直接使用 JSONPath
        expect(
          _jsInitNeedsResponseContent(
            "<js>java.getString('\$.data.bookInfo')</js>",
          ),
          isFalse,
        );
        expect(
          _jsInitNeedsResponseContent(
            '<js>java.getString("\$.data.bookInfo")</js>',
          ),
          isFalse,
        );
      });

      test('URL 字符串内的 \$. 不应触发检测', () {
        expect(
          _jsInitNeedsResponseContent(
            "<js>var url='https://api.com?\$.a=1';url</js>",
          ),
          isFalse,
        );
      });

      test('纯计算逻辑的 JS 应返回 false', () {
        expect(
          _jsInitNeedsResponseContent('<js>var a = 1 + 2; a</js>'),
          isFalse,
        );
        expect(
          _jsInitNeedsResponseContent('@js:java.md5Encode("test")'),
          isFalse,
        );
        expect(
          _jsInitNeedsResponseContent(
            '<js>{"turl":"https://api.example.com"}</js>',
          ),
          isFalse,
        );
      });
    });
  });
}

/// 复制自 book_source_engine.dart 的辅助方法（用于单元测试）
bool _isPureJsInitRule(String? rule) {
  if (rule == null || rule.isEmpty) return false;
  final trimmed = rule.trim();
  return trimmed.startsWith('<js>') || trimmed.startsWith('@js:');
}

bool _jsInitNeedsResponseContent(String rule) {
  String jsCode = rule.trim();
  if (jsCode.startsWith('<js>') && jsCode.endsWith('</js>')) {
    jsCode = jsCode.substring(4, jsCode.length - 5);
  } else if (jsCode.startsWith('@js:')) {
    jsCode = jsCode.substring(4);
  }

  if (RegExp(r'\bresult\b').hasMatch(jsCode)) {
    return true;
  }

  final jsonPathMatches = RegExp(r'\$\.').allMatches(jsCode);
  for (final match in jsonPathMatches) {
    final beforeMatch = jsCode.substring(0, match.start);
    final singleQuotes = "'".allMatches(beforeMatch).length;
    final doubleQuotes = '"'.allMatches(beforeMatch).length;
    if (singleQuotes % 2 == 0 && doubleQuotes % 2 == 0) {
      return true;
    }
  }

  return false;
}
