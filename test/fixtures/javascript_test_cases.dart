import 'dart:io';

// test/fixtures/javascript_test_cases.dart

/// JavaScript测试用例集合
class JavaScriptTestCases {
  /// 封面URL处理 - 从书籍URL提取ID并生成封面URL
  /// 来源: realBookSourceJson的ruleSearch.coverUrl
  static Future<String> get coverUrlFromBookUrl async => await File(
    'test/fixtures/js_scripts/cover_url_from_book_url.js',
  ).readAsString();

  /// 测试输入: "http://www.xbiquta.com/12345/"
  /// 预期输出: "http://www.xbiquta.com/files/article/image/12/12345/12345s.jpg"

  /// 测试输入: "http://www.xbiquta.com/67890"
  /// 预期输出: "http://www.xbiquta.com/files/article/image/67/67890/67890s.jpg"

  /// 字符串处理测试 - 移除多余文本
  /// 参考Android JsTest.kt testReplace()
  static const String textCleanup = '''
s=result.match(/(.{1,6}?)(第.*)/);
n=s[2].length-parseInt(6-s[1].length);
s[2].substr(0,n);
''';

  /// 测试输入: "筳彩涫第七百一十四章 人头树鮺舦綸"
  /// 预期输出: "第七百一十四章 人头树"

  /// 数组遍历测试
  /// 参考Android JsTest.kt javaListForEach()
  static const String arrayForEach = '''
var result = 0
list.forEach(item => {result = result + item})
result
''';

  /// 测试输入: [1, 2, 3]
  /// 预期输出: 6

  /// 类型判断测试
  /// 参考Android JsTest.kt typeofString()
  static const String typeCheck = '''
s = "" + String()
typeof s
''';

  /// 预期输出: "string"
}
