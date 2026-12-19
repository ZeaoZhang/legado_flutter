import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/export/validation_report_exporter.dart';

void main() {
  late Directory temporaryDirectory;

  setUp(() async {
    temporaryDirectory = await Directory.systemTemp.createTemp(
      'validation_report_exporter_test_',
    );
  });

  tearDown(() async {
    if (await temporaryDirectory.exists()) {
      await temporaryDirectory.delete(recursive: true);
    }
  });

  test('分享期间文件存在且完成后清理临时目录', () async {
    const report = '# 书源验证报告\n- 总计: 1\n';
    String? sharedPath;
    String? sharedContent;
    String? sharedText;
    String? sharedSubject;
    final exporter = ValidationReportExporter(
      getTemporaryDirectoryOverride: () async => temporaryDirectory,
      shareFileOverride: (path, {text, subject}) async {
        sharedPath = path;
        sharedText = text;
        sharedSubject = subject;
        final file = File(path);
        expect(await file.exists(), isTrue);
        sharedContent = await file.readAsString();
      },
    );

    await exporter.export(report);

    expect(sharedPath, isNotNull);
    expect(sharedPath, endsWith('.md'));
    expect(sharedContent, report);
    expect(sharedText, '书源验证报告');
    expect(sharedSubject, 'Legado 书源验证报告');
    expect(await File(sharedPath!).exists(), isFalse);
  });

  test('分享抛错后仍清理临时目录并保留原异常', () async {
    final exporter = ValidationReportExporter(
      getTemporaryDirectoryOverride: () async => temporaryDirectory,
      shareFileOverride: (path, {text, subject}) async {
        expect(await File(path).exists(), isTrue);
        throw StateError('share failed');
      },
    );

    await expectLater(exporter.export('report'), throwsA(isA<StateError>()));
    expect(await temporaryDirectory.list().toList(), isEmpty);
  });
}
