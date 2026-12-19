import 'package:legado_ios/utils/logger.dart';
import 'package:flutter/services.dart';
import 'package:screen_brightness/screen_brightness.dart';

abstract class BrightnessControlService {
  Future<double> getCurrentBrightness();
  Future<void> setBrightness(double brightness);
  Future<void> resetBrightness();
  Future<double> getSystemBrightness();
  Future<bool> hasApplicationBrightness();
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  });
  Future<void> applyPreset(BrightnessPreset preset);
}

class ScreenBrightnessControlService implements BrightnessControlService {
  static const MethodChannel _channel = MethodChannel('legado_ios/brightness');

  /// 获取当前屏幕亮度
  @override
  Future<double> getCurrentBrightness() async {
    try {
      return await ScreenBrightness().application;
    } catch (e) {
      AppLogger.instance.debug('获取屏幕亮度失败: $e');
      return 0.5; // 默认亮度
    }
  }

  /// 设置屏幕亮度
  @override
  Future<void> setBrightness(double brightness) async {
    try {
      // 确保亮度值在有效范围内
      final clampedBrightness = brightness.clamp(0.0, 1.0);
      await ScreenBrightness().setApplicationScreenBrightness(
        clampedBrightness,
      );
    } catch (e) {
      AppLogger.instance.debug('设置屏幕亮度失败: $e');
      // 如果插件失败，尝试使用原生方法
      await _setNativeBrightness(brightness);
    }
  }

  /// 重置屏幕亮度为系统设置
  @override
  Future<void> resetBrightness() async {
    try {
      await ScreenBrightness().resetApplicationScreenBrightness();
    } catch (e) {
      AppLogger.instance.debug('重置屏幕亮度失败: $e');
    }
  }

  /// 获取系统亮度
  @override
  Future<double> getSystemBrightness() async {
    try {
      return await ScreenBrightness().system;
    } catch (e) {
      AppLogger.instance.debug('获取系统亮度失败: $e');
      return 0.5;
    }
  }

  /// 检查是否有亮度调节权限
  @override
  Future<bool> hasApplicationBrightness() async {
    try {
      return await ScreenBrightness().hasApplicationScreenBrightnessChanged;
    } catch (e) {
      AppLogger.instance.debug('检查亮度权限失败: $e');
      return false;
    }
  }

  ///
  /// On platforms without a brightness channel handler, this is a best-effort
  /// fallback that silently degrades; the caller should treat it as advisory
  /// rather than guaranteed.
  Future<void> _setNativeBrightness(double brightness) async {
    try {
      await _channel.invokeMethod('setBrightness', {'brightness': brightness});
    } catch (e) {
      AppLogger.instance.debug('原生亮度设置失败: $e');
    }
  }

  /// 平滑调整亮度
  @override
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  }) async {
    try {
      final currentBrightness = await getCurrentBrightness();
      final animationDuration = duration ?? const Duration(milliseconds: 500);
      const stepCount = 20;
      final stepDuration = Duration(
        milliseconds: animationDuration.inMilliseconds ~/ stepCount,
      );
      final stepSize = (targetBrightness - currentBrightness) / stepCount;

      for (int i = 1; i <= stepCount; i++) {
        final newBrightness = currentBrightness + (stepSize * i);
        await setBrightness(newBrightness);
        await Future.delayed(stepDuration);
      }
    } catch (e) {
      AppLogger.instance.debug('平滑调整亮度失败: $e');
      // 回退到直接设置
      await setBrightness(targetBrightness);
    }
  }

  /// 创建亮度预设
  static const List<BrightnessPreset> presets = [
    BrightnessPreset(name: '最暗', value: 0.1),
    BrightnessPreset(name: '较暗', value: 0.3),
    BrightnessPreset(name: '正常', value: 0.5),
    BrightnessPreset(name: '较亮', value: 0.7),
    BrightnessPreset(name: '最亮', value: 1.0),
  ];

  /// 应用亮度预设
  @override
  Future<void> applyPreset(BrightnessPreset preset) async {
    await smoothSetBrightness(preset.value);
  }
}

/// 亮度预设
class BrightnessPreset {
  final String name;
  final double value;

  const BrightnessPreset({required this.name, required this.value});

  @override
  String toString() => name;
}
