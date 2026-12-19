import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter/semantics.dart';
import 'package:legado_ios/services/accessibility/haptic_feedback_type.dart';

/// Accessibility configuration options
class AccessibilityConfig {
  final bool enableScreenReader;
  final bool enableHighContrast;
  final bool enableLargeText;
  final bool enableVoiceOver;
  final bool enableHapticFeedback;
  final double textScaleFactor;
  final double minimumTouchTargetSize;
  final bool enableSemanticsDebugger;
  final bool enableFocusRing;
  final Duration animationDuration;

  const AccessibilityConfig({
    this.enableScreenReader = true,
    this.enableHighContrast = false,
    this.enableLargeText = false,
    this.enableVoiceOver = false,
    this.enableHapticFeedback = true,
    this.textScaleFactor = 1.0,
    this.minimumTouchTargetSize = 48.0,
    this.enableSemanticsDebugger = false,
    this.enableFocusRing = true,
    this.animationDuration = const Duration(milliseconds: 200),
  });

  AccessibilityConfig copyWith({
    bool? enableScreenReader,
    bool? enableHighContrast,
    bool? enableLargeText,
    bool? enableVoiceOver,
    bool? enableHapticFeedback,
    double? textScaleFactor,
    double? minimumTouchTargetSize,
    bool? enableSemanticsDebugger,
    bool? enableFocusRing,
    Duration? animationDuration,
  }) {
    return AccessibilityConfig(
      enableScreenReader: enableScreenReader ?? this.enableScreenReader,
      enableHighContrast: enableHighContrast ?? this.enableHighContrast,
      enableLargeText: enableLargeText ?? this.enableLargeText,
      enableVoiceOver: enableVoiceOver ?? this.enableVoiceOver,
      enableHapticFeedback: enableHapticFeedback ?? this.enableHapticFeedback,
      textScaleFactor: textScaleFactor ?? this.textScaleFactor,
      minimumTouchTargetSize:
          minimumTouchTargetSize ?? this.minimumTouchTargetSize,
      enableSemanticsDebugger:
          enableSemanticsDebugger ?? this.enableSemanticsDebugger,
      enableFocusRing: enableFocusRing ?? this.enableFocusRing,
      animationDuration: animationDuration ?? this.animationDuration,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'enableScreenReader': enableScreenReader,
      'enableHighContrast': enableHighContrast,
      'enableLargeText': enableLargeText,
      'enableVoiceOver': enableVoiceOver,
      'enableHapticFeedback': enableHapticFeedback,
      'textScaleFactor': textScaleFactor,
      'minimumTouchTargetSize': minimumTouchTargetSize,
      'enableSemanticsDebugger': enableSemanticsDebugger,
      'enableFocusRing': enableFocusRing,
      'animationDuration': animationDuration.inMilliseconds,
    };
  }

  factory AccessibilityConfig.fromJson(Map<String, dynamic> json) {
    return AccessibilityConfig(
      enableScreenReader: json['enableScreenReader'] ?? true,
      enableHighContrast: json['enableHighContrast'] ?? false,
      enableLargeText: json['enableLargeText'] ?? false,
      enableVoiceOver: json['enableVoiceOver'] ?? false,
      enableHapticFeedback: json['enableHapticFeedback'] ?? true,
      textScaleFactor: (json['textScaleFactor'] ?? 1.0).toDouble(),
      minimumTouchTargetSize: (json['minimumTouchTargetSize'] ?? 48.0)
          .toDouble(),
      enableSemanticsDebugger: json['enableSemanticsDebugger'] ?? false,
      enableFocusRing: json['enableFocusRing'] ?? true,
      animationDuration: Duration(
        milliseconds: json['animationDuration'] ?? 200,
      ),
    );
  }
}

/// Accessibility manager
class AccessibilityManager extends ChangeNotifier {
  AccessibilityConfig _config = const AccessibilityConfig();
  bool _isScreenReaderEnabled = false;
  bool _isHighContrastEnabled = false;
  bool _isBoldTextEnabled = false;
  double _systemTextScaleFactor = 1.0;

