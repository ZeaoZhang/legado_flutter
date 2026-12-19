import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/javascript/js_lib_preprocessor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('JsLibPreprocessor', () {
    late JsLibPreprocessor preprocessor;

    setUp(() {
      preprocessor = JsLibPreprocessor.instance;
    });

    group('containsAndroidCode', () {
      test('检测 JavaImporter', () {
        const code = 'var javaImport = new JavaImporter();';
        expect(preprocessor.containsAndroidCode(code), isTrue);
      });

      test('检测 Packages 命名空间', () {
        const code = 'Packages.java.lang.System.currentTimeMillis()';
        expect(preprocessor.containsAndroidCode(code), isTrue);
      });

      test('检测 com.jayway.jsonpath', () {
        const code = 'com.jayway.jsonpath.JsonPath.read(data, path)';
        expect(preprocessor.containsAndroidCode(code), isTrue);
      });

      test('检测 io.legado.app', () {
        const code = 'io.legado.app.model.analyzeRule.AnalyzeRule()';
        expect(preprocessor.containsAndroidCode(code), isTrue);
      });

      test('检测 java.lang.String', () {
        const code = 'new java.lang.String(str).getBytes("UTF-8")';
        expect(preprocessor.containsAndroidCode(code), isTrue);
      });

      test('纯 JS 代码应返回 false', () {
        const code = '''
function getArguments(open_argument, key) {
  try {
    open_argument = JSON.parse(open_argument);
  } catch (e) {
    open_argument = { media: "小说" };
  }
  return key ? open_argument[key] : open_argument;
}
''';
        expect(preprocessor.containsAndroidCode(code), isFalse);
      });
    });

    group('preprocess', () {
      test('空字符串应直接返回', () {
        expect(preprocessor.preprocess(''), equals(''));
      });

      test('纯 JS 代码应不被修改（无 polyfill 注入）', () {
        const code = 'function foo() { return 1; }';
        final result = preprocessor.preprocess(code);
        // 纯 JS 不包含 Android 代码，不应注入 polyfill
        expect(result, equals(code));
      });

      test('替换 new JavaImporter() 为空对象', () {
        const code = 'var javaImport = new JavaImporter();';
        final result = preprocessor.preprocess(code);
        expect(result, contains('var javaImport = {};'));
      });

      test('删除 importClass 调用', () {
        const code = '''
var javaImport = new JavaImporter();
javaImport.importClass(Packages.android.util.Base64);
''';
        final result = preprocessor.preprocess(code);
        expect(result, contains('// [已移除] importClass 调用'));
        expect(result, isNot(contains('javaImport.importClass')));
      });

      test('替换 System.currentTimeMillis() 为 Date.now()', () {
        const code =
            'var time = Packages.java.lang.System.currentTimeMillis();';
        final result = preprocessor.preprocess(code);
        expect(result, contains('Date.now()'));
        expect(
          result,
          isNot(contains('Packages.java.lang.System.currentTimeMillis')),
        );
      });

      test('替换 Base64.encodeToString', () {
        const code =
            'Packages.android.util.Base64.encodeToString(bytes, Packages.android.util.Base64.NO_WRAP)';
        final result = preprocessor.preprocess(code);
        expect(result, contains('__polyfill_base64Encode(bytes)'));
      });

      test('替换 Base64.decode', () {
        const code = 'Packages.android.util.Base64.decode(str, 0)';
        final result = preprocessor.preprocess(code);
        expect(result, contains('__polyfill_base64Decode(str)'));
      });

      test('替换 java.lang.String.getBytes', () {
        const code = 'new java.lang.String(str).getBytes("UTF-8")';
        final result = preprocessor.preprocess(code);
        expect(result, contains('__polyfill_strToBytes(str, "UTF-8")'));
      });

      test('替换 JsonPath.read', () {
        const code =
            'com.jayway.jsonpath.JsonPath.read(rr0, \'\$.list[0:4].title\')';
        final result = preprocessor.preprocess(code);
        expect(result, contains('__polyfill_jsonPath'));
      });

      test('处理真实的 轻文库 jsLib', () {
        const jsLib = '''
let base_url = "http://app.wenku8.com/android.php";

function Update() {
    try {
        let burl = "https://wenku8-relay.mewx.org/,";
        let by = "action=novellist&sort=lastupdate&page={{page}}&t=0";
        const timetoken = Packages.java.lang.System.currentTimeMillis();
        const base64Encode = (str) => {
            const bytes = new java.lang.String(str).getBytes("UTF-8");
            return Packages.android.util.Base64.encodeToString(bytes, Packages.android.util.Base64.NO_WRAP);
        };

        return burl;

    } catch (e) {
        Packages.java.lang.System.err.println("Update函数错误: " + e);
        return "";
    }
}
''';
        final result = preprocessor.preprocess(jsLib);

        // 验证替换
        expect(result, contains('Date.now()'));
        expect(result, contains('__polyfill_strToBytes'));
        expect(result, contains('__polyfill_base64Encode'));
        expect(result, contains('console.error'));

        // 验证 polyfill 被注入
        expect(result, contains('function __polyfill_base64Encode'));
        expect(result, contains('function __polyfill_strToBytes'));

        // 验证原始函数被保留
        expect(result, contains('function Update()'));
        // 注意：顶层 let 被转换为 var（避免重复声明错误）
        expect(result, contains('var base_url'));
      });

      test('处理真实的 大灰狼 jsLib (包含 getArguments)', () {
        const jsLib = '''
function getArguments(open_argument, key) {
  try {
    open_argument = JSON.parse(open_argument);
  } catch (e) {
    open_argument = {
      media: "小说",
      server: "http://example.com",
    };
  }
  if (key) {
    return open_argument[key];
  } else {
    return open_argument;
  }
}

function decrypt(Text) {
  return Text;
}
''';
        final result = preprocessor.preprocess(jsLib);

        // 这个 jsLib 不包含 Android 特有代码，应该原样返回
        expect(result, equals(jsLib));
        expect(result, contains('function getArguments'));
        expect(result, contains('function decrypt'));
      });

      test('with 块应被正确展开', () {
        const code = '''
var javaImport = new JavaImporter();
javaImport.importClass(Packages.android.util.Base64);
with (javaImport) {
  function encode(str) {
    return Base64.encodeToString(str, 0);
  }
  function decode(str) {
    return Base64.decode(str, 0);
  }
}
''';
        final result = preprocessor.preprocess(code);

        // with 块应被展开
        expect(result, contains('// [with 块已展开]'));
        expect(result, contains('function encode'));
        expect(result, contains('function decode'));
        expect(result, isNot(contains('with (javaImport)')));
      });
    });

    group('getProcessingStats', () {
      test('返回正确的统计信息', () {
        const original = '''
var javaImport = new JavaImporter();
Packages.java.lang.System.currentTimeMillis();
com.jayway.jsonpath.JsonPath.read(data, path);
''';
        final processed = preprocessor.preprocess(original);
        final stats = preprocessor.getProcessingStats(original, processed);

        expect(stats['containsAndroidCode'], isTrue);
        expect(stats['hasJavaImporter'], isTrue);
        expect(stats['hasPackages'], isTrue);
        expect(stats['hasJsonPath'], isTrue);
        expect(stats['hasLegadoApp'], isFalse);
      });
    });

    group('变量声明处理', () {
      test('只处理花括号外的顶层 let 声明', () {
        // 测试策略：
        // - 花括号外的 let（包括 for 循环初始化）会被转换为 var
        // - 花括号内的 let 保持不变（块级作用域）
        const code = '''
for (let i = 0; i < 10; i++) {
  let x = i;
}
for (let i = 0; i < 5; i++) {
  let x = i * 2;
}
''';
        final result = preprocessor.preprocess(code);

        // 花括号内的 let x 应该保持不变
        expect(RegExp(r'\blet x\b').allMatches(result).length, equals(2));
        // for 循环初始化的 let i 会被转换为 var（因为在花括号外）
        expect(RegExp(r'\bvar i\b').allMatches(result).length, equals(2));
        expect(RegExp(r'\blet i\b').allMatches(result).length, equals(0));
      });
    });

    // 注意：箭头函数转换功能已移除
    // QuickJS 完全支持 ES6 箭头函数，无需转换。
    // 之前的转换逻辑会破坏多行箭头表达式（如返回数组/对象），
    // 导致生成无效的 JavaScript 代码。
    group('箭头函数保留（无转换）', () {
      test('保留箭头函数语法', () {
        const code = 'var fn = (a, b) => { return a + b; };';
        final result = preprocessor.preprocess(code);
        // 箭头函数应该原样保留，QuickJS 原生支持
        expect(result, contains('=>'));
      });

      test('保留多行箭头函数表达式', () {
        const code = '''getHost = (a, b, c, d) => [
    ["https://"][0],
    ["reading", "api"][b || 0],
].join("");''';
        final result = preprocessor.preprocess(code);
        // 关键：多行箭头函数必须原样保留，不能被破坏
        expect(result, contains('=>'));
        expect(result, contains('.join("")'));
      });

      test('保留 IIFE 箭头函数', () {
        const code = '(() => {})()';
        final result = preprocessor.preprocess(code);
        // IIFE 箭头函数应该原样保留
        expect(result, contains('(() => {})()'));
      });
    });
  });
}
