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
    this.mode = ThemeScheduleMode.timeSchedule,
    this.lightModeStartTime = const TimeOfDay(hour: 7, minute: 0),
    this.darkModeStartTime = const TimeOfDay(hour: 19, minute: 0),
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
      latitude: mode != null && mode != ThemeScheduleMode.sunset
          ? null
          : latitude ?? this.latitude,
      longitude: mode != null && mode != ThemeScheduleMode.sunset
          ? null
          : longitude ?? this.longitude,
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
          : defaultConfig.lightModeStartTime,
      darkModeStartTime: json['darkModeStartTime'] != null
          ? TimeOfDay(
              hour: json['darkModeStartTime']['hour'] as int,
              minute: json['darkModeStartTime']['minute'] as int,
            )
          : defaultConfig.darkModeStartTime,
      enableAutoSwitch: json['enableAutoSwitch'] as bool? ?? false,
      latitude: (json['latitude'] as num?)?.toDouble(),
      longitude: (json['longitude'] as num?)?.toDouble(),
    );
  }

  bool get hasLocation =>
      latitude != null &&
      latitude!.isFinite &&
      latitude!.abs() <= 90 &&
      longitude != null &&
      longitude!.isFinite &&
      longitude!.abs() <= 180;

  bool get valid {
    if (mode == ThemeScheduleMode.sunset) return hasLocation;
    if (mode != ThemeScheduleMode.timeSchedule) return true;
    bool validTime(TimeOfDay? time) =>
        time != null &&
        time.hour >= 0 &&
        time.hour < 24 &&
        time.minute >= 0 &&
        time.minute < 60;
    return validTime(lightModeStartTime) &&
        validTime(darkModeStartTime) &&
        lightModeStartTime != darkModeStartTime;
  }

  /// Get default configuration
  static const defaultConfig = ThemeScheduleConfig();
}

/// Computes an appearance override without replacing the user's saved theme,
/// editing a wallpaper or adding anything to the undo stack.
class ThemeSchedulerService with WidgetsBindingObserver {
  ThemeSchedulerService({DateTime Function()? now})
    : _now = now ?? DateTime.now;

  static const storageKey = 'theme_schedule_config';
  final DateTime Function() _now;
  ThemeScheduleConfig _config = ThemeScheduleConfig.defaultConfig;
  ThemeScheduleConfig get config => _config;
  ThemeMode? _mode;
  ThemeMode? get activeMode => _mode;
  DateTime? _nextChange;
  DateTime? get nextChange => _nextChange;
  Timer? _timer;
  bool _observing = false;
  bool _disposed = false;
  VoidCallback? onChange;

  void restore(SharedPreferences prefs) {
    final raw = prefs.getString(storageKey);
    try {
      final saved = raw == null
          ? ThemeScheduleConfig.defaultConfig
          : ThemeScheduleConfig.fromJson(
              jsonDecode(raw) as Map<String, dynamic>,
            );
      // Older versions offered a manual "schedule" and assumed a fixed
      // location for missing coordinates. Neither should override appearance.
      apply(
        saved.valid && saved.mode != ThemeScheduleMode.manual
            ? saved
            : ThemeScheduleConfig.defaultConfig,
      );
    } catch (error) {
      AppLogger.instance.debug('无法读取主题定时设置: $error');
      apply(ThemeScheduleConfig.defaultConfig);
    }
  }

  void apply(ThemeScheduleConfig config) {
    if (_disposed) return;
    _config = config;
    final observe =
        config.enableAutoSwitch &&
        (config.mode == ThemeScheduleMode.timeSchedule ||
            config.mode == ThemeScheduleMode.sunset);
    if (_observing != observe) {
      if (observe) {
        WidgetsBinding.instance.addObserver(this);
      } else {
        WidgetsBinding.instance.removeObserver(this);
      }
      _observing = observe;
    }
    _refresh(notify: false);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _timer?.cancel();
    }
  }

  void _refresh({bool notify = true}) {
    if (_disposed) return;
    _timer?.cancel();
    final previous = _mode;
    final previousChange = _nextChange;
    _mode = null;
    _nextChange = null;
    if (_observing) {
      final now = _now();
      final day = _day(now);
      _mode = day.darkAt(now) ? ThemeMode.dark : ThemeMode.light;
      final tomorrow = DateTime(now.year, now.month, now.day + 1);
      _nextChange = day.nextAfter(now) ?? _day(tomorrow).nextAfter(now);
      // Recompute solar times at local midnight, even on polar days with
      // no sunrise or sunset. Recalculate immediately on foreground resume.
      final next = _nextChange;
      final wake = next != null && next.isBefore(tomorrow) ? next : tomorrow;
      _timer = Timer(wake.difference(now), _refresh);
    } else if (_config.enableAutoSwitch &&
        _config.mode == ThemeScheduleMode.system) {
      _mode = ThemeMode.system;
    }
    if (notify && (_mode != previous || previousChange != _nextChange)) {
      onChange?.call();
    }
  }

  _Day _day(DateTime date) {
    DateTime local(int minutes) =>
        DateTime(date.year, date.month, date.day, 0, minutes);
    int minutes(TimeOfDay time) => time.hour * 60 + time.minute;
    if (_config.mode == ThemeScheduleMode.timeSchedule) {
      return _Day(
        local(minutes(_config.lightModeStartTime!)),
        local(minutes(_config.darkModeStartTime!)),
      );
    }

    // Approximate the solar interval for the supplied coordinates using
    // the device's local offset for that date, including daylight saving.
    final noon = DateTime(date.year, date.month, date.day, 12);
    final day =
        DateTime.utc(
          date.year,
          date.month,
          date.day,
        ).difference(DateTime.utc(date.year)).inDays +
        1;
    final declination = -23.45 * math.cos(2 * math.pi * (day + 10) / 365);
    final cosHour =
        -math.tan(_config.latitude! * math.pi / 180) *
        math.tan(declination * math.pi / 180);
    if (cosHour <= -1 || cosHour >= 1) {
      return _Day.polar(dark: cosHour >= 1);
    }
    final halfDay = math.acos(cosHour) * 180 / math.pi * 4;
    final angle = 2 * math.pi * (day - 81) / 365;
    final correction =
        9.87 * math.sin(2 * angle) -
        7.53 * math.cos(angle) -
        1.5 * math.sin(angle);
    final solarNoon =
        720 +
        noon.timeZoneOffset.inMinutes -
        _config.longitude! * 4 -
        correction;
    return _Day(
      local((solarNoon - halfDay).round() % 1440),
      local((solarNoon + halfDay).round() % 1440),
    );
  }

  void dispose() {
    _disposed = true;
    _timer?.cancel();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    onChange = null;
  }
}

class _Day {
  const _Day(this.light, this.dark) : polarNight = null;
  const _Day.polar({required bool dark})
    : polarNight = dark,
      light = null,
      dark = null;

  final DateTime? light;
  final DateTime? dark;
  final bool? polarNight;

  bool darkAt(DateTime now) {
    if (polarNight != null) return polarNight!;
    if (light!.isBefore(dark!)) {
      return now.isBefore(light!) || !now.isBefore(dark!);
    }
    return !now.isBefore(dark!) && now.isBefore(light!);
  }

  DateTime? nextAfter(DateTime now) {
    if (polarNight != null) return null;
    final times = [light!, dark!]..sort();
    return times.where((time) => time.isAfter(now)).firstOrNull;
  }
}