  AccessibilityConfig get config => _config;
  bool get isScreenReaderEnabled => _isScreenReaderEnabled;
  bool get isHighContrastEnabled => _isHighContrastEnabled;
  bool get isBoldTextEnabled => _isBoldTextEnabled;
  double get systemTextScaleFactor => _systemTextScaleFactor;
  double get effectiveTextScaleFactor => _config.enableLargeText
      ? (_config.textScaleFactor * _systemTextScaleFactor).clamp(1.0, 3.0)
      : _systemTextScaleFactor;

  /// Initialize accessibility manager
  Future<void> initialize() async {
    // Load configuration from preferences
    _config = const AccessibilityConfig();

    // Get system accessibility settings
    _updateSystemSettings();

    notifyListeners();
  }

  /// Update configuration
  void updateConfig(AccessibilityConfig config) {
    _config = config;
    notifyListeners();
    // Save to preferences
  }

  /// Update system accessibility settings
  void _updateSystemSettings() {
    // In a real implementation, these would be obtained from the system
    // For now, using placeholder values
    _isScreenReaderEnabled = false;
    _isHighContrastEnabled = false;
    _isBoldTextEnabled = false;
    _systemTextScaleFactor = 1.0;
  }

  /// Check if reduce motion is enabled
  bool get reduceMotion {
    // In a real implementation, this would check system settings
    return false;
  }

  /// Get semantic announcements
  void announceMessage(String message) {
    if (_config.enableScreenReader && _isScreenReaderEnabled) {
      final view = PlatformDispatcher.instance.implicitView;
      if (view != null) {
        SemanticsService.sendAnnouncement(
          view,
          message,
          TextDirection.ltr,
          assertiveness: Assertiveness.polite,
        );
      }
    }
  }

  /// Trigger haptic feedback
  void triggerHapticFeedback(HapticFeedbackType type) {
    if (_config.enableHapticFeedback) {
      switch (type) {
        case HapticFeedbackType.lightImpact:
          HapticFeedback.lightImpact();
          break;
        case HapticFeedbackType.mediumImpact:
          HapticFeedback.mediumImpact();
          break;
        case HapticFeedbackType.heavyImpact:
          HapticFeedback.heavyImpact();
          break;
        case HapticFeedbackType.selectionClick:
          HapticFeedback.selectionClick();
          break;
        case HapticFeedbackType.vibrate:
          HapticFeedback.vibrate();
          break;
      }
    }
  }
}

/// Accessible button widget with proper semantics and touch targets
class AccessibleButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final Widget child;
  final String? semanticLabel;
  final String? tooltip;
  final EdgeInsetsGeometry? padding;
  final Color? backgroundColor;
  final Color? foregroundColor;
  final double? elevation;
  final BorderRadius? borderRadius;
  final bool autofocus;
  final FocusNode? focusNode;

  const AccessibleButton({
    super.key,
    required this.onPressed,
    required this.child,
    this.semanticLabel,
    this.tooltip,
    this.padding,
    this.backgroundColor,
    this.foregroundColor,
    this.elevation,
    this.borderRadius,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    final accessibilityManager = AccessibilityManager();
    final minSize = accessibilityManager.config.minimumTouchTargetSize;

    Widget button = ConstrainedBox(
      constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
      child: ElevatedButton(
        onPressed: onPressed,
        autofocus: autofocus,
        focusNode: focusNode,
        style: ElevatedButton.styleFrom(
          padding:
              padding ??
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          backgroundColor: backgroundColor,
          foregroundColor: foregroundColor,
          elevation: elevation,
          shape: borderRadius != null
              ? RoundedRectangleBorder(borderRadius: borderRadius!)
              : null,
        ),
        child: child,
      ),
    );

    if (tooltip != null) {
      button = Tooltip(message: tooltip!, child: button);
    }

    if (semanticLabel != null) {
      button = Semantics(
        label: semanticLabel,
        button: true,
        enabled: onPressed != null,
        child: button,
      );
    }

    return button;
  }
}

/// Accessible icon button with proper semantics
class AccessibleIconButton extends StatelessWidget {
  final VoidCallback? onPressed;
  final IconData icon;
  final String semanticLabel;
  final String? tooltip;
  final Color? color;
  final double? size;
  final EdgeInsetsGeometry? padding;
  final bool autofocus;
  final FocusNode? focusNode;

