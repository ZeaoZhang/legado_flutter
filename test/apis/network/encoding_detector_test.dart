import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:gbk_codec/gbk_codec.dart';
import 'package:legado_ios/apis/network/encoding_detector.dart';

void main() {
  group('EncodingDetector compression', () {
    test('按 gzip 魔数解压内容', () {
      const text = 'hello gzip 中文';
      final compressed = Uint8List.fromList(gzip.encode(utf8.encode(text)));

      expect(EncodingDetector.isGzipCompressed(compressed), isTrue);
      expect(
        utf8.decode(EncodingDetector.decompress(compressed)),
        equals(text),
      );
    });

    test('按 deflate 头解压 zlib 内容', () {
      const text = 'hello deflate 中文';
      final compressed = Uint8List.fromList(zlib.encode(utf8.encode(text)));

      expect(EncodingDetector.isZlibCompressed(compressed), isTrue);
      expect(
        utf8.decode(
          EncodingDetector.decompress(compressed, contentEncoding: 'deflate'),
        ),
        equals(text),
      );
    });

    test('声明 gzip 但内容已解压时返回原始字节', () {
      final plain = Uint8List.fromList(utf8.encode('already decoded'));

      expect(
        EncodingDetector.decompress(plain, contentEncoding: 'gzip'),
        equals(plain),
      );
    });
  });

  group('EncodingDetector charset detection', () {
    test('从 Content-Type 和 HTML meta 提取编码', () {
      expect(
        EncodingDetector.detectFromContentType('text/html; charset=GB2312'),
        equals('gbk'),
      );
      expect(
        EncodingDetector.detectFromHtml(
          '<html><head><meta charset="utf8"></head></html>',
        ),
        equals('utf-8'),
      );
      expect(
        EncodingDetector.detectFromHtml(
          '<meta http-equiv="content-type" content="text/html; charset=GBK">',
        ),
        equals('gbk'),
      );
    });

    test('无声明的 GBK 书目不受长 ASCII 页头影响', () {
      final html =
          '<html><!--${'x' * 9000}--><h4>山海纪</h4><small>云舟 / 著</small></html>';
      final bytes = Uint8List.fromList(gbk_bytes.encode(html));
      expect(
        EncodingDetector.decode(
          bytes: bytes,
        ).endsWith('<h4>山海纪</h4><small>云舟 / 著</small></html>'),
        isTrue,
      );
    });

    test('服务器误报 UTF-8 时识别无 meta 的 GBK 正文', () {
      const text = '第一章 山海之间的故事，这是一个中文小说正文测试。';
      expect(
        EncodingDetector.decode(
          bytes: Uint8List.fromList(gbk_bytes.encode(text)),
          contentType: 'text/html; charset=utf-8',
        ),
        text,
      );
    });

    test('识别常见 BOM', () {
      expect(
        EncodingDetector.detectFromBom(Uint8List.fromList([0xEF, 0xBB, 0xBF])),
        equals('utf-8'),
      );
      expect(
        EncodingDetector.detectFromBom(Uint8List.fromList([0xFF, 0xFE])),
        equals('utf-16le'),
      );
      expect(
        EncodingDetector.detectFromBom(
          Uint8List.fromList([0x00, 0x00, 0xFE, 0xFF]),
        ),
        equals('utf-32be'),
      );
    });

    test('声明 GB2312 时按 GBK 解码中文内容', () {
      const text = '第一章 测试标题';
      final bytes = Uint8List.fromList(gbk_bytes.encode(text));

      expect(
        EncodingDetector.decode(bytes: bytes, declaredEncoding: 'gb2312'),
        equals(text),
      );
    });

    test('通过 UTF-16LE BOM 解码内容', () {
      final bytes = Uint8List.fromList([0xFF, 0xFE, 0x41, 0x00, 0x42, 0x00]);

      expect(EncodingDetector.decode(bytes: bytes), equals('AB'));
    });
  });
}
