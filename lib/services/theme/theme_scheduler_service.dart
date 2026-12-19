import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Theme scheduling mode
enum ThemeScheduleMode {
  manual, // Manual switching
  system, // Follow system brightness
  timeSchedule, // Scheduled by time
  sunset, // Follow sunrise/sunset (requires location)
}

/// Theme schedule configuration
class ThemeScheduleConfig {
  final ThemeScheduleMode mode;
  final TimeOfDay? lightModeStartTime;
  final TimeOfDay? darkModeStartTime;
  final bool enableAutoSwitch;
  final double? latitude; // 纬度，用于日出日落计算
  final double? longitude; // 经度，用于日出日落计算

  const ThemeScheduleConfig({
    this.mode = ThemeScheduleMode.manual,
    this.lightModeStartTime,
    this.darkModeStartTime,
    this.enableAutoSwitch = false,
    this.latitude,
    this.longitude,
  });

  ThemeScheduleConfig copyWith({
    ThemeScheduleMode? mode,
    TimeOfDay? lightModeStartTime,
    TimeOfDay? darkModeStartTime,
    bool? enableAutoSwitch,
    double? latitude,
    double? longitude,
  }) {
    return ThemeScheduleConfig(
      mode: mode ?? this.mode,
      lightModeStartTime: lightModeStartTime ?? this.lightModeStartTime,
      darkModeStartTime: darkModeStartTime ?? this.darkModeStartTime,
      enableAutoSwitch: enableAutoSwitch ?? this.enableAutoSwitch,
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'mode': mode.index,
      'lightModeStartTime': lightModeStartTime != null
          ? {
              'hour': lightModeStartTime!.hour,
              'minute': lightModeStartTime!.minute,
            }
          : null,
      'darkModeStartTime': darkModeStartTime != null
          ? {
              'hour': darkModeStartTime!.hour,
              'minute': darkModeStartTime!.minute,
            }
          : null,
      'enableAutoSwitch': enableAutoSwitch,
      'latitude': latitude,
      'longitude': longitude,
    };
  }

  factory ThemeScheduleConfig.fromJson(Map<String, dynamic> json) {
    return ThemeScheduleConfig(
      mode: ThemeScheduleMode.values[json['mode'] as int? ?? 0],
      lightModeStartTime: json['lightModeStartTime'] != null
          ? TimeOfDay(
              hour: json['lightModeStartTime']['hour'] as int,
              minute: json['lightModeStartTime']['minute'] as int,
            )
          : null,
      darkModeStartTime: json['darkModeStartTime'] != null
          ? TimeOfDay(
              hour: json['darkModeStartTime']['hour'] as int,
              minute: json['darkModeStartTime']['minute'] as int,
            )
          : null,
      enableAutoSwitch: json['enableAutoSwitch'] as bool? ?? false,
      latitude: json['latitude'] as double?,
      longitude: json['longitude'] as double?,
    );
  }

  /// Get default configuration
  static ThemeScheduleConfig get defaultConfig => const ThemeScheduleConfig(
    mode: ThemeScheduleMode.manual,
    lightModeStartTime: TimeOfDay(hour: 7, minute: 0),
    darkModeStartTime: TimeOfDay(hour: 19, minute: 0),
    enableAutoSwitch: false,
  );
}

/// Service for managing theme scheduling and automatic dark mode
class ThemeSchedulerService extends ChangeNotifier {
  static const String _prefsKey = 'theme_schedule_config';

  ThemeScheduleConfig _config = ThemeScheduleConfig.defaultConfig;
  Timer? _checkTimer;
  bool _isInitialized = false;
  // 日出日落缓存
  DateTime? _cachedDate;
  TimeOfDay? _cachedSunrise;
  TimeOfDay? _cachedSunset;

  ThemeScheduleConfig get config => _config;
  bool get isInitialized => _isInitialized;

  /// Callback for when dark mode should be enabled
  Function(bool)? onDarkModeChanged;

