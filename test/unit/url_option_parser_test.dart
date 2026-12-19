import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

void main() {
  group('UrlOptionParser.parseUrlWithHeaders', () {
    test('应解析标准 headers 对象', () {
      const raw =
          'https://example.com/a.jpg,{"headers":{"Referer":"https://example.com/"}}';
      final parsed = UrlOptionParser.parseUrlWithHeaders(raw);
      expect(parsed.url, equals('https://example.com/a.jpg'));
      expect(parsed.headers?['Referer'], equals('https://example.com/'));
    });

    test('应解析 headers JSON 字符串', () {
      const raw =
          'https://example.com/a.jpg,{"headers":"{\\"Referer\\":\\"https://example.com/\\"}"}';
      final parsed = UrlOptionParser.parseUrlWithHeaders(raw);
      expect(parsed.url, equals('https://example.com/a.jpg'));
      expect(parsed.headers?['Referer'], equals('https://example.com/'));
    });

    test('应解析单引号 options', () {
      const raw =
          "https://example.com/a.jpg,{'headers':{'Referer':'https://example.com/'}}";
      final parsed = UrlOptionParser.parseUrlWithHeaders(raw);
      expect(parsed.url, equals('https://example.com/a.jpg'));
      expect(parsed.headers?['Referer'], equals('https://example.com/'));
    });

    test('普通 URL 不应解析出 headers', () {
      const raw = 'https://example.com/a.jpg';
      final parsed = UrlOptionParser.parseUrlWithHeaders(raw);
      expect(parsed.url, equals(raw));
      expect(parsed.headers, isNull);
    });
  });

  group('UrlOptionParser.extractCharset', () {
    test('应解析标准 JSON charset', () {
      const url =
          '/search,{"method":"POST","body":"key={{key}}","charset":"GBK"}';
      expect(UrlOptionParser.extractCharset(url), equals('GBK'));
    });

    test('应解析包含 {{}} 与逗号的 URL', () {
      const url = '''
{{cookie.removeCookie(source.getKey()),java.ajax(baseUrl).match(/action="(.*?)"/)[1]}},
{
  "body": "searchkey={{key}}",
  "method": "POST",
  "charset": "UTF-8"
}''';
      expect(UrlOptionParser.extractCharset(url), equals('UTF-8'));
    });

    test('应解析 URL 编码的 options', () {
      const url =
          '/search,%7B%22method%22:%22POST%22,%22charset%22:%22GBK%22%7D';
      expect(UrlOptionParser.extractCharset(url), equals('GBK'));
    });

    test('应兼容 charset=gb2312 旧格式', () {
      const url = '/search,charset=gb2312';
      expect(UrlOptionParser.extractCharset(url), equals('gb2312'));
    });

    test('无 charset 返回 null', () {
      const url = '/search,{"method":"GET"}';
      expect(UrlOptionParser.extractCharset(url), isNull);
    });
  });
}
