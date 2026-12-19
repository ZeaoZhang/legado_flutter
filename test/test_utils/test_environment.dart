import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'test_path_provider.dart';

class TestEnvironment {
  final Directory tempDir;
  final Directory docsDir;
  final Directory supportDir;

  TestEnvironment._(this.tempDir, this.docsDir, this.supportDir);

  static Future<TestEnvironment> setup({
    Map<String, Object> sharedPrefs = const <String, Object>{},
    bool separateApplicationSupport = false,
  }) async {
    SharedPreferences.setMockInitialValues(sharedPrefs);
    final Directory tempDir = await Directory.systemTemp.createTemp(
      'legado_temp_',
    );
    final Directory docsDir = await Directory.systemTemp.createTemp(
      'legado_docs_',
    );
    final Directory supportDir = separateApplicationSupport
        ? await Directory.systemTemp.createTemp('legado_support_')
        : docsDir;
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: tempDir,
      applicationDocumentsDirectory: docsDir,
      applicationSupportDirectory: supportDir,
    );
    return TestEnvironment._(tempDir, docsDir, supportDir);
  }

  Future<void> tearDown() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
    if (await docsDir.exists()) {
      await docsDir.delete(recursive: true);
    }
    if (supportDir.path != docsDir.path && await supportDir.exists()) {
      await supportDir.delete(recursive: true);
    }
  }
}