  /// Initialize the scheduler service
  Future<void> initialize() async {
    if (_isInitialized) return;

    await _loadConfig();
    _startScheduleCheck();
    _isInitialized = true;
    notifyListeners();
  }

  /// Dispose resources
  @override
  void dispose() {
    _checkTimer?.cancel();
    super.dispose();
  }

  /// Load configuration from storage
  Future<void> _loadConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configJson = prefs.getString(_prefsKey);

      if (configJson != null) {
        final json = jsonDecode(configJson) as Map<String, dynamic>;
        _config = ThemeScheduleConfig.fromJson(json);
      }
    } catch (e) {
      AppLogger.instance.debug('Failed to load theme schedule config: $e');
      _config = ThemeScheduleConfig.defaultConfig;
    }
  }

  /// Save configuration to storage
  Future<void> _saveConfig() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final configJson = jsonEncode(_config.toJson());
      await prefs.setString(_prefsKey, configJson);
    } catch (e) {
      AppLogger.instance.debug('Failed to save theme schedule config: $e');
    }
  }

  /// Update schedule configuration
  Future<void> updateConfig(ThemeScheduleConfig newConfig) async {
    _config = newConfig;
    _cachedDate = null;
    _cachedSunrise = null;
    _cachedSunset = null;
    await _saveConfig();

    // Restart schedule check with new config
    _checkTimer?.cancel();
    if (_config.enableAutoSwitch) {
      _startScheduleCheck();
      // Immediately check if we need to switch
      _checkAndSwitchTheme();
    }

    notifyListeners();
  }

  /// Start periodic schedule check
  void _startScheduleCheck() {
    if (!_config.enableAutoSwitch) return;

    // Check every minute
    _checkTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      _checkAndSwitchTheme();
    });

    // Also check immediately
    _checkAndSwitchTheme();
  }

  /// Check current time and switch theme if needed
  void _checkAndSwitchTheme() {
    if (!_config.enableAutoSwitch) return;

    final shouldBeDark = shouldUseDarkMode();
    onDarkModeChanged?.call(shouldBeDark);
  }

  /// Determine if dark mode should be active now
  bool shouldUseDarkMode() {
    switch (_config.mode) {
      case ThemeScheduleMode.manual:
        return false; // Let user decide

      case ThemeScheduleMode.system:
        // This should be checked against system brightness
        // For now, return false - will be handled by system
        return false;

      case ThemeScheduleMode.timeSchedule:
        return _shouldUseDarkModeByTime();

      case ThemeScheduleMode.sunset:
        return _shouldUseDarkModeBySunset();
    }
  }

  /// Check if dark mode should be active based on time schedule
  bool _shouldUseDarkModeByTime() {
    if (_config.lightModeStartTime == null ||
        _config.darkModeStartTime == null) {
      return false;
    }

    final now = TimeOfDay.now();
    final lightStart = _config.lightModeStartTime!;
    final darkStart = _config.darkModeStartTime!;

    final nowMinutes = now.hour * 60 + now.minute;
    final lightMinutes = lightStart.hour * 60 + lightStart.minute;
    final darkMinutes = darkStart.hour * 60 + darkStart.minute;

    if (lightMinutes < darkMinutes) {
      // Normal case: light mode is earlier in the day
      // Dark mode: before lightStart or after darkStart
      return nowMinutes < lightMinutes || nowMinutes >= darkMinutes;
    } else {
      // Wrapped case: dark mode is earlier in the day
      // Dark mode: after darkStart and before lightStart
      return nowMinutes >= darkMinutes && nowMinutes < lightMinutes;
    }
  }

  /// 判断是否需要根据日出日落进入深色模式
  bool _shouldUseDarkModeBySunset() {
    final sunTimes = _getSunriseSunset();
    if (sunTimes == null) {
      return _shouldUseDarkModeByTime();
    }

    final now = TimeOfDay.now();
    final sunrise = sunTimes.$1;
    final sunset = sunTimes.$2;

    final nowMinutes = now.hour * 60 + now.minute;
    final sunriseMinutes = sunrise.hour * 60 + sunrise.minute;
    final sunsetMinutes = sunset.hour * 60 + sunset.minute;

    // 日出后到日落前使用浅色，其余时间使用深色
    return nowMinutes < sunriseMinutes || nowMinutes >= sunsetMinutes;
  }

  /// 计算今日的日出日落时间，带缓存
  (TimeOfDay, TimeOfDay)? _getSunriseSunset() {
    final today = DateTime.now();

    if (_cachedDate != null &&
        _cachedSunrise != null &&
        _cachedSunset != null &&
        _cachedDate!.year == today.year &&
        _cachedDate!.month == today.month &&
        _cachedDate!.day == today.day) {
      return (_cachedSunrise!, _cachedSunset!);
    }

    final latitude = _config.latitude ?? 39.9;
    final longitude = _config.longitude ?? 116.4;

    try {
      final times = _calculateSunriseSunset(today, latitude, longitude);
      _cachedDate = today;
      _cachedSunrise = times.$1;
      _cachedSunset = times.$2;
      return times;
    } catch (e) {
      AppLogger.instance.debug('计算日出日落时间失败: $e');
      return null;
    }
  }

  /// 简化的日出日落计算
  (TimeOfDay, TimeOfDay) _calculateSunriseSunset(
    DateTime date,
    double latitude,
    double longitude,
  ) {
    final dayOfYear = date.difference(DateTime(date.year, 1, 1)).inDays + 1;

    final declination = -23.45 * math.cos(2 * math.pi * (dayOfYear + 10) / 365);
    final declinationRad = declination * math.pi / 180;

    final latRad = latitude * math.pi / 180;
    final cosHourAngle = -math.tan(latRad) * math.tan(declinationRad);

    if (cosHourAngle < -1 || cosHourAngle > 1) {
      return (
        const TimeOfDay(hour: 6, minute: 0),
        const TimeOfDay(hour: 18, minute: 0),
      );
    }

    final hourAngle = math.acos(cosHourAngle) * 180 / math.pi;

    final B = 2 * math.pi * (dayOfYear - 81) / 365;
    final equationOfTime =
        9.87 * math.sin(2 * B) - 7.53 * math.cos(B) - 1.5 * math.sin(B);

    const timeZoneOffset = 8;
    final longitudeCorrection = (longitude - timeZoneOffset * 15) * 4;

    final solarNoon = 12 * 60 - longitudeCorrection - equationOfTime;

    final sunriseMinutes = solarNoon - hourAngle * 4;
    final sunsetMinutes = solarNoon + hourAngle * 4;

    int clampHour(double totalMinutes) {
      final hour = (totalMinutes / 60).floor();
      if (hour < 0) return 0;
      if (hour > 23) return 23;
      return hour;
    }

    int clampMinute(double totalMinutes) {
      final minute = (totalMinutes % 60).round();
      if (minute < 0) return 0;
      if (minute > 59) return 59;
      return minute;
    }

    return (
      TimeOfDay(
        hour: clampHour(sunriseMinutes),
        minute: clampMinute(sunriseMinutes),
      ),
      TimeOfDay(
        hour: clampHour(sunsetMinutes),
        minute: clampMinute(sunsetMinutes),
      ),
    );
  }

  /// Set schedule mode
  Future<void> setScheduleMode(ThemeScheduleMode mode) async {
    await updateConfig(_config.copyWith(mode: mode));
  }

  /// Set time schedule
  Future<void> setTimeSchedule({
    TimeOfDay? lightModeStartTime,
    TimeOfDay? darkModeStartTime,
  }) async {
    await updateConfig(
      _config.copyWith(
        lightModeStartTime: lightModeStartTime ?? _config.lightModeStartTime,
        darkModeStartTime: darkModeStartTime ?? _config.darkModeStartTime,
      ),
    );
  }

  /// Enable or disable auto switch
  Future<void> setAutoSwitch(bool enabled) async {
    await updateConfig(_config.copyWith(enableAutoSwitch: enabled));
  }

  /// Get next schedule change time
  DateTime? getNextChangeTime() {
    if (_config.mode != ThemeScheduleMode.timeSchedule) return null;
    if (_config.lightModeStartTime == null ||
        _config.darkModeStartTime == null) {
      return null;
    }

    final now = DateTime.now();
    final lightStart = _config.lightModeStartTime!;
    final darkStart = _config.darkModeStartTime!;

    final todayLight = DateTime(
      now.year,
      now.month,
      now.day,
      lightStart.hour,
      lightStart.minute,
    );

    final todayDark = DateTime(
      now.year,
      now.month,
      now.day,
      darkStart.hour,
      darkStart.minute,
    );

    final tomorrowLight = todayLight.add(const Duration(days: 1));
    final tomorrowDark = todayDark.add(const Duration(days: 1));

    // Find the next change time
    final List<DateTime> changeTimes = [
      todayLight,
      todayDark,
      tomorrowLight,
      tomorrowDark,
    ];

    changeTimes.sort();

    for (final time in changeTimes) {
      if (time.isAfter(now)) {
        return time;
      }
    }

    return null;
  }

  /// Get time until next change
  Duration? getTimeUntilNextChange() {
    final nextChange = getNextChangeTime();
    if (nextChange == null) return null;

    return nextChange.difference(DateTime.now());
  }

  /// Get human-readable description of next change
  String? getNextChangeDescription() {
    final nextChange = getNextChangeTime();
    if (nextChange == null) return null;

    final duration = getTimeUntilNextChange();
    if (duration == null) return null;

    final hours = duration.inHours;
    final minutes = duration.inMinutes % 60;

    final isDark = shouldUseDarkMode();
    final nextMode = isDark ? '浅色' : '深色';

    if (hours > 0) {
      return '$hours小时$minutes分钟后切换到$nextMode模式';
    } else {
      return '$minutes分钟后切换到$nextMode模式';
    }
  }

  /// Validate schedule configuration
  bool validateConfig() {
    if (!_config.enableAutoSwitch) return true;

    switch (_config.mode) {
      case ThemeScheduleMode.manual:
      case ThemeScheduleMode.system:
        return true;

      case ThemeScheduleMode.timeSchedule:
        return _config.lightModeStartTime != null &&
            _config.darkModeStartTime != null &&
            _config.lightModeStartTime != _config.darkModeStartTime;

      case ThemeScheduleMode.sunset:
        // 日出日落模式使用默认位置（北京 39.9, 116.4），无需强制配置
        // 用户可选择配置自定义经纬度以获得更精确的日出日落时间
        return true;
    }
  }
}

extension ThemeScheduleModeExtension on ThemeScheduleMode {
  String get displayName {
    switch (this) {
      case ThemeScheduleMode.manual:
        return '手动切换';
      case ThemeScheduleMode.system:
        return '跟随系统';
      case ThemeScheduleMode.timeSchedule:
        return '定时切换';
      case ThemeScheduleMode.sunset:
        return '日出日落';
    }
  }

  String get description {
    switch (this) {
      case ThemeScheduleMode.manual:
        return '手动控制深浅色主题';
      case ThemeScheduleMode.system:
        return '跟随系统设置自动切换';
      case ThemeScheduleMode.timeSchedule:
        return '按设定时间自动切换';
      case ThemeScheduleMode.sunset:
        return '根据日出日落时间自动切换';
    }
  }

  IconData get icon {
    switch (this) {
      case ThemeScheduleMode.manual:
        return Icons.touch_app;
      case ThemeScheduleMode.system:
        return Icons.brightness_auto;
      case ThemeScheduleMode.timeSchedule:
        return Icons.schedule;
      case ThemeScheduleMode.sunset:
        return Icons.wb_twilight;
    }
  }
}
