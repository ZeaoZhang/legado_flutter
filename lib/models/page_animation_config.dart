import 'package:flutter/material.dart';
import 'package:legado_ios/models/page_animation.dart';

/// 翻页动画配置
class PageAnimationConfig {
  /// 动画类型
  final PageAnimationType animationType;

  /// 动画持续时间（毫秒）
  final int animationDuration;

  /// 动画曲线
  final Curve animationCurve;

  /// 是否启用阴影效果
  final bool enableShadow;

  /// 阴影强度 (0.0 - 1.0)
  final double shadowIntensity;

  /// 是否启用翻页音效
  final bool enableSound;

  /// 仿真翻页3D深度
  final double simulation3DDepth;

  /// 淡入淡出持续时间系数 (0.5 - 2.0)
  final double fadeDurationFactor;

  /// 缩放比例 (0.5 - 1.0)
  final double scaleRatio;

  /// 3D旋转角度系数 (0.5 - 2.0)
  final double rotationAngleFactor;

  /// 是否启用页面缓存优化
  final bool enablePageCache;

  /// 手势灵敏度 (0.1 - 2.0)
  final double gestureSensitivity;

  /// 翻页触发阈值 (0.1 - 0.5)
  final double turnPageThreshold;

  const PageAnimationConfig({
    this.animationType = PageAnimationType.slide,
    this.animationDuration = 300,
    this.animationCurve = Curves.easeOut,
    this.enableShadow = true,
    this.shadowIntensity = 0.3,
    this.enableSound = false,
    this.simulation3DDepth = 0.001,
    this.fadeDurationFactor = 1.0,
    this.scaleRatio = 0.8,
    this.rotationAngleFactor = 1.0,
    this.enablePageCache = true,
    this.gestureSensitivity = 1.0,
    this.turnPageThreshold = 0.3,
  });

  /// 复制并修改配置
  PageAnimationConfig copyWith({
    PageAnimationType? animationType,
    int? animationDuration,
    Curve? animationCurve,
    bool? enableShadow,
    double? shadowIntensity,
    bool? enableSound,
    double? simulation3DDepth,
    double? fadeDurationFactor,
    double? scaleRatio,
    double? rotationAngleFactor,
    bool? enablePageCache,
    double? gestureSensitivity,
    double? turnPageThreshold,
  }) {
    return PageAnimationConfig(
      animationType: animationType ?? this.animationType,
      animationDuration: animationDuration ?? this.animationDuration,
      animationCurve: animationCurve ?? this.animationCurve,
      enableShadow: enableShadow ?? this.enableShadow,
      shadowIntensity: shadowIntensity ?? this.shadowIntensity,
      enableSound: enableSound ?? this.enableSound,
      simulation3DDepth: simulation3DDepth ?? this.simulation3DDepth,
      fadeDurationFactor: fadeDurationFactor ?? this.fadeDurationFactor,
      scaleRatio: scaleRatio ?? this.scaleRatio,
      rotationAngleFactor: rotationAngleFactor ?? this.rotationAngleFactor,
      enablePageCache: enablePageCache ?? this.enablePageCache,
      gestureSensitivity: gestureSensitivity ?? this.gestureSensitivity,
      turnPageThreshold: turnPageThreshold ?? this.turnPageThreshold,
    );
  }

  /// 转换为JSON
  Map<String, dynamic> toJson() {
    return {
      'animationType': animationType.index,
      'animationDuration': animationDuration,
      'animationCurve': _curveToString(animationCurve),
      'enableShadow': enableShadow,
      'shadowIntensity': shadowIntensity,
      'enableSound': enableSound,
      'simulation3DDepth': simulation3DDepth,
      'fadeDurationFactor': fadeDurationFactor,
      'scaleRatio': scaleRatio,
      'rotationAngleFactor': rotationAngleFactor,
      'enablePageCache': enablePageCache,
      'gestureSensitivity': gestureSensitivity,
      'turnPageThreshold': turnPageThreshold,
    };
  }

  /// 从JSON创建
  factory PageAnimationConfig.fromJson(Map<String, dynamic> json) {
    return PageAnimationConfig(
      animationType: PageAnimationType.values[json['animationType'] ?? 1],
      animationDuration: json['animationDuration'] ?? 300,
      animationCurve: _stringToCurve(json['animationCurve'] ?? 'easeOut'),
      enableShadow: json['enableShadow'] ?? true,
      shadowIntensity: (json['shadowIntensity'] ?? 0.3).toDouble(),
      enableSound: json['enableSound'] ?? false,
      simulation3DDepth: (json['simulation3DDepth'] ?? 0.001).toDouble(),
      fadeDurationFactor: (json['fadeDurationFactor'] ?? 1.0).toDouble(),
      scaleRatio: (json['scaleRatio'] ?? 0.8).toDouble(),
      rotationAngleFactor: (json['rotationAngleFactor'] ?? 1.0).toDouble(),
      enablePageCache: json['enablePageCache'] ?? true,
      gestureSensitivity: (json['gestureSensitivity'] ?? 1.0).toDouble(),
      turnPageThreshold: (json['turnPageThreshold'] ?? 0.3).toDouble(),
    );
  }

  /// 预设配置：快速
  static const PageAnimationConfig fast = PageAnimationConfig(
    animationDuration: 200,
    animationCurve: Curves.easeInOut,
    turnPageThreshold: 0.2,
  );

  /// 预设配置：流畅
  static const PageAnimationConfig smooth = PageAnimationConfig(
    animationDuration: 300,
    animationCurve: Curves.easeOut,
    enableShadow: true,
  );

  /// 预设配置：慢速
  static const PageAnimationConfig slow = PageAnimationConfig(
    animationDuration: 500,
    animationCurve: Curves.easeInOutCubic,
    enableShadow: true,
    shadowIntensity: 0.5,
  );

  /// 曲线转字符串
  static String _curveToString(Curve curve) {
    if (curve == Curves.linear) return 'linear';
    if (curve == Curves.easeIn) return 'easeIn';
    if (curve == Curves.easeOut) return 'easeOut';
    if (curve == Curves.easeInOut) return 'easeInOut';
    if (curve == Curves.easeInCubic) return 'easeInCubic';
    if (curve == Curves.easeOutCubic) return 'easeOutCubic';
    if (curve == Curves.easeInOutCubic) return 'easeInOutCubic';
    if (curve == Curves.easeInQuad) return 'easeInQuad';
    if (curve == Curves.easeOutQuad) return 'easeOutQuad';
    if (curve == Curves.easeInOutQuad) return 'easeInOutQuad';
    return 'easeOut';
  }

  /// 字符串转曲线
  static Curve _stringToCurve(String curveStr) {
    switch (curveStr) {
      case 'linear':
        return Curves.linear;
      case 'easeIn':
        return Curves.easeIn;
      case 'easeOut':
        return Curves.easeOut;
      case 'easeInOut':
        return Curves.easeInOut;
      case 'easeInCubic':
        return Curves.easeInCubic;
      case 'easeOutCubic':
        return Curves.easeOutCubic;
      case 'easeInOutCubic':
        return Curves.easeInOutCubic;
      case 'easeInQuad':
        return Curves.easeInQuad;
      case 'easeOutQuad':
        return Curves.easeOutQuad;
      case 'easeInOutQuad':
        return Curves.easeInOutQuad;
      default:
        return Curves.easeOut;
    }
  }
}
