import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/purchase/pro_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('legado/store');
  const store = ProStore();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('only a well-formed owned response unlocks Pro', () async {
    Object? response;
    messenger.setMockMethodCallHandler(channel, (_) async => response);
    for (final state in [
      'available',
      'unavailable',
      'pending',
      'cancelled',
      'revoked',
      'unknown',
    ]) {
      response = {'state': state, 'price': '¥18'};
      expect((await store.status()).isOwned, isFalse, reason: state);
    }
    response = {'state': 'owned', 'price': 18};
    expect((await store.status()).isOwned, isFalse);
    response = {'state': 'owned', 'price': null};
    expect((await store.status()).isOwned, isTrue);
    response = {'state': 'revoked'};
    expect((await store.status()).state, ProStoreState.revoked);
  });

  test('cancelled purchase and failed restore cannot unlock Pro', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.arguments, isNull);
      if (call.method == 'purchase') return {'state': 'cancelled'};
      if (call.method == 'restore') throw PlatformException(code: 'offline');
      return {'state': 'owned'};
    });
    expect((await store.status()).isOwned, isTrue);
    expect((await store.purchase()).state, ProStoreState.cancelled);
    expect((await store.restore()).state, ProStoreState.unavailable);
    messenger.setMockMethodCallHandler(channel, null);
    expect((await store.status()).state, ProStoreState.unavailable);
  });
}