  const AccessibleIconButton({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.semanticLabel,
    this.tooltip,
    this.color,
    this.size,
    this.padding,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    final accessibilityManager = AccessibilityManager();
    final minSize = accessibilityManager.config.minimumTouchTargetSize;

    Widget button = ConstrainedBox(
      constraints: BoxConstraints(minWidth: minSize, minHeight: minSize),
      child: IconButton(
        onPressed: onPressed,
        icon: Icon(icon),
        color: color,
        iconSize: size,
        padding: padding ?? const EdgeInsets.all(8),
        autofocus: autofocus,
        focusNode: focusNode,
      ),
    );

    button = Tooltip(message: tooltip ?? semanticLabel, child: button);

    return Semantics(
      label: semanticLabel,
      button: true,
      enabled: onPressed != null,
      child: button,
    );
  }
}

/// Accessible list tile with proper semantics
class AccessibleListTile extends StatelessWidget {
  final Widget? leading;
  final Widget title;
  final Widget? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;
  final bool selected;
  final bool enabled;
  final bool autofocus;
  final FocusNode? focusNode;

  const AccessibleListTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.selected = false,
    this.enabled = true,
    this.autofocus = false,
    this.focusNode,
  });

  @override
  Widget build(BuildContext context) {
    Widget tile = ListTile(
      leading: leading,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      onTap: enabled ? onTap : null,
      onLongPress: enabled ? onLongPress : null,
      selected: selected,
      enabled: enabled,
      autofocus: autofocus,
      focusNode: focusNode,
    );

    if (semanticLabel != null) {
      tile = Semantics(
        label: semanticLabel,
        button: onTap != null,
        selected: selected,
        enabled: enabled,
        child: tile,
      );
    }

    return tile;
  }
}

/// Reading content widget with accessibility features
class AccessibleReadingContent extends StatelessWidget {
  final String content;
  final TextStyle? textStyle;
  final TextAlign textAlign;
  final String? semanticLabel;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  const AccessibleReadingContent({
    super.key,
    required this.content,
    this.textStyle,
    this.textAlign = TextAlign.left,
    this.semanticLabel,
    this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final accessibilityManager = AccessibilityManager();
    final effectiveTextStyle = textStyle?.copyWith(
      fontSize:
          (textStyle?.fontSize ?? 16) *
          accessibilityManager.effectiveTextScaleFactor,
      fontWeight: accessibilityManager.isBoldTextEnabled
          ? FontWeight.bold
          : textStyle?.fontWeight,
    );

    Widget text = Text(
      content,
      style: effectiveTextStyle,
      textAlign: textAlign,
      textScaler: TextScaler.noScaling, // We handle scaling manually
    );

    if (onTap != null || onLongPress != null) {
      text = GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: text,
      );
    }

    return Semantics(
      label: semanticLabel ?? content,
      readOnly: true,
      child: text,
    );
  }
}

/// Progress indicator with accessibility support
class AccessibleProgressIndicator extends StatelessWidget {
  final double? value;
  final String? semanticLabel;
  final String? semanticValue;
  final Color? backgroundColor;
  final Color? valueColor;

  const AccessibleProgressIndicator({
    super.key,
    this.value,
    this.semanticLabel,
    this.semanticValue,
    this.backgroundColor,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final progressValue = value != null ? (value! * 100).round() : null;
    final defaultLabel = semanticLabel ?? 'Progress';
    final label = progressValue != null
        ? '$defaultLabel $progressValue percent'
        : '$defaultLabel loading';

    return Semantics(
      label: label,
      value: semanticValue,
      child: LinearProgressIndicator(
        value: value,
        backgroundColor: backgroundColor,
        valueColor: valueColor != null
            ? AlwaysStoppedAnimation<Color>(valueColor!)
            : null,
      ),
    );
  }
}

/// Focus traversal helper
class AccessibilityFocusHelper {
  /// Move focus to next widget
  static void focusNext(BuildContext context) {
    FocusScope.of(context).nextFocus();
  }

