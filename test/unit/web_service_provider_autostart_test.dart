import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/web/web_server_config.dart';
import 'package:legado_ios/providers/web_service_provider.dart';
import 'package:legado_ios/services/web/web_server_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeWebServerService extends WebServerService {
  _FakeWebServerService() : super();

  final List<int> startedPorts = <int>[];
  bool running = false;

  @override
  bool get isRunning => running;

  @override
  int get port => startedPorts.isNotEmpty ? startedPorts.last : 1122;

  @override
  Future<bool> startServer({int port = 1122}) async {
    startedPorts.add(port);
    running = true;
    return true;
  }

  @override
  Future<void> stopServer() async {
    running = false;
  }

  @override
  Future<void> dispose() async {
    running = false;
  }
}

void main() {
  test(
    'local sessions do not advertise a LAN endpoint or enable uploads',
    () async {
      SharedPreferences.setMockInitialValues({});
      final config = WebServerConfig();
      await config.initialize();
      final provider = WebServiceProvider(
        serverService: _FakeWebServerService(),
      );
      await provider.initialize();
      await provider.startServer(port: 14201);
      expect(config.allowRemoteAccess, isFalse);
      expect(config.uploadEnabled, isFalse);
      expect(provider.fullAddress, 'http://127.0.0.1:14201');
      await provider.stopServer();
      provider.dispose();
    },
  );

  test('initialize auto-starts web service when enabled in config', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'web_service_settings':
          '{"webPort":14567,"remoteServerId":0,"keepScreenOn":false,"autoStart":true}',
    });

    final fakeService = _FakeWebServerService();
    final provider = WebServiceProvider(serverService: fakeService);

    await provider.initialize();

    expect(fakeService.startedPorts, <int>[14567]);
    expect(provider.isRunning, isTrue);
    expect(provider.port, 14567);
  });

  test('initialize does not auto-start when autoStart is disabled', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'web_service_settings':
          '{"webPort":14567,"remoteServerId":0,"keepScreenOn":false,"autoStart":false}',
    });

    final fakeService = _FakeWebServerService();
    final provider = WebServiceProvider(serverService: fakeService);

    await provider.initialize();

    expect(fakeService.startedPorts, isEmpty);
    expect(provider.isRunning, isFalse);
  });

  test('initialize uses canonical app_config over stale section key', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{
      'app_config':
          '{"webService":{"webPort":13001,"remoteServerId":0,"keepScreenOn":false,"autoStart":false}}',
      'web_service_settings':
          '{"webPort":14567,"remoteServerId":0,"keepScreenOn":false,"autoStart":true}',
    });

    final fakeService = _FakeWebServerService();
    final provider = WebServiceProvider(serverService: fakeService);

    await provider.initialize();

    expect(fakeService.startedPorts, isEmpty);
    expect(provider.isRunning, isFalse);
  });
}
