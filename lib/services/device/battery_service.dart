import 'package:legado_ios/utils/logger.dart';
import 'dart:async';
import 'package:battery_plus/battery_plus.dart';

/// Service to monitor battery status and level.
class BatteryService {
  static final BatteryService _instance = BatteryService._internal();
  factory BatteryService() => _instance;
  BatteryService._internal() {
    _batteryStateSubscription = _battery.onBatteryStateChanged.listen(
      _updateBatteryState,
    );
  }

  final Battery _battery = Battery();
  StreamSubscription<BatteryState>? _batteryStateSubscription;
  Timer? _batteryLevelTimer;

  BatteryState _batteryState = BatteryState.unknown;
  int _batteryLevel = 100; // Default to 100%

  final _stateController = StreamController<BatteryState>.broadcast();
  Stream<BatteryState> get onBatteryStateChanged => _stateController.stream;

  final _levelController = StreamController<int>.broadcast();
  Stream<int> get onBatteryLevelChanged => _levelController.stream;

  /// Initializes the service and gets the initial battery status and level.
  Future<void> initialize() async {
    _batteryState = await _battery.batteryState;
    _batteryLevel = await _battery.batteryLevel;
    _stateController.add(_batteryState);
    _levelController.add(_batteryLevel);
    AppLogger.instance.debug(
      '[BatteryService] Initial state: $_batteryState, level: $_batteryLevel%',
    );

    _batteryLevelTimer?.cancel();
    _batteryLevelTimer = Timer.periodic(const Duration(minutes: 1), (_) async {
      try {
        final level = await _battery.batteryLevel;
        _updateBatteryLevel(level);
      } catch (e) {
        AppLogger.instance.debug(
          '[BatteryService] Failed to refresh battery level: $e',
        );
      }
    });
  }

  /// Updates the battery state and notifies listeners.
  void _updateBatteryState(BatteryState state) {
    if (_batteryState != state) {
      _batteryState = state;
      _stateController.add(_batteryState);
      AppLogger.instance.debug(
        '[BatteryService] Battery state changed to: $_batteryState',
      );
    }
  }

  /// Updates the battery level and notifies listeners.
  void _updateBatteryLevel(int level) {
    if (_batteryLevel != level) {
      _batteryLevel = level;
      _levelController.add(_batteryLevel);
      AppLogger.instance.debug(
        '[BatteryService] Battery level changed to: $_batteryLevel%',
      );
    }
  }

  /// Checks if the device is currently charging.
  bool get isCharging => _batteryState == BatteryState.charging;

  /// Checks if the battery level is below a certain threshold.
  bool isBatteryLow(int threshold) => _batteryLevel <= threshold;

  /// Disposes the stream subscriptions.
  void dispose() {
    _batteryStateSubscription?.cancel();
    _batteryLevelTimer?.cancel();
    _stateController.close();
    _levelController.close();
    AppLogger.instance.debug('[BatteryService] Disposed');
  }
}
