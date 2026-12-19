import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http_mock_adapter/http_mock_adapter.dart';
import 'package:legado_ios/config/store_release.dart';
import 'package:legado_ios/services/update/app_update_service.dart';
import 'package:package_info_plus/package_info_plus.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const updateUrl =
      'https://api.github.com/repos/ZeaoZhang/legado_flutter/releases/latest';

  if (isStoreRelease) {
    test('商店版忽略自定义更新源并拒绝直接下载', () async {
      final dio = Dio();
      var requests = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            requests++;
            handler.resolve(Response(requestOptions: options, statusCode: 200));
          },
        ),
      );
      addTearDown(dio.close);
      final service = AppUpdateService(dio: dio, updateCheckUrl: updateUrl);

      expect(await service.checkForUpdates(), isNull);
      expect(requests, 0);
      await expectLater(
        service.openDownloadPage('https://example.org/download.ipa'),
        throwsA(isA<AppUpdateException>()),
      );
    });
    return;
  }

  late Dio dio;
  late DioAdapter dioAdapter;
  late AppUpdateService service;

  setUp(() {
    PackageInfo.setMockInitialValues(
      appName: 'Legado Release Test',
      packageName: 'com.example.legadoIos',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );

    dio = Dio();
    dioAdapter = DioAdapter(dio: dio);
    service = AppUpdateService(dio: dio);
  });

  test('默认更新地址使用真实仓库而不是占位仓库', () async {
    dioAdapter.onGet(
      updateUrl,
      (server) => server.reply(200, {
        'tag_name': 'v1.0.0',
        'body': 'No changes',
        'html_url': 'https://github.com/ZeaoZhang/legado_flutter/releases',
        'assets': <Object>[],
      }),
    );

    expect(await service.checkForUpdates(), isNull);
  });

  test('更新检查 HTTP 错误会抛出明确异常而不是误报已是最新版本', () async {
    dioAdapter.onGet(
      updateUrl,
      (server) => server.reply(404, {'message': 'Not Found'}),
    );

    await expectLater(
      service.checkForUpdates(),
      throwsA(
        isA<AppUpdateException>().having(
          (error) => error.message,
          'message',
          '更新服务返回 HTTP 404: Not Found',
        ),
      ),
    );
  });

  test('没有新版本时返回 null', () async {
    dioAdapter.onGet(
      updateUrl,
      (server) => server.reply(200, {
        'tag_name': 'v1.0.0',
        'body': 'No changes',
        'html_url': 'https://example.com/releases/v1.0.0',
        'assets': <Object>[],
      }),
    );

    expect(await service.checkForUpdates(), isNull);
  });

  test('非商店版发现新版本时保留 GitHub 发布下载入口', () async {
    const releaseUrl =
        'https://github.com/ZeaoZhang/legado_flutter/releases/tag/v2.0.0';
    dioAdapter.onGet(
      updateUrl,
      (server) => server.reply(200, {
        'tag_name': 'v2.0.0',
        'body': 'New release',
        'html_url': releaseUrl,
        'assets': <Object>[],
      }),
    );
    final result = await service.checkForUpdates();
    expect(result?.hasUpdate, isTrue);
    expect(result?.downloadUrl, releaseUrl);
  });
}
