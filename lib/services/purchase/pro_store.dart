import 'dart:async';

import 'package:flutter/services.dart';

enum ProStoreState {
  owned,
  available,
  unavailable,
  unsupported,
  busy,
  pending,
  cancelled,
  revoked,
}

class ProStoreStatus {
  const ProStoreStatus(this.state, {this.price});

  final ProStoreState state;
  final String? price;

  bool get isOwned => state == ProStoreState.owned;
}

/// Native StoreKit verification is the sole source of entitlement. No state
/// or price is cached here, including after a failed or cancelled request.
class ProStore {
  const ProStore();

  static const _channel = MethodChannel('legado/store');
  static const _unavailable = ProStoreStatus(ProStoreState.unavailable);

  Future<ProStoreStatus> status() => _invoke('status');
  Future<ProStoreStatus> purchase() => _invoke('purchase');
  Future<ProStoreStatus> restore() => _invoke('restore');

  static final _entitlementChanges = StreamController<void>.broadcast(
    onListen: () => _channel.setMethodCallHandler(_handleStoreEvent),
    onCancel: () => _channel.setMethodCallHandler(null),
  );

  /// Invalidates an entitlement snapshot; the notification itself grants nothing.
  Stream<void> get entitlementChanges => _entitlementChanges.stream;

  static Future<void> _handleStoreEvent(MethodCall call) async {
    if (call.method != 'entitlementsChanged') throw MissingPluginException();
    _entitlementChanges.add(null);
  }

  Future<ProStoreStatus> _invoke(String method) async {
    try {
      final request = _channel.invokeMethod<Object?>(method);
      // Do not time out the StoreKit purchase sheet: its transaction could
      // still be in progress and timing out would allow a second purchase tap.
      final result = await (method == 'status'
          ? request.timeout(const Duration(seconds: 15))
          : request);
      if (result is! Map) return _unavailable;
      final price = result['price'];
      if (price != null && price is! String) return _unavailable;
      for (final state in ProStoreState.values) {
        if (result['state'] == state.name) {
          final displayPrice = (price as String?)?.trim();
          return ProStoreStatus(
            state,
            price: displayPrice == '' ? null : displayPrice,
          );
        }
      }
    } on PlatformException {
      return _unavailable;
    } on MissingPluginException {
      return _unavailable;
    } on TimeoutException {
      return _unavailable;
    }
    return _unavailable;
  }
}
