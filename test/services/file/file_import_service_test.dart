import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/services/file/file_service.dart';

import '../../test_utils/test_environment.dart';

class _FakeFilePicker extends FilePicker {
  _FakeFilePicker(this.result);

  final FilePickerResult? result;
  int pickCount = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    pickCount++;
    return result;
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) {
    throw UnimplementedError();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment env;

  setUp(() async {
    env = await TestEnvironment.setup(separateApplicationSupport: true);
  });

  tearDown(() async {
    await env.tearDown();
  });

  test('系统文档选择器不依赖旧存储权限即可返回路径文件', () async {
    final file = File('${env.tempDir.path}/picked.txt');
    await file.writeAsString('第一章 测试');
    final picker = _FakeFilePicker(
      FilePickerResult(<PlatformFile>[
        PlatformFile(
          name: 'picked.txt',
          size: await file.length(),
          path: file.path,
        ),
      ]),
    );
    FilePicker.platform = picker;

    final files = await ImportService().pickLocalFiles();

    expect(picker.pickCount, 1);
    expect(files, isNotNull);
    expect(files!.single.path, file.path);
  });

  test('选择器只返回 bytes 时也会落盘为可导入文件', () async {
    final bytes = Uint8List.fromList(utf8.encode('第一章 测试'));
    FilePicker.platform = _FakeFilePicker(
      FilePickerResult(<PlatformFile>[
        PlatformFile(name: 'bytes_only.txt', size: bytes.length, bytes: bytes),
      ]),
    );

    final files = await ImportService().pickLocalFiles();

    expect(files, isNotNull);
    expect(files, hasLength(1));
    expect(await files!.single.readAsString(), '第一章 测试');
  });

  test('旧版 Documents 中的相对路径书籍仍可解析', () async {
    final legacyBook = File('${env.docsDir.path}/books/legacy.txt');
    await legacyBook.parent.create(recursive: true);
    await legacyBook.writeAsString('旧版书籍');

    final resolved = await FileService().resolveBookFile('books/legacy.txt');

    expect(resolved.path, legacyBook.path);
  });

  group('getFilesInfo batch metadata', () {
    test('partial failure returns successful infos with failed names', () async {
      final File good = File('${env.tempDir.path}/good_meta.txt');
      await good.writeAsString('hello');
      final File bad = File('${env.tempDir.path}/nonexistent/bad.txt');
      // bad file does not exist, so stat() will throw

      final result = await ImportService().getFilesInfo([good, bad]);

      expect(result.infos, hasLength(1));
      expect(result.infos.first.name, 'good_meta.txt');
      expect(result.failedNames, hasLength(1));
      expect(result.failedNames.first, 'bad.txt');
      expect(result.hasFailures, isTrue);
    });

    test('all-failure throws exception', () async {
      final File bad1 = File('${env.tempDir.path}/nonexistent1/missing1.txt');
      final File bad2 = File('${env.tempDir.path}/nonexistent2/missing2.txt');

      expect(
        () => ImportService().getFilesInfo([bad1, bad2]),
        throwsA(isA<Exception>()),
      );
    });
  });

  group('previewFileContent sanitization', () {
    test('returns safe message on error, never raw path', () async {
      final File missing = File('${env.tempDir.path}/nonexistent/missing.txt');

      final String preview = await ImportService().previewFileContent(missing);

      expect(preview, '无法预览此文件，请确认文件可访问后重试');
      expect(preview, isNot(contains(missing.path)));
    });
  });
}
