import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gbk_codec/gbk_codec.dart';
import 'package:legado_ios/apis/network/charset_recognizer.dart';

void main() {
  group('CharsetRecognizer', () {
    test('空字节返回空结果', () {
      final recognizer = CharsetRecognizer();

      expect(recognizer.detect(Uint8List(0)), isNull);
      expect(recognizer.detectAll(Uint8List(0)), isEmpty);
    });

    test('UTF-8 BOM 给出最高置信度', () {
      final recognizer = CharsetRecognizer();
      final bytes = Uint8List.fromList([
        0xEF,
        0xBB,
        0xBF,
        ...utf8.encode('hello'),
      ]);

      final match = recognizer.detect(bytes);

      expect(match, isNotNull);
      expect(match!.name, equals('UTF-8'));
      expect(match.confidence, equals(100));
    });

    test('ASCII 内容至少被识别为 UTF-8 候选', () {
      final recognizer = CharsetRecognizer();

      final matches = recognizer.detectAll(
        Uint8List.fromList(ascii.encode('plain ascii chapter title')),
      );

      expect(matches.map((match) => match.name), contains('UTF-8'));
    });

    test('有效 UTF-8 中文内容优先识别为 UTF-8', () {
      final recognizer = CharsetRecognizer();

      final match = recognizer.detect(
        Uint8List.fromList(utf8.encode('第一章 这是一个测试标题')),
      );

      expect(match, isNotNull);
      expect(match!.name, equals('UTF-8'));
      expect(match.confidence, greaterThanOrEqualTo(80));
    });

    test('GBK 中文字节产生中文编码候选', () {
      final recognizer = CharsetRecognizer();

      final matches = recognizer.detectAll(
        Uint8List.fromList(gbk_bytes.encode('第一章 这是一个测试标题')),
      );

      expect(matches.map((match) => match.name), contains('GB18030'));
    });
  });
}
