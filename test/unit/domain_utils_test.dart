import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/domain_utils.dart';

void main() {
  group('DomainUtils inferCookieDomains()', () {
    test('应该为主域名生成三个变体', () {
      final domains = DomainUtils.inferCookieDomains('example.com');

      expect(domains, hasLength(3));
      expect(domains[0], 'example.com'); // 主域名
      expect(domains[1], 'www.example.com'); // www 子域名
      expect(domains[2], 'm.example.com'); // m 子域名
    });

    test('应该移除 www. 前缀并生成三个变体', () {
      final domains = DomainUtils.inferCookieDomains('www.example.com');

      expect(domains, hasLength(3));
      expect(domains[0], 'example.com');
      expect(domains[1], 'www.example.com');
      expect(domains[2], 'm.example.com');
    });

    test('应该移除 m. 前缀并生成三个变体', () {
      final domains = DomainUtils.inferCookieDomains('m.example.com');

      expect(domains, hasLength(3));
      expect(domains[0], 'example.com');
      expect(domains[1], 'www.example.com');
      expect(domains[2], 'm.example.com');
    });

    test('应该处理多级域名（保留二级域名之后的部分）', () {
      final domains = DomainUtils.inferCookieDomains('www.qidian.com');

      expect(domains, hasLength(3));
      expect(domains[0], 'qidian.com');
      expect(domains[1], 'www.qidian.com');
      expect(domains[2], 'm.qidian.com');
    });

    test('应该忽略大小写（www.）', () {
      final domains = DomainUtils.inferCookieDomains('WWW.example.com');

      expect(domains[0], 'example.com');
      expect(domains[1], 'www.example.com');
      expect(domains[2], 'm.example.com');
    });

    test('应该忽略大小写（M.）', () {
      final domains = DomainUtils.inferCookieDomains('M.example.com');

      expect(domains[0], 'example.com');
      expect(domains[1], 'www.example.com');
      expect(domains[2], 'm.example.com');
    });

    test('真实场景：起点书源域名', () {
      final domains = DomainUtils.inferCookieDomains('qidian.com');

      expect(domains, contains('qidian.com'));
      expect(domains, contains('www.qidian.com'));
      expect(domains, contains('m.qidian.com'));
    });

    test('真实场景：www.qidian.com', () {
      final domains = DomainUtils.inferCookieDomains('www.qidian.com');

      // 应该规范化为主域名，然后生成三个变体
      expect(domains[0], 'qidian.com');
      expect(domains[1], 'www.qidian.com');
      expect(domains[2], 'm.qidian.com');
    });

    test('真实场景：m.qidian.com', () {
      final domains = DomainUtils.inferCookieDomains('m.qidian.com');

      // 应该规范化为主域名，然后生成三个变体
      expect(domains[0], 'qidian.com');
      expect(domains[1], 'www.qidian.com');
      expect(domains[2], 'm.qidian.com');
    });

    test('边界条件：空字符串', () {
      final domains = DomainUtils.inferCookieDomains('');

      expect(domains, hasLength(3));
      expect(domains[0], '');
      expect(domains[1], 'www.');
      expect(domains[2], 'm.');
    });

    test('边界条件：只有 www.', () {
      final domains = DomainUtils.inferCookieDomains('www.');

      expect(domains, hasLength(3));
      expect(domains[0], '');
      expect(domains[1], 'www.');
      expect(domains[2], 'm.');
    });

    test('边界条件：包含端口号的域名', () {
      // 注意：这个函数接收的应该是纯域名，不包含端口
      // 但为了健壮性，测试一下边界情况
      final domains = DomainUtils.inferCookieDomains('example.com:8080');

      expect(domains[0], 'example.com:8080');
      expect(domains[1], 'www.example.com:8080');
      expect(domains[2], 'm.example.com:8080');
    });
  });

  group('DomainUtils extractDomain()', () {
    test('应该从 HTTPS URL 中提取域名', () {
      final domain = DomainUtils.extractDomain('https://www.example.com/path');

      expect(domain, 'www.example.com');
    });

    test('应该从 HTTP URL 中提取域名', () {
      final domain = DomainUtils.extractDomain('http://example.com/api');

      expect(domain, 'example.com');
    });

    test('应该从带端口的 URL 中提取域名', () {
      final domain = DomainUtils.extractDomain('https://example.com:8080/api');

      expect(domain, 'example.com');
    });

    test('应该处理带查询参数的 URL', () {
      final domain = DomainUtils.extractDomain(
        'https://example.com/path?key=value',
      );

      expect(domain, 'example.com');
    });

    test('应该处理带 fragment 的 URL', () {
      final domain = DomainUtils.extractDomain(
        'https://example.com/path#section',
      );

      expect(domain, 'example.com');
    });

    test('无效 URL 应该返回 null', () {
      final domain = DomainUtils.extractDomain('not a url');

      expect(domain, isNull);
    });

    test('空字符串应该返回 null', () {
      final domain = DomainUtils.extractDomain('');

      expect(domain, isNull);
    });
  });

  group('DomainUtils normalizeDomain()', () {
    test('应该移除 www. 前缀', () {
      final normalized = DomainUtils.normalizeDomain('www.example.com');

      expect(normalized, 'example.com');
    });

    test('应该移除 m. 前缀', () {
      final normalized = DomainUtils.normalizeDomain('m.example.com');

      expect(normalized, 'example.com');
    });

    test('主域名应该保持不变', () {
      final normalized = DomainUtils.normalizeDomain('example.com');

      expect(normalized, 'example.com');
    });

    test('应该忽略大小写（WWW.）', () {
      final normalized = DomainUtils.normalizeDomain('WWW.example.com');

      expect(normalized, 'example.com');
    });

    test('应该忽略大小写（M.）', () {
      final normalized = DomainUtils.normalizeDomain('M.example.com');

      expect(normalized, 'example.com');
    });

    test('多级子域名应该只移除第一级的 www/m', () {
      final normalized = DomainUtils.normalizeDomain('www.api.example.com');

      // 只移除最前面的 www.
      expect(normalized, 'api.example.com');
    });

    test('边界条件：空字符串', () {
      final normalized = DomainUtils.normalizeDomain('');

      expect(normalized, '');
    });

    test('边界条件：只有 www.', () {
      final normalized = DomainUtils.normalizeDomain('www.');

      expect(normalized, '');
    });
  });

  group('DomainUtils 集成场景', () {
    test('从 URL 提取域名并推断 Cookie 域名列表', () {
      // 模拟真实场景：从登录 URL 提取域名，然后推断需要保存的域名
      final url = 'https://www.qidian.com/login';
      final domain = DomainUtils.extractDomain(url);

      expect(domain, 'www.qidian.com');

      final cookieDomains = DomainUtils.inferCookieDomains(domain!);

      expect(cookieDomains, hasLength(3));
      expect(cookieDomains, contains('qidian.com'));
      expect(cookieDomains, contains('www.qidian.com'));
      expect(cookieDomains, contains('m.qidian.com'));
    });

    test('规范化域名用于去重检查', () {
      // 模拟场景：检查两个域名是否指向同一主域名
      final domain1 = 'www.qidian.com';
      final domain2 = 'm.qidian.com';
      final domain3 = 'qidian.com';

      final normalized1 = DomainUtils.normalizeDomain(domain1);
      final normalized2 = DomainUtils.normalizeDomain(domain2);
      final normalized3 = DomainUtils.normalizeDomain(domain3);

      // 三个域名规范化后应该相同
      expect(normalized1, normalized2);
      expect(normalized2, normalized3);
      expect(normalized1, 'qidian.com');
    });
  });
}
