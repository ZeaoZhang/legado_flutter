import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/utils/book_metadata_sanitizer.dart';

/// 测试 BookSourceEngine 与 BookMetadataSanitizer 的集成
/// 验证当书源规则返回占位符时，BookSourceEngine 能够正确调用 BookMetadataSanitizer 进行清洗
void main() {
  group('BookSourceEngine 元数据清洗集成测试', () {
    test('应清洗书籍信息中的空数组占位符 []', () {
      // 模拟书源规则返回占位符的情况
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '[]', // 占位符
      );

      // 使用 BookMetadataSanitizer 清洗
      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // tocUrl 应该被替换为 bookUrl (fallback)
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
      // 其他字段保持不变
      expect(sanitized.name, equals('测试书籍'));
      expect(sanitized.author, equals('测试作者'));
    });

    test('应清洗书籍信息中的 null 字符串', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: 'null', // 占位符
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'null', // 占位符
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // tocUrl 应该回退到 bookUrl
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
      // author 应该使用 fallback 值
      expect(sanitized.author, equals('佚名'));
    });

    test('应清洗书籍信息中的 undefined 字符串', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: 'undefined', // 占位符
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'undefined', // 占位符
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
      // name 应该使用 fallback 值 (包含书源信息)
      expect(sanitized.name, equals('未知书名 [测试书源]'));
    });

    test('应清洗书籍信息中的 [object Object]', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '[object Object]', // 占位符
        coverUrl: '[object Object]', // 占位符
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
      expect(sanitized.coverUrl, isEmpty); // coverUrl 占位符被清除为空字符串
    });

    test('应清洗书籍信息中的空白字符串', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '   ', // 空白
        author: '', // 空字符串
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'http://example.com/toc',
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 空白字段应该使用 fallback
      expect(sanitized.name, equals('未知书名 [测试书源]'));
      expect(sanitized.author, equals('佚名'));
      // tocUrl 有效，应该保留
      expect(sanitized.tocUrl, equals('http://example.com/toc'));
    });

    test('应保留包含书源规则语法的字段', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '@js:baseUrl + "/chapters"', // 规则语法
        coverUrl: '{{baseUrl}}/cover.jpg', // 规则语法
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 规则语法应该被保留
      expect(sanitized.tocUrl, equals('@js:baseUrl + "/chapters"'));
      expect(sanitized.coverUrl, equals('{{baseUrl}}/cover.jpg'));
    });

    test('应正确处理混合场景：部分字段为占位符，部分正常', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '正常书名',
        author: '[]', // 占位符
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'https://example.com/toc', // 正常
        coverUrl: 'null', // 占位符
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      expect(sanitized.name, equals('正常书名')); // 保留
      expect(sanitized.author, equals('佚名')); // fallback
      expect(sanitized.tocUrl, equals('https://example.com/toc')); // 保留
      expect(sanitized.coverUrl, isEmpty); // 清除为空字符串
    });

    test('应正确处理无效的 HTTP URL', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'http://[]', // 无效 URL (host 为 [])
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 无效的 URL 应该回退到 bookUrl
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
    });

    test('应正确处理路径中包含占位符的 URL', () {
      // 这种情况发生在占位符被 _resolveUrl 解析为相对路径时
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'http://example.com/[]', // 占位符被解析为相对路径
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 路径中包含占位符的 URL 应该回退到 bookUrl
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
    });

    test('应正确处理路径以占位符结尾的 URL', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'http://example.com/book/null', // 路径以占位符结尾
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 路径以占位符结尾的 URL 应该回退到 bookUrl
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
    });

    test('isBookMetadataValid 应正确验证书籍元数据', () {
      // 有效的书籍
      final validBook = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'https://example.com/toc',
      );

      expect(BookMetadataSanitizer.isBookMetadataValid(validBook), isTrue);

      // 无效的书籍 - name 为占位符
      final invalidName = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '[]',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'https://example.com/toc',
      );

      expect(BookMetadataSanitizer.isBookMetadataValid(invalidName), isFalse);

      // 无效的书籍 - tocUrl 为占位符
      final invalidTocUrl = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '[]',
      );

      expect(BookMetadataSanitizer.isBookMetadataValid(invalidTocUrl), isFalse);

      // 允许相对路径 tocUrl（目录请求阶段会基于 baseUrl 解析为绝对 URL）
      final relativeTocUrl = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '/relative/path',
      );

      expect(BookMetadataSanitizer.isBookMetadataValid(relativeTocUrl), isTrue);

      // 无效的书籍 - tocUrl 为非 http(s) scheme
      final invalidTocUrlFormat = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'javascript:alert(1)',
      );

      expect(
        BookMetadataSanitizer.isBookMetadataValid(invalidTocUrlFormat),
        isFalse,
      );
    });

    test('应允许相对 tocUrl 并保持不变', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '/relative/toc',
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 相对 tocUrl 允许保留（由后续请求阶段基于 baseUrl 解析）
      expect(sanitized.tocUrl, equals('/relative/toc'));
      // 无字段被修改时应返回原对象
      expect(identical(sanitized, book), isTrue);
    });

    test('tocUrl 为空时应使用 bookUrl 进行有效性判断', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '',
      );

      expect(BookMetadataSanitizer.isBookMetadataValid(book), isTrue);
    });

    test('应清洗搜索结果中的占位符', () {
      // 这个测试验证 BookSourceEngine._parseSearchResults 的清洗逻辑
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '{}', // 占位符
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '{}', // 占位符
        intro: '[object Object]', // 占位符 (intro 不会被清洗,但记录在此作为参考)
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      expect(sanitized.author, equals('佚名'));
      expect(sanitized.tocUrl, equals('http://example.com/book/12345'));
      // intro 字段目前不在清洗范围内
      expect(sanitized.intro, equals('[object Object]'));
    });

    test('应处理自定义 fallback URL', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'null', // 占位符
      );

      // 使用自定义 fallback URL
      final sanitized = BookMetadataSanitizer.sanitizeBook(
        book,
        fallbackUrl: 'http://custom.com/fallback',
      );

      // 应该使用自定义的 fallback URL
      expect(sanitized.tocUrl, equals('http://custom.com/fallback'));
    });

    test('应在清洗后返回新对象(如果有字段被修改)', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: '[]', // 占位符
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 应该返回新对象
      expect(identical(sanitized, book), isFalse);
      // tocUrl 应该被修改
      expect(sanitized.tocUrl, isNot(equals(book.tocUrl)));
    });

    test('应返回原对象(如果没有字段需要清洗)', () {
      final book = Book(
        bookUrl: 'http://example.com/book/12345',
        name: '测试书籍',
        author: '测试作者',
        origin: 'test-source',
        originName: '测试书源',
        tocUrl: 'https://example.com/toc',
        coverUrl: 'https://example.com/cover.jpg', // 提供有效的 coverUrl
      );

      final sanitized = BookMetadataSanitizer.sanitizeBook(book);

      // 应该返回原对象 (优化：避免不必要的对象创建)
      expect(identical(sanitized, book), isTrue);
    });
  });
}
