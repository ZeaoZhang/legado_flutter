import 'dart:io';

import 'package:legado_ios/services/export/validation_report_writer.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakePathProvider extends PathProviderPlatform {
  _FakePathProvider(this._dir);
  final String _dir;
  @override
  Future<String?> getApplicationDocumentsPath() async => _dir;
}

void main() {
  test('writeValidationReportFile creates .md in validation_reports', () async {
    final tmp = Directory.systemTemp.createTempSync('vtest_');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final old = PathProviderPlatform.instance;
    PathProviderPlatform.instance = _FakePathProvider(tmp.path);
    addTearDown(() => PathProviderPlatform.instance = old);

    final file = await writeValidationReportFile('# 测试报告');
    expect(await file.exists(), isTrue);
    expect(file.path, contains('validation_reports'));
    expect(file.path, endsWith('.md'));
    expect(await file.readAsString(), '# 测试报告');
  });
}
