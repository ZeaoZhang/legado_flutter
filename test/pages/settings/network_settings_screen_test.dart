import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/settings/network_settings_screen.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Fake Dio that resolves all requests immediately with a configurable status code.
Dio _fakeDio({int statusCode = 200, Exception? exception}) {
  final dio = Dio();
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        if (exception != null) {
          handler.reject(
            DioException(requestOptions: options, error: exception),
          );
          return;
        }
        handler.resolve(
          Response(requestOptions: options, statusCode: statusCode, data: ''),
        );
      },
    ),
  );
  return dio;
}

/// Fake BookSourceRepository that returns a controlled list of sources.
class _FakeBookSourceRepository extends BookSourceRepository {
  final List<BookSource> sources;
  _FakeBookSourceRepository({this.sources = const []}) : super();

  @override
  Future<List<BookSource>> getEnabledBookSources({String? orderBy}) async {
    return sources;
  }
}

class _FakeWebServiceProvider extends ChangeNotifier
    implements WebServiceProvider {
  @override
  bool get isRunning => false;

  @override
  bool get isLoading => false;

  @override
  String? get error => null;

  @override
  int get port => 1122;

  @override
  List<String> get ipAddresses => const <String>['127.0.0.1'];

  @override
  String get primaryIpAddress => '127.0.0.1';

  @override
  String get fullAddress => 'http://127.0.0.1:1122';

  @override
  String? get serverAddress => fullAddress;

  @override
  Future<void> initialize() async {}

  @override
  Future<bool> startServer({int? port}) async => true;

  @override
  Future<void> stopServer() async {}

  @override
  Future<bool> toggleServer({int? port}) async => true;

  @override
  Future<void> updatePort(int newPort) async {}
}

/// Helper that wraps [NetworkSettingsScreen] with required providers.
Widget _wrapWithProviders({
  required Dio dio,
  Future<List<ConnectivityResult>> Function()? checkConnectivity,
  BookSourceRepository? repo,
}) {
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<SettingsProvider>(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(_testPrefs)),
      ),
      ChangeNotifierProvider<WebServiceProvider>(
        create: (_) => _FakeWebServiceProvider(),
      ),
    ],
    child: MaterialApp(
      home: NetworkSettingsScreen(
        dio: dio,
        checkConnectivity: checkConnectivity,
        bookSourceRepository: repo,
      ),
    ),
  );
}

Future<void> _tapAction(WidgetTester tester, String label) async {
  final action = find.text(label);
  await tester.scrollUntilVisible(
    action,
    240,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
  await tester.tap(action);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 500));
}

late SharedPreferences _testPrefs;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _testPrefs = await SharedPreferences.getInstance();
  });

  group('NetworkSettingsScreen', () {
    testWidgets('network connection test shows success result', (tester) async {
      final dio = _fakeDio(statusCode: 200);

      await tester.pumpWidget(
        _wrapWithProviders(
          dio: dio,
          checkConnectivity: () async => [ConnectivityResult.wifi],
        ),
      );
      await tester.pumpAndSettle();

      // Tap the network connection test tile.
      await _tapAction(tester, '网络连接测试');
      await tester.pump(); // Trigger tap callback.
      // Let async complete: connectivity + Dio resolve, pop loading, show result.
      await tester.pump(const Duration(milliseconds: 500));

      // Verify result dialog content.
      expect(find.text('网络测试结果'), findsOneWidget);
      expect(find.textContaining('网络状态: 已连接'), findsOneWidget);
      expect(find.textContaining('连接类型: wifi'), findsOneWidget);
      expect(find.textContaining('HTTP状态: 200'), findsOneWidget);
      expect(find.textContaining('耗时:'), findsOneWidget);
      expect(find.textContaining('ms'), findsOneWidget);

      // Dismiss the dialog.
      await tester.tap(find.text('关闭'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    });

    testWidgets('network connection test shows failure when dio throws', (
      tester,
    ) async {
      final dio = _fakeDio(
        exception: DioException(
          requestOptions: RequestOptions(path: ''),
          type: DioExceptionType.connectionTimeout,
        ),
      );

      await tester.pumpWidget(
        _wrapWithProviders(
          dio: dio,
          checkConnectivity: () async => [ConnectivityResult.wifi],
        ),
      );
      await tester.pumpAndSettle();

      await _tapAction(tester, '网络连接测试');
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('网络测试结果'), findsOneWidget);
      expect(find.textContaining('HTTP状态: 失败'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });

    testWidgets('book source test shows message when no enabled sources', (
      tester,
    ) async {
      final dio = _fakeDio();
      final repo = _FakeBookSourceRepository(sources: []);

      await tester.pumpWidget(_wrapWithProviders(dio: dio, repo: repo));
      await tester.pumpAndSettle();

      await _tapAction(tester, '书源连接测试');
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('书源连接测试结果'), findsOneWidget);
      expect(find.textContaining('无启用的书源'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });

    testWidgets('book source test shows HTTP status on success', (
      tester,
    ) async {
      final dio = _fakeDio(statusCode: 200);
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试书源',
      );
      final repo = _FakeBookSourceRepository(sources: [source]);

      await tester.pumpWidget(_wrapWithProviders(dio: dio, repo: repo));
      await tester.pumpAndSettle();

      await _tapAction(tester, '书源连接测试');
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('书源连接测试结果'), findsOneWidget);
      expect(find.textContaining('书源名称: 测试书源'), findsOneWidget);
      expect(find.textContaining('书源地址: example.com'), findsOneWidget);
      expect(find.textContaining('HTTP状态: 200'), findsOneWidget);
      expect(find.textContaining('耗时:'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });

    testWidgets('book source test handles HEAD 405 with GET fallback', (
      tester,
    ) async {
      // First call (HEAD) returns 405, second call (GET) returns 200.
      final dio = Dio();
      int callCount = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            callCount++;
            if (callCount == 1) {
              // HEAD → 405
              handler.resolve(
                Response(requestOptions: options, statusCode: 405, data: ''),
              );
            } else {
              // GET → 200
              handler.resolve(
                Response(requestOptions: options, statusCode: 200, data: ''),
              );
            }
          },
        ),
      );

      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '405书源',
      );
      final repo = _FakeBookSourceRepository(sources: [source]);

      await tester.pumpWidget(_wrapWithProviders(dio: dio, repo: repo));
      await tester.pumpAndSettle();

      await _tapAction(tester, '书源连接测试');
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('书源连接测试结果'), findsOneWidget);
      // After 405 HEAD → GET fallback → 200.
      expect(find.textContaining('HTTP状态: 200'), findsOneWidget);
      expect(callCount, 2);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });

    testWidgets('book source test shows error for non-HTTP failures', (
      tester,
    ) async {
      final dio = _fakeDio(
        exception: DioException(
          requestOptions: RequestOptions(path: ''),
          type: DioExceptionType.connectionError,
        ),
      );

      final source = BookSource(
        bookSourceUrl: 'https://unreachable.example.com',
        bookSourceName: '不可达书源',
      );
      final repo = _FakeBookSourceRepository(sources: [source]);

      await tester.pumpWidget(_wrapWithProviders(dio: dio, repo: repo));
      await tester.pumpAndSettle();

      await _tapAction(tester, '书源连接测试');
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(find.text('书源连接测试结果'), findsOneWidget);
      expect(find.textContaining('书源名称: 不可达书源'), findsOneWidget);
      expect(
        find.textContaining('书源地址: unreachable.example.com'),
        findsOneWidget,
      );
      expect(find.textContaining('HTTP状态: 错误'), findsOneWidget);

      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
    });
  });
}
