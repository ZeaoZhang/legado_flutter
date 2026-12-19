import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/javascript/rule_hook_executor.dart';
import 'package:legado_ios/services/javascript/rule_js_executor.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'imageDecode receives bytes as result and returns transformed bytes',
    () async {
      final jsExecutor = RuleJsExecutor();
      addTearDown(jsExecutor.dispose);
      final hookExecutor = RuleHookExecutor(jsExecutor: jsExecutor);
      final source = BookSource(
        bookSourceUrl: 'https://source.example',
        bookSourceName: '图片解码测试源',
        ruleContent: ContentRule(
          imageDecode:
              r'@js:result.map(function(value) { return (value + 1) & 255; })',
        ),
      );
      final book = Book(
        bookUrl: 'https://source.example/book/1',
        origin: source.bookSourceUrl,
        name: '图片书',
      );
      final chapter = BookChapter(
        bookUrl: book.bookUrl,
        url: 'https://source.example/chapter/1',
        title: '第一章',
        index: 0,
      );
      final input = Uint8List.fromList([0, 10, 255]);
      final isTypedArray = await jsExecutor.execute(
        'result instanceof Uint8Array',
        RuleContext(resultBytes: input),
      );
      expect(isTypedArray, isTrue);

      final decoded = await hookExecutor.executeImageDecodeBytes(
        source: source,
        imageBytes: input,
        imageUrl: 'https://source.example/image.jpg',
        book: book,
        chapter: chapter,
      );

      expect(decoded, [1, 11, 0]);
    },
  );

  test('imageDecode Uint8Array output is converted back to bytes', () async {
    final jsExecutor = RuleJsExecutor();
    addTearDown(jsExecutor.dispose);
    final hookExecutor = RuleHookExecutor(jsExecutor: jsExecutor);
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: 'typed array output source',
      ruleContent: ContentRule(
        imageDecode:
            r'@js:Uint8Array.from(result, function(value) { return (value ^ 255) & 255; })',
      ),
    );
    final book = Book(
      bookUrl: 'https://source.example/book/1',
      origin: source.bookSourceUrl,
      name: '图片书',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://source.example/chapter/1',
      title: '第一章',
      index: 0,
    );

    final decoded = await hookExecutor.executeImageDecodeBytes(
      source: source,
      imageBytes: Uint8List.fromList([0, 10, 255]),
      imageUrl: 'https://source.example/image.jpg',
      book: book,
      chapter: chapter,
    );

    expect(decoded, [255, 245, 0]);
  });

  test('imageDecode without a rule returns original bytes', () async {
    final jsExecutor = RuleJsExecutor();
    addTearDown(jsExecutor.dispose);
    final hookExecutor = RuleHookExecutor(jsExecutor: jsExecutor);
    final source = BookSource(
      bookSourceUrl: 'https://source.example',
      bookSourceName: '无解码规则源',
    );
    final book = Book(
      bookUrl: 'https://source.example/book/1',
      origin: source.bookSourceUrl,
      name: '图片书',
    );
    final chapter = BookChapter(
      bookUrl: book.bookUrl,
      url: 'https://source.example/chapter/1',
      title: '第一章',
      index: 0,
    );
    final input = Uint8List.fromList([1, 2, 3]);

    final decoded = await hookExecutor.executeImageDecodeBytes(
      source: source,
      imageBytes: input,
      imageUrl: 'https://source.example/image.jpg',
      book: book,
      chapter: chapter,
    );

    expect(identical(decoded, input), isTrue);
  });
}
