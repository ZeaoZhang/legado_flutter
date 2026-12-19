import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/file/pdf_page_image_service.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';

import '../../test_utils/test_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('legado/pdf_renderer');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  late TestEnvironment environment;
  late List<MethodCall> calls;

  setUp(() async {
    environment = await TestEnvironment.setup();
    calls = <MethodCall>[];
  });

  tearDown(() async {
    messenger.setMockMethodCallHandler(channel, null);
    await environment.tearDown();
  });

  group('PdfPageImageService platform channel', () {
    test(
      'renders a PDF page through the platform channel and caches it',
      () async {
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call);
          final args = Map<String, Object?>.from(call.arguments as Map);
          final outputPath = args['outputPath']! as String;
          await File(outputPath).writeAsBytes(<int>[1, 2, 3], flush: true);
          return outputPath;
        });

        final pdfFile = await _pdfFile(environment.tempDir, 'sample.pdf');
        final uri = PdfParser().buildPageUri(pdfFile.path, 3);
        final service = PdfPageImageService();

        final rendered = await service.renderPageToFile(uri, maxWidth: 960);

        expect(await rendered.exists(), isTrue);
        expect(await rendered.readAsBytes(), equals(<int>[1, 2, 3]));
        expect(calls, hasLength(1));
        expect(calls.single.method, 'renderPage');

        final args = Map<String, Object?>.from(calls.single.arguments as Map);
        expect(args['filePath'], pdfFile.path);
        expect(args['pageIndex'], 3);
        expect(args['outputPath'], rendered.path);
        expect(args['maxWidth'], 960);

        calls.clear();
        final cached = await service.renderPageToFile(uri, maxWidth: 320);

        expect(cached.path, rendered.path);
        expect(calls, isEmpty);
      },
    );

    test('rejects invalid PDF page URIs before calling the channel', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return null;
      });

      await expectLater(
        PdfPageImageService().renderPageToFile('file:///tmp/book.pdf'),
        throwsA(isA<ArgumentError>()),
      );
      expect(calls, isEmpty);
    });

    test('throws when renderer returns a missing or empty file', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        final args = Map<String, Object?>.from(call.arguments as Map);
        return args['outputPath']! as String;
      });

      final pdfFile = await _pdfFile(environment.tempDir, 'empty-output.pdf');
      final uri = PdfParser().buildPageUri(pdfFile.path, 0);

      await expectLater(
        PdfPageImageService().renderPageToFile(uri),
        throwsA(isA<StateError>()),
      );
      expect(calls, hasLength(1));
    });
  });
}

Future<File> _pdfFile(Directory directory, String name) async {
  final file = File('${directory.path}/$name');
  return file.writeAsBytes(<int>[0x25, 0x50, 0x44, 0x46], flush: true);
}