  /// Move focus to previous widget
  static void focusPrevious(BuildContext context) {
    FocusScope.of(context).previousFocus();
  }

  /// Request focus for specific node
  static void requestFocus(BuildContext context, FocusNode focusNode) {
    FocusScope.of(context).requestFocus(focusNode);
  }

  /// Unfocus current widget
  static void unfocus(BuildContext context) {
    FocusScope.of(context).unfocus();
  }
}

/// Screen reader announcements helper
class ScreenReaderHelper {
  /// Announce message to screen reader
  static void announce(String message) {
    final view = PlatformDispatcher.instance.implicitView;
    if (view != null) {
      SemanticsService.sendAnnouncement(
        view,
        message,
        TextDirection.ltr,
        assertiveness: Assertiveness.polite,
      );
    }
  }

  /// Announce page change
  static void announcePageChange(String pageName) {
    announce('Navigated to $pageName');
  }

  /// Announce action completion
  static void announceAction(String action) {
    announce('$action completed');
  }

  /// Announce error
  static void announceError(String error) {
    announce('Error: $error');
  }

  /// Announce loading state
  static void announceLoading() {
    announce('Loading');
  }

  /// Announce loaded state
  static void announceLoaded() {
    announce('Content loaded');
  }
}

/// Haptic feedback helper
class AccessibilityHaptics {
  /// Light impact for subtle feedback
  static void lightImpact() {
    HapticFeedback.lightImpact();
  }

  /// Medium impact for moderate feedback
  static void mediumImpact() {
    HapticFeedback.mediumImpact();
  }

  /// Heavy impact for strong feedback
  static void heavyImpact() {
    HapticFeedback.heavyImpact();
  }

  /// Selection click for UI interactions
  static void selectionClick() {
    HapticFeedback.selectionClick();
  }

  /// Vibrate for notifications
  static void vibrate() {
    HapticFeedback.vibrate();
  }
}

/// High contrast color scheme
class HighContrastColors {
  static const ColorScheme lightHighContrast = ColorScheme.light(
    primary: Color(0xFF000000),
    onPrimary: Color(0xFFFFFFFF),
    secondary: Color(0xFF000000),
    onSecondary: Color(0xFFFFFFFF),
    error: Color(0xFFFF0000),
    onError: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    onSurface: Color(0xFF000000),
  );

  static const ColorScheme darkHighContrast = ColorScheme.dark(
    primary: Color(0xFFFFFFFF),
    onPrimary: Color(0xFF000000),
    secondary: Color(0xFFFFFFFF),
    onSecondary: Color(0xFF000000),
    error: Color(0xFFFF6B6B),
    onError: Color(0xFF000000),
    surface: Color(0xFF000000),
    onSurface: Color(0xFFFFFFFF),
  );

  /// Get high contrast color scheme
  static ColorScheme getHighContrastScheme(Brightness brightness) {
    return brightness == Brightness.light
        ? lightHighContrast
        : darkHighContrast;
  }
}

/// Accessibility settings screen
class AccessibilitySettingsScreen extends StatefulWidget {
  const AccessibilitySettingsScreen({super.key});

