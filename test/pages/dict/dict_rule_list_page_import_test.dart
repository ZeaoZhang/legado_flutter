import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/dict/dict_rule_list_page.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:provider/provider.dart';

/// Fake DictProvider that intercepts importDictRules without database access.
class FakeDictProvider extends DictProvider {
  List<Map<String, dynamic>>? lastImported;
  int importCallCount = 0;

  @override
  Future<void> loadDictRules() async {
    // No-op: avoid database dependency.
  }

  @override
  Future<void> importDictRules(List<Map<String, dynamic>> jsonList) async {
    lastImported = List<Map<String, dynamic>>.from(jsonList);
    importCallCount++;
  }
}

/// Mock FilePicker platform that returns pre-configured results.
class MockFilePicker extends FilePicker {
  FilePickerResult? Function()? onPickFiles;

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
    return onPickFiles?.call();
  }

  @override
  Future<String?> getDirectoryPath({
    String? dialogTitle,
    bool lockParentWindow = false,
    String? initialDirectory,
  }) async {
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
  }) async {
    throw UnimplementedError();
  }
}

/// Build a FilePickerResult from JSON content and filename.
FilePickerResult _buildPickResult(String content, String fileName) {
  return FilePickerResult([
    PlatformFile(
      name: fileName,
      bytes: Uint8List.fromList(utf8.encode(content)),
      size: content.length,
    ),
  ]);
}

/// Test JSON content for a single dict rule.
const String _singleRuleJson =
    '{"name":"test_rule","url_rule":"https://example.com/\${key}"}';
const String _multiRuleJson = '['
    '{"name":"rule1","url_rule":"https://a.com/\${key}"},'
    '{"name":"rule2","url_rule":"https://b.com/\${key}"}'
    ']';

const String _invalidJson = 'not valid json';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeDictProvider provider;
  late MockFilePicker mockFilePicker;

  /// Wrap page with provider and router-aware shell.
  Widget buildTestWidget() {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true),
      home: ChangeNotifierProvider<DictProvider>.value(
        value: provider,
        child: const DictRuleListPage(),
      ),
    );
  }

  group('DictRuleListPage import', () {
    setUp(() {
      provider = FakeDictProvider();
      mockFilePicker = MockFilePicker();
      FilePicker.platform = mockFilePicker;
    });

    testWidgets('imports single dict rule from JSON file', (tester) async {
      mockFilePicker.onPickFiles =
          () => _buildPickResult(_singleRuleJson, 'single.json');

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      // Open popup menu.
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      // Tap "导入词典规则" in popup menu.
      await tester.tap(find.text('导入词典规则'));
      await tester.pumpAndSettle();

      // Verify dialog is showing.
      expect(find.text('支持导入JSON格式的词典规则文件'), findsOneWidget);
      expect(find.text('取消'), findsOneWidget);
      expect(find.text('选择文件'), findsOneWidget);

      // Tap "选择文件" to trigger FilePicker.
      await tester.tap(find.text('选择文件'));
      await tester.pumpAndSettle();

      // Verify provider was called.
      expect(provider.importCallCount, 1);
      expect(provider.lastImported, isNotNull);
      expect(provider.lastImported!.length, 1);
      final imported = provider.lastImported!.first;
      expect(imported['name'], 'test_rule');
      expect(imported['url_rule'], 'https://example.com/\${key}');

      // Verify snackbar shows success message.
      expect(find.text('已导入 1 条词典规则'), findsOneWidget);
    });

    testWidgets('imports multiple dict rules from JSON array', (tester) async {
      mockFilePicker.onPickFiles =
          () => _buildPickResult(_multiRuleJson, 'multi.json');

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('导入词典规则'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('选择文件'));
      await tester.pumpAndSettle();

      expect(provider.importCallCount, 1);
      expect(provider.lastImported!.length, 2);
      expect(provider.lastImported![0]['name'], 'rule1');
      expect(provider.lastImported![1]['name'], 'rule2');

      expect(find.text('已导入 2 条词典规则'), findsOneWidget);
    });

    testWidgets('cancel dialog does not trigger import', (tester) async {
      mockFilePicker.onPickFiles =
          () => _buildPickResult(_singleRuleJson, 'unused.json');

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('导入词典规则'));
      await tester.pumpAndSettle();

      // Tap "取消" instead of "选择文件".
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();

      // No import should happen.
      expect(provider.importCallCount, 0);
    });

    testWidgets('invalid JSON shows error snackbar', (tester) async {
      mockFilePicker.onPickFiles =
          () => _buildPickResult(_invalidJson, 'invalid.json');

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('导入词典规则'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('选择文件'));
      await tester.pumpAndSettle();

      expect(provider.importCallCount, 0);
      expect(find.text('导入失败: 文件格式错误'), findsOneWidget);
    });

    testWidgets('FilePicker cancel returns no snackbar', (tester) async {
      // FilePicker returns null (user cancelled).
      mockFilePicker.onPickFiles = () => null;

      await tester.pumpWidget(buildTestWidget());
      await tester.pumpAndSettle();

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();

      await tester.tap(find.text('导入词典规则'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('选择文件'));
      await tester.pumpAndSettle();

      // No import, no snackbar.
      expect(provider.importCallCount, 0);
    });
  });
}
