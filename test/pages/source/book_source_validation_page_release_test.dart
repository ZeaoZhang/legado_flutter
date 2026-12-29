import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/apis/source/book_source_validation_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/validation/book_source_validation_page.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/providers/book_source_validation_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/export/validation_report_exporter.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('两倍字号下空列表隐藏操作，横屏有结果时保留筛选和验证按钮', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final source = BookSource(
      bookSourceName: '测试书源',
      bookSourceUrl: 'https://sample.invalid/',
    );
    final sources = _StaticBookSourceProvider([]);
    final validation = _FakeValidationProvider();
    addTearDown(sources.dispose);
    addTearDown(validation.dispose);
    Future<void> open(List<BookSource> list) async {
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider<BookSourceProvider>.value(value: sources),
            ChangeNotifierProvider<BookSourceValidationProvider>.value(
              value: validation,
            ),
          ],
          child: MaterialApp(
            home: BookSourceValidationPage(
              key: ValueKey(list.length),
              sources: list,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const start = ValueKey('book-source-validation-start-button');
    await open([]);
    expect(find.text('没有要验证的书源'), findsOneWidget);
    expect(find.byKey(start), findsNothing);
    await open([source]);
    expect(find.text('准备验证 1 个书源'), findsOneWidget);
    expect(find.byKey(start).hitTestable(), findsOneWidget);
    validation.finish(source.bookSourceUrl);
    await tester.pumpAndSettle();
    expect(find.text('验证统计'), findsOneWidget);
    tester.view.physicalSize = const Size(568, 320);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('成功 (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('成功 (1)'));
    await tester.pumpAndSettle();
    expect(validation.filter, ValidationFilter.success);
    expect(find.byKey(start).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('书源校验页开始、停止、设置、更多菜单按钮均可触发', (tester) async {
    final source = BookSource(
      bookSourceUrl: 'https://validation-release.example',
      bookSourceName: '发布校验源',
      enabled: true,
      searchUrl: 'https://validation-release.example/search,{\$key}',
    );
    final sourceProvider = _StaticBookSourceProvider([source]);
    final validationProvider = _FakeValidationProvider();
    addTearDown(sourceProvider.dispose);
    addTearDown(validationProvider.dispose);

    final reportExporter = _FakeValidationReportExporter();

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<BookSourceProvider>.value(
            value: sourceProvider,
          ),
          ChangeNotifierProvider<BookSourceValidationProvider>.value(
            value: validationProvider,
          ),
        ],
        child: MaterialApp.router(
          routerConfig: GoRouter(
            initialLocation: AppRouter.sourceValidation,
            routes: [
              GoRoute(
                path: AppRouter.sourceValidation,
                builder: (context, state) => BookSourceValidationPage(
                  sources: [source],
                  reportExporter: reportExporter,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('书源验证'), findsOneWidget);
    expect(find.text('准备验证 1 个书源'), findsOneWidget);

    await tester.tap(
      find.byKey(const ValueKey('book-source-validation-settings-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('验证设置'), findsOneWidget);
    await tester.tap(find.text('保存'));
    await tester.pumpAndSettle();
    expect(validationProvider.savedConcurrency, 3);

    await tester.tap(
      find.byKey(const ValueKey('book-source-validation-more-button')),
    );
    await tester.pumpAndSettle();
    expect(find.text('重试失败项'), findsOneWidget);
    expect(find.text('清除结果'), findsOneWidget);
    expect(find.text('导出报告'), findsOneWidget);
    await tester.tap(find.text('导出报告'));
    await tester.pumpAndSettle();
    expect(find.text('验证报告'), findsOneWidget);
    await tester.tap(find.text('导出文件'));
    await tester.pump();
    expect(find.text('导出功能待实现'), findsNothing);
    expect(reportExporter.exportedReport, validationProvider.exportReport());

    await tester.tap(
      find.byKey(const ValueKey('book-source-validation-start-button')),
    );
    await tester.pump();
    expect(validationProvider.startCalls, 1);
    expect(validationProvider.startedSourceUrls, [source.bookSourceUrl]);
    expect(
      find.byKey(const ValueKey('book-source-validation-stop-button')),
      findsOneWidget,
    );

    await tester.tap(
      find.byKey(const ValueKey('book-source-validation-stop-button')),
    );
    await tester.pump();
    expect(validationProvider.cancelCalls, 1);
  });
}

class _FakeValidationReportExporter extends ValidationReportExporter {
  String? exportedReport;

  @override
  Future<bool> export(String report) async {
    exportedReport = report;
    return true;
  }
}

class _StaticBookSourceProvider extends BookSourceProvider {
  _StaticBookSourceProvider(List<BookSource> sources)
    : _sources = List<BookSource>.from(sources),
      super.forTest(
        DatabaseService.instance,
        BookSourceImportExportService(
          databaseService: DatabaseService.instance,
        ),
      );

  final List<BookSource> _sources;

  @override
  List<BookSource> get sources => List<BookSource>.unmodifiable(_sources);

  @override
  List<BookSource> getEnabledSources() {
    return _sources.where((source) => source.enabled).toList();
  }

  @override
  Future<void> loadSources() async {}
}

class _FakeValidationProvider extends BookSourceValidationProvider {
  bool _isValidating = false;
  int _totalCount = 0;
  int _concurrency = 3;
  bool _autoDisableOnFailure = false;
  int _autoDisableThreshold = 3;

  int startCalls = 0;
  int cancelCalls = 0;
  int? savedConcurrency;
  final List<String> startedSourceUrls = <String>[];

  @override
  bool get isValidating => _isValidating;

  @override
  double get progress => 0;

  @override
  int get completedCount => allResults.length;

  void finish(String url) {
    allResults.add(
      ValidationResult(
        sourceUrl: url,
        outcome: ValidationOutcome.success,
        status: '成功',
        responseTime: 4567,
      ),
    );
    notifyListeners();
  }

  @override
  int get totalCount => _totalCount;

  @override
  List<ValidationResult> get results => allResults;

  @override
  final List<ValidationResult> allResults = [];

  @override
  int get successCount => allResults.length;

  @override
  int get failedCount => 0;

  @override
  int get disabledCount => 0;

  @override
  bool get canStart => !_isValidating && _totalCount > 0;

  @override
  int get concurrency => _concurrency;

  @override
  bool get autoDisableOnFailure => _autoDisableOnFailure;

  @override
  int get autoDisableThreshold => _autoDisableThreshold;

  @override
  void initialize({
    required List<BookSource> sources,
    ValidationConfig? config,
    int? concurrency,
    bool? autoDisableOnFailure,
    int? autoDisableThreshold,
  }) {
    _totalCount = sources.length;
    if (concurrency != null) _concurrency = concurrency;
    if (autoDisableOnFailure != null) {
      _autoDisableOnFailure = autoDisableOnFailure;
    }
    if (autoDisableThreshold != null) {
      _autoDisableThreshold = autoDisableThreshold;
    }
    notifyListeners();
  }

  @override
  Future<void> startValidation(List<BookSource> sources) async {
    startCalls++;
    startedSourceUrls
      ..clear()
      ..addAll(sources.map((source) => source.bookSourceUrl));
    _isValidating = true;
    notifyListeners();
  }

  @override
  void cancelValidation() {
    cancelCalls++;
    _isValidating = false;
    notifyListeners();
  }

  @override
  void setConcurrency(int value) {
    savedConcurrency = value;
    _concurrency = value;
    notifyListeners();
  }

  @override
  void setAutoDisable({bool? enabled, int? threshold}) {
    if (enabled != null) _autoDisableOnFailure = enabled;
    if (threshold != null) _autoDisableThreshold = threshold;
    notifyListeners();
  }

  @override
  String exportReport() {
    return '# 书源验证报告\n- 总计: $_totalCount\n';
  }
}