  @override
  State<AccessibilitySettingsScreen> createState() =>
      _AccessibilitySettingsScreenState();
}

class _AccessibilitySettingsScreenState
    extends State<AccessibilitySettingsScreen> {
  late AccessibilityManager _accessibilityManager;
  late AccessibilityConfig _config;

  @override
  void initState() {
    super.initState();
    _accessibilityManager = AccessibilityManager();
    _config = _accessibilityManager.config;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('辅助功能')),
      body: ListView(
        children: [
          _buildVisionSection(),
          const Divider(),
          _buildMotorSection(),
          const Divider(),
          _buildHearingSection(),
          const Divider(),
          _buildCognitiveSection(),
          const Divider(),
          _buildDeveloperSection(),
        ],
      ),
    );
  }

  Widget _buildVisionSection() {
    return ExpansionTile(
      title: const Text('视觉辅助'),
      leading: const Icon(Icons.visibility),
      children: [
        SwitchListTile(
          title: const Text('高对比度'),
          subtitle: const Text('使用高对比度颜色方案'),
          value: _config.enableHighContrast,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableHighContrast: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
        SwitchListTile(
          title: const Text('大号文字'),
          subtitle: const Text('放大文字以便阅读'),
          value: _config.enableLargeText,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableLargeText: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
        ListTile(
          title: const Text('文字大小'),
          subtitle: Text('${(_config.textScaleFactor * 100).round()}%'),
          trailing: SizedBox(
            width: 150,
            child: Slider(
              value: _config.textScaleFactor,
              min: 0.5,
              max: 3.0,
              divisions: 10,
              label: '${(_config.textScaleFactor * 100).round()}%',
              onChanged: (value) {
                setState(() {
                  _config = _config.copyWith(textScaleFactor: value);
                });
                _accessibilityManager.updateConfig(_config);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildMotorSection() {
    return ExpansionTile(
      title: const Text('运动辅助'),
      leading: const Icon(Icons.touch_app),
      children: [
        ListTile(
          title: const Text('最小触摸目标'),
          subtitle: Text('${_config.minimumTouchTargetSize.round()} dp'),
          trailing: SizedBox(
            width: 150,
            child: Slider(
              value: _config.minimumTouchTargetSize,
              min: 32.0,
              max: 72.0,
              divisions: 10,
              label: '${_config.minimumTouchTargetSize.round()} dp',
              onChanged: (value) {
                setState(() {
                  _config = _config.copyWith(minimumTouchTargetSize: value);
                });
                _accessibilityManager.updateConfig(_config);
              },
            ),
          ),
        ),
        SwitchListTile(
          title: const Text('焦点指示器'),
          subtitle: const Text('显示键盘导航焦点'),
          value: _config.enableFocusRing,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableFocusRing: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
      ],
    );
  }

  Widget _buildHearingSection() {
    return ExpansionTile(
      title: const Text('听觉辅助'),
      leading: const Icon(Icons.hearing),
      children: [
        SwitchListTile(
          title: const Text('触觉反馈'),
          subtitle: const Text('使用震动替代声音'),
          value: _config.enableHapticFeedback,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableHapticFeedback: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
        SwitchListTile(
          title: const Text('语音播放'),
          subtitle: const Text('朗读屏幕内容'),
          value: _config.enableVoiceOver,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableVoiceOver: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
      ],
    );
  }

  Widget _buildCognitiveSection() {
    return ExpansionTile(
      title: const Text('认知辅助'),
      leading: const Icon(Icons.psychology),
      children: [
        ListTile(
          title: const Text('动画时长'),
          subtitle: Text('${_config.animationDuration.inMilliseconds} ms'),
          trailing: SizedBox(
            width: 150,
            child: Slider(
              value: _config.animationDuration.inMilliseconds.toDouble(),
              min: 0,
              max: 1000,
              divisions: 10,
              label: '${_config.animationDuration.inMilliseconds} ms',
              onChanged: (value) {
                setState(() {
                  _config = _config.copyWith(
                    animationDuration: Duration(milliseconds: value.round()),
                  );
                });
                _accessibilityManager.updateConfig(_config);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildDeveloperSection() {
    return ExpansionTile(
      title: const Text('开发者选项'),
      leading: const Icon(Icons.developer_mode),
      children: [
        SwitchListTile(
          title: const Text('语义调试器'),
          subtitle: const Text('显示辅助功能信息'),
          value: _config.enableSemanticsDebugger,
          onChanged: (value) {
            setState(() {
              _config = _config.copyWith(enableSemanticsDebugger: value);
            });
            _accessibilityManager.updateConfig(_config);
          },
        ),
        ListTile(
          title: const Text('测试屏幕阅读器'),
          subtitle: const Text('播放示例语音'),
          trailing: const Icon(Icons.play_arrow),
          onTap: () {
            ScreenReaderHelper.announce('这是屏幕阅读器测试消息');
          },
        ),
        ListTile(
          title: const Text('测试触觉反馈'),
          subtitle: const Text('触发震动反馈'),
          trailing: const Icon(Icons.vibration),
          onTap: () {
            AccessibilityHaptics.mediumImpact();
          },
        ),
      ],
    );
  }
}
