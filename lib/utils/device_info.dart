import 'dart:io';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

/// Utility class for device information
class DeviceInfo {
  static const String deviceIdKey = 'device_id';
  static String? _cachedDeviceId;

  // Injected dependencies
  static DeviceInfoPlugin? _deviceInfoPlugin;
  static SharedPreferences? _sharedPreferences;

  // Private constructor for singleton
  DeviceInfo._internal();

  // Factory constructor to return the singleton instance
  static final DeviceInfo _instance = DeviceInfo._internal();
  factory DeviceInfo() => _instance;

  /// Initialize method for dependency injection
  static Future<void> initialize({
    DeviceInfoPlugin? deviceInfoPlugin,
    SharedPreferences? sharedPreferences,
  }) async {
    _deviceInfoPlugin = deviceInfoPlugin ?? DeviceInfoPlugin();
    _sharedPreferences =
        sharedPreferences ?? await SharedPreferences.getInstance();
  }

  /// Get unique device identifier
  static Future<String> getDeviceId() async {
    // Return cached if available
    if (_cachedDeviceId != null) {
      return _cachedDeviceId!;
    }

    // A first sync may run before a device information screen is opened.
    final prefs = _sharedPreferences ?? await SharedPreferences.getInstance();
    String? deviceId = prefs.getString(deviceIdKey);

    if (deviceId == null) {
      // Generate new device ID
      const uuid = Uuid();
      deviceId = uuid.v4();
      await prefs.setString(deviceIdKey, deviceId);
    }

    _cachedDeviceId = deviceId;
    return deviceId;
  }

  /// Get device model name
  static Future<String> getDeviceModel() async {
    try {
      if (Platform.isAndroid) {
        final androidInfo = await _deviceInfoPlugin!.androidInfo;
        return '${androidInfo.manufacturer} ${androidInfo.model}';
      } else if (Platform.isIOS) {
        final iosInfo = await _deviceInfoPlugin!.iosInfo;
        return '${iosInfo.model} (${iosInfo.systemVersion})';
      } else if (Platform.isMacOS) {
        final macOsInfo = await _deviceInfoPlugin!.macOsInfo;
        return '${macOsInfo.model} (${macOsInfo.osRelease})';
      } else if (Platform.isWindows) {
        final windowsInfo = await _deviceInfoPlugin!.windowsInfo;
        return windowsInfo.computerName;
      } else if (Platform.isLinux) {
        final linuxInfo = await _deviceInfoPlugin!.linuxInfo;
        return linuxInfo.name;
      }
    } catch (e) {
      return 'Unknown Device';
    }

    return 'Unknown Device';
  }

  /// Get platform name
  static String getPlatform() {
    if (Platform.isAndroid) return 'Android';
    if (Platform.isIOS) return 'iOS';
    if (Platform.isMacOS) return 'macOS';
    if (Platform.isWindows) return 'Windows';
    if (Platform.isLinux) return 'Linux';
    return 'Unknown';
  }

  /// Get device info summary
  static Future<Map<String, String>> getDeviceInfoSummary() async {
    return {
      'deviceId': await getDeviceId(),
      'model': await getDeviceModel(),
      'platform': getPlatform(),
    };
  }

  /// Clear cached device ID (for testing)
  static void clearCache() {
    _cachedDeviceId = null;
  }
}
