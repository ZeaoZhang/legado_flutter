import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';

void main() {
  group('MangaImageParser.parse', () {
    test('应解析普通漫画图片 URL', () {
      const content = '''
<p>正文</p>
<img src="https://img.example.com/1.jpg">
<img src='https://img.example.com/2.jpg'>
''';
      final requests = MangaImageParser.parse(content);
      expect(requests.length, 2);
      expect(requests[0].imageUrl, 'https://img.example.com/1.jpg');
      expect(requests[0].httpHeaders, isNull);
      expect(requests[1].imageUrl, 'https://img.example.com/2.jpg');
      expect(requests[1].httpHeaders, isNull);
    });

    test('应解析带 headers 的历史不规范 img src', () {
      const content = '''
<img src="https://mhpic.manhualang.com/a.webp,{"headers":"{\\"Referer\\":\\"https://www.manmanapp.com/comic-112748.html&chapter_id=123\\"}"}">
''';
      final requests = MangaImageParser.parse(content);
      expect(requests.length, 1);
      expect(requests.first.imageUrl, 'https://mhpic.manhualang.com/a.webp');
      expect(
        requests.first.httpHeaders?['Referer'],
        'https://www.manmanapp.com/comic-112748.html&chapter_id=123',
      );
    });

    test('应解析 HTML 实体编码的 options', () {
      const content = '''
<img src="https://mhpic.manhualang.com/b.webp,{&quot;headers&quot;:&quot;{\\&quot;Referer\\&quot;:\\&quot;https://www.manmanapp.com/comic-112748.html\\&quot;}&quot;}">
''';
      final requests = MangaImageParser.parse(content);
      expect(requests.length, 1);
      expect(requests.first.imageUrl, 'https://mhpic.manhualang.com/b.webp');
      expect(
        requests.first.httpHeaders?['Referer'],
        'https://www.manmanapp.com/comic-112748.html',
      );
    });

    test('应兼容 src 后带其他属性的标准 img 标签', () {
      const content = '''
<img class="manga" src="https://img.example.com/3.jpg" alt="第三张">
<img src='https://img.example.com/4.jpg' data-id='4'>
''';
      final requests = MangaImageParser.parse(content);
      expect(requests.length, 2);
      expect(requests[0].imageUrl, 'https://img.example.com/3.jpg');
      expect(requests[1].imageUrl, 'https://img.example.com/4.jpg');
    });

    test('应兼容带 headers 的 src 且后续仍有属性', () {
      const content = '''
<img src="https://mhpic.manhualang.com/c.webp,{"headers":"{\\"Referer\\":\\"https://www.manmanapp.com/comic-112748.html\\"}"}" alt="c">
''';
      final requests = MangaImageParser.parse(content);
      expect(requests.length, 1);
      expect(requests.first.imageUrl, 'https://mhpic.manhualang.com/c.webp');
      expect(
        requests.first.httpHeaders?['Referer'],
        'https://www.manmanapp.com/comic-112748.html',
      );
    });

    test(
      'parseContentSegments preserves text/image order and decodes entities',
      () {
        const content =
            '图片前文<img src="https://img.example.com/inline.jpg">图片后文 &amp; 更多';
        final segments = MangaImageParser.parseContentSegments(content);

        expect(segments, hasLength(3));
        expect(segments[0].text, '图片前文');
        expect(segments[0].imageRequest, isNull);
        expect(segments[1].text, isNull);
        expect(
          segments[1].imageRequest?.imageUrl,
          'https://img.example.com/inline.jpg',
        );
        expect(segments[2].text, '图片后文 & 更多');
      },
    );

    test('parseContentSegments preserves multiple block/image segments', () {
      const content =
          '<p>第一段</p><img src="https://img.example.com/one.jpg">'
          '<p>第二段&amp;正文</p><img src="https://img.example.com/two.jpg">尾段';
      final segments = MangaImageParser.parseContentSegments(content);

      expect(segments, hasLength(5));
      expect(segments[0].text?.trim(), '第一段');
      expect(
        segments[1].imageRequest?.imageUrl,
        'https://img.example.com/one.jpg',
      );
      expect(segments[2].text?.trim(), '第二段&正文');
      expect(
        segments[3].imageRequest?.imageUrl,
        'https://img.example.com/two.jpg',
      );
      expect(segments[4].text, '尾段');
    });

    test('无图片标签时返回空列表', () {
      const content = '<p>纯文本正文</p>';
      final requests = MangaImageParser.parse(content);
      expect(requests, isEmpty);
    });
  });
}
