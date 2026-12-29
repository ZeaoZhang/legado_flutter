import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../test_utils/test_path_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final previous = PathProviderPlatform.instance;
  late Directory root;
  late File cover;
  late List<int> bytes;
  setUpAll(() async {
    root = await Directory.systemTemp.createTemp('legado-cover-');
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: root,
      applicationDocumentsDirectory: root,
    );
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawColor(Colors.teal, BlendMode.src);
    final picture = recorder.endRecording();
    final image = await picture.toImage(12, 16);
    bytes = (await image.toByteData(
      format: ui.ImageByteFormat.png,
    ))!.buffer.asUint8List();
    image.dispose();
    picture.dispose();
    cover = File('${root.path}/covers/album.png');
    await cover.create(recursive: true);
    await cover.writeAsBytes(bytes);
  });
  tearDownAll(() async {
    PathProviderPlatform.instance = previous;
    await root.delete(recursive: true);
  });

  test('相册、EPUB 和书库迁移的封面可用，缺失或非封面目录回退', () async {
    final service = FileService();
    expect(
      (await service.existingCoverFile(cover.uri.toString()))?.path,
      cover.path,
    );
    expect(await service.existingCoverFile('covers/missing.png'), isNull);
    expect(
      await service.existingCoverFile('covers/../covers/album.png'),
      isNull,
    );
    final other = await cover.copy('${root.path}/other.png');
    expect(await service.existingCoverFile(other.path), isNull);
    for (final name in [
      'epub_covers/sample.png',
      'books/transfer-1/cover-1.png',
    ]) {
      final file = File('${root.path}/$name');
      await file.create(recursive: true);
      await file.writeAsBytes(bytes);
      expect((await service.existingCoverFile(name))?.path, file.path);
    }
  });

  testWidgets('本地图片和内嵌封面可见，未找到图片时回退到书名', (tester) async {
    Future<void> show(String path) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: CoverImageView(coverUrl: path, width: 96, bookName: '纸船'),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 8)),
        );
        await tester.pump();
      }
      expect(tester.takeException(), isNull);
    }

    await show(cover.path);
    expect(tester.widget<Image>(find.byType(Image)).image, isA<FileImage>());
    await show('data:image/png;base64,${base64Encode(bytes)}');
    expect(tester.widget<Image>(find.byType(Image)).image, isA<MemoryImage>());
    await show('covers/missing.png');
    expect(find.text('纸船', findRichText: true), findsOneWidget);
    expect(find.byType(Image), findsNothing);
  });
}
