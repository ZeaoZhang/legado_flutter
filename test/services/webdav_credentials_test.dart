import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/sync/sync_run_gate.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/models/webdav_config.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _RejectPassword extends InMemorySharedPreferencesStore {
  _RejectPassword() : super.empty();
  bool reject = false;
  @override
  Future<bool> remove(String key) async =>
      reject && key.endsWith('webdav_password') ? false : super.remove(key);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      reject && key.endsWith('webdav_password')
      ? false
      : super.setValue(valueType, key, value);
}

class _Connected extends WebDavService {
  _Connected() : super.testing(ping: (_) async {});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('legado/webdav_keychain');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const legacy = {
    'webdav_url': 'https://example.invalid',
    'webdav_username': 'reader',
    'webdav_password': 'synthetic',
  };
  String? saved;
  String? alternate;
  bool rejectReadback = false;
  bool fail = false;
  setUp(() {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    SharedPreferences.setMockInitialValues(legacy);
    saved = alternate = null;
    rejectReadback = false;
    fail = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'writeAlternate':
          if (fail) throw PlatformException(code: 'locked');
          alternate = call.arguments as String;
          return null;
        case 'readAlternate':
          if (rejectReadback) throw PlatformException(code: 'locked');
          return alternate;
        case 'deleteAlternate':
          alternate = null;
          return null;
        case 'write':
          if (fail) throw PlatformException(code: 'locked');
          saved = call.arguments as String;
          return null;
        case 'read':
          if (rejectReadback) throw PlatformException(code: 'locked');
          return saved;
        case 'delete':
          if (fail) throw PlatformException(code: 'locked');
          saved = null;
          return null;
        default:
          throw MissingPluginException();
      }
    });
  });
  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    messenger.setMockMethodCallHandler(channel, null);
  });
  test(
    'rejects a malformed host and embedded credentials before connecting',
    () async {
      final service = _Connected();
      await service.init();
      for (final address in [
        'httpx://example.invalid',
        'https://a:b@example.invalid',
        'http:abc',
      ]) {
        await expectLater(
          service.configure(
            WebDavConfig(url: address, username: 'a', password: 'b'),
          ),
          throwsException,
        );
      }
      expect(service.config?.username, 'reader');
    },
  );

  test(
    'migrates legacy login, reopens from keychain, clears on logout',
    () async {
      final service = _Connected();
      await service.init();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('webdav_password'), isFalse);
      final reopened = _Connected();
      await reopened.init();
      expect(reopened.config?.password, 'synthetic');
      await reopened.clearConfiguration();
      expect(saved, isNull);
      expect(reopened.isConfigured, isFalse);
    },
  );
  test(
    'failed migration retains legacy data and never overwrites saved credentials when probing',
    () async {
      fail = true;
      final service = _Connected();
      await service.init();
      expect(
        (await SharedPreferences.getInstance()).getString('webdav_password'),
        'synthetic',
      );
      fail = false;
      final retry = _Connected();
      await retry.init();
      final original = saved;
      expect(original, isNotNull);
      await retry.configure(
        const WebDavConfig(
          url: 'https://other.invalid',
          username: 'other',
          password: 'test-only',
        ),
        save: false,
      );
      expect(saved, original);
    },
  );
  test(
    'failed replacement does not silently switch the active account',
    () async {
      final service = _Connected();
      await service.init();
      fail = true;
      await expectLater(
        service.configure(
          const WebDavConfig(
            url: 'https://other.invalid',
            username: 'new',
            password: 'new',
          ),
        ),
        throwsException,
      );
      expect(service.config?.username, 'reader');
      expect(
        (await SharedPreferences.getInstance()).containsKey('webdav_password'),
        isFalse,
      );
    },
  );

  test(
    'failed readback of replacement retains last committed account across restart',
    () async {
      final service = _Connected();
      await service.init();
      rejectReadback = true;
      await expectLater(
        service.configure(service.config!.copyWith(username: 'candidate')),
        throwsException,
      );
      rejectReadback = false;
      final restarted = _Connected();
      await restarted.init();
      expect(restarted.config?.username, 'reader');
      await restarted.configure(
        restarted.config!.copyWith(username: 'verified'),
      );
      final next = _Connected();
      await next.init();
      expect(next.config?.username, 'verified');
      await next.clearConfiguration();
      expect(alternate, isNull);
      expect(saved, isNull);
    },
  );

  test('a running transfer blocks replacing or clearing its account', () async {
    final service = _Connected();
    await service.init();
    final original = saved;
    expect(SyncRunGate.tryAcquire(), isTrue);
    try {
      await expectLater(
        service.configure(service.config!.copyWith(username: 'other')),
        throwsException,
      );
      await expectLater(service.clearConfiguration(), throwsException);
      expect(service.config?.username, 'reader');
      expect(saved, original);
    } finally {
      SyncRunGate.release();
    }
    await service.configure(service.config!.copyWith(username: 'other'));
    expect(service.config?.username, 'other');
  });

  test('非钥匙串存储写入失败保留原 WebDAV 账号，冷启动也不混用两组配置', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final store = _RejectPassword();
    SharedPreferencesStorePlatform.instance = store;
    final service = _Connected();
    const first = WebDavConfig(
      url: 'https://first.invalid',
      username: 'reader',
      password: 'sample',
    );
    await service.configure(first);
    store.reject = true;
    await expectLater(
      service.configure(
        const WebDavConfig(
          url: 'https://second.invalid',
          username: 'other',
          password: 'new',
        ),
      ),
      throwsException,
    );
    expect(service.config?.url, first.url);
    SharedPreferences.resetStatic();
    final reopened = _Connected();
    await reopened.init();
    expect(reopened.config?.toJson(), first.toJson());
  });

  test('钥匙串拒绝清除时恢复已保存的账号标记', () async {
    final service = _Connected();
    await service.init();
    fail = true;
    await expectLater(service.clearConfiguration(), throwsException);
    expect(service.isConfigured, isTrue);
    fail = false;
    SharedPreferences.resetStatic();
    final reopened = _Connected();
    await reopened.init();
    expect(reopened.config?.username, 'reader');
  });

  test('非钥匙串存储清除失败不会误报成功或留下部分登录信息', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final store = _RejectPassword();
    SharedPreferencesStorePlatform.instance = store;
    final service = _Connected();
    const original = WebDavConfig(
      url: 'https://first.invalid',
      username: 'reader',
      password: 'sample',
    );
    await service.configure(original);
    store.reject = true;
    await expectLater(service.clearConfiguration(), throwsException);
    expect(service.config?.toJson(), original.toJson());
    SharedPreferences.resetStatic();
    final reopened = _Connected();
    await reopened.init();
    expect(reopened.config?.toJson(), original.toJson());
    store.reject = false;
    await reopened.clearConfiguration();
    expect(reopened.config, isNull);
    expect(reopened.hasSavedAccount, isFalse);
  });

  test('connection validation cannot expose the candidate account', () async {
    late WebDavService service;
    final seen = <String?>[];
    service = WebDavService.testing(
      ping: (_) async {
        seen.add(service.config?.username);
      },
    );
    await service.init();
    await service.configure(service.config!.copyWith(username: 'other'));
    expect(seen, [null, 'reader']);
    expect(service.config?.username, 'other');
  });
}
