import 'package:flutter/material.dart';

/// RSS 阅读器设置
class RssReaderSettings {
  /// 字体大小（默认 16）
  final double fontSize;

  /// 行距（默认 1.6）
  final double lineHeight;

  /// 字体族（默认系统字体）
  final String fontFamily;

  /// 强制深色模式
  final bool darkMode;

  const RssReaderSettings({
    this.fontSize = 16.0,
    this.lineHeight = 1.6,
    this.fontFamily = 'system',
    this.darkMode = false,
  });

  /// 生成 CSS 字符串
  ///
  /// 注意：使用 `!important` 尽可能覆盖文章内容自带的内联样式。
  String toCssString(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final isDark = darkMode || brightness == Brightness.dark;

    final bgColor = isDark ? '#1a1a1a' : '#ffffff';
    final textColor = isDark ? '#e0e0e0' : '#333333';
    final linkColor = isDark ? '#64b5f6' : '#1976d2';

    return '''
      body {
        font-size: ${fontSize}px !important;
        line-height: $lineHeight !important;
        ${fontFamily != 'system' ? 'font-family: $fontFamily !important;' : ''}
        color: $textColor !important;
        background-color: $bgColor !important;
        padding: 16px !important;
        margin: 0 !important;
      }
      p {
        margin: 0.8em 0 !important;
      }
      img {
        max-width: 100% !important;
        height: auto !important;
        display: block !important;
        margin: 1em auto !important;
      }
      a {
        color: $linkColor !important;
      }
      pre, code {
        background: ${isDark ? '#2d2d2d' : '#f5f5f5'} !important;
        padding: 0.5em !important;
        border-radius: 4px !important;
        overflow-x: auto !important;
      }
    ''';
  }

  /// 复制并修改
  RssReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    String? fontFamily,
    bool? darkMode,
  }) {
    return RssReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      fontFamily: fontFamily ?? this.fontFamily,
      darkMode: darkMode ?? this.darkMode,
    );
  }

  /// 转为 Map（用于持久化）
  Map<String, dynamic> toJson() {
    return {
      'fontSize': fontSize,
      'lineHeight': lineHeight,
      'fontFamily': fontFamily,
      'darkMode': darkMode,
    };
  }

  /// 从 Map 构造
  factory RssReaderSettings.fromJson(Map<String, dynamic> json) {
    return RssReaderSettings(
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 16.0,
      lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.6,
      fontFamily: json['fontFamily'] as String? ?? 'system',
      darkMode: json['darkMode'] as bool? ?? false,
    );
  }
}
