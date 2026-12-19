import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/epub_config.dart';

/// EPUB样式处理服务
///
/// 负责CSS解析、样式合并和应用用户自定义样式
class EpubStyleService {
  /// 生成用户自定义CSS
  String generateUserCss(ReadConfig readConfig, EpubConfig epubConfig) {
    final buffer = StringBuffer();

    // 基础body样式
    buffer.writeln('''
      body {
        font-size: ${readConfig.textSize}px !important;
        line-height: ${readConfig.lineSpacing} !important;
        color: ${readConfig.textColorHex ?? '#000000'} !important;
        background-color: ${readConfig.bgColorHex ?? '#ffffff'} !important;
        font-family: ${readConfig.textFont ?? 'serif'} !important;
        ${readConfig.textBold ? 'font-weight: bold !important;' : ''}
        letter-spacing: ${readConfig.letterSpacing}px !important;
        padding: ${readConfig.paddingTop}px ${readConfig.paddingRight}px ${readConfig.paddingBottom}px ${readConfig.paddingLeft}px !important;
        margin: 0 !important;
      }
    ''');

    // 段落样式
    buffer.writeln('''
      p {
        margin-top: 0 !important;
        margin-bottom: ${readConfig.paragraphSpacing}px !important;
        text-align: ${_getTextAlignCss(readConfig.textAlignValue)} !important;
        text-indent: 2em !important;
      }
    ''');

    // 标题样式
    if (!epubConfig.removeHTags) {
      buffer.writeln('''
        h1, h2, h3, h4, h5, h6 {
          color: ${readConfig.textColorHex ?? '#000000'} !important;
          font-weight: bold !important;
          margin-top: 1em !important;
          margin-bottom: 0.5em !important;
          text-align: center !important;
        }

        h1 { font-size: ${readConfig.textSize + 8}px !important; }
        h2 { font-size: ${readConfig.textSize + 6}px !important; }
        h3 { font-size: ${readConfig.textSize + 4}px !important; }
        h4 { font-size: ${readConfig.textSize + 2}px !important; }
        h5 { font-size: ${readConfig.textSize + 1}px !important; }
        h6 { font-size: ${readConfig.textSize}px !important; }
      ''');
    }

    // 图片样式
    if (epubConfig.showImages) {
      buffer.writeln('''
        img {
          max-width: ${epubConfig.imageMaxWidthRatio * 100}% !important;
          height: auto !important;
          display: block !important;
          margin: 1em auto !important;
        }
      ''');
    }

    // 链接样式
    buffer.writeln('''
      a {
        color: ${readConfig.textColorHex ?? '#000000'} !important;
        text-decoration: none !important;
      }
    ''');

    // 列表样式
    buffer.writeln('''
      ul, ol {
        margin-left: 2em !important;
        margin-top: 0.5em !important;
        margin-bottom: 0.5em !important;
      }

      li {
        margin-bottom: 0.3em !important;
      }
    ''');

    // 引用样式
    buffer.writeln('''
      blockquote {
        margin: 1em 2em !important;
        padding: 0.5em 1em !important;
        border-left: 3px solid ${readConfig.textColorHex ?? '#000000'} !important;
        font-style: italic !important;
      }
    ''');

    // 代码样式
    buffer.writeln('''
      code, pre {
        font-family: monospace !important;
        background-color: rgba(0, 0, 0, 0.05) !important;
        padding: 0.2em 0.4em !important;
        border-radius: 3px !important;
      }

      pre {
        padding: 1em !important;
        overflow-x: auto !important;
        white-space: pre-wrap !important;
      }
    ''');

    // 表格样式
    buffer.writeln('''
      table {
        border-collapse: collapse !important;
        width: 100% !important;
        margin: 1em 0 !important;
      }

      th, td {
        border: 1px solid ${readConfig.textColorHex ?? '#000000'} !important;
        padding: 0.5em !important;
        text-align: left !important;
      }

      th {
        background-color: rgba(0, 0, 0, 0.05) !important;
        font-weight: bold !important;
      }
    ''');

    // 添加自定义CSS
    if (epubConfig.customCss != null && epubConfig.customCss!.isNotEmpty) {
      buffer.writeln(epubConfig.customCss);
    }

    return buffer.toString();
  }

  /// 合并原书CSS和用户CSS
  String mergeCss(
    String? originalCss,
    String userCss,
    EpubStyleMergeStrategy strategy,
  ) {
    if (originalCss == null || originalCss.isEmpty) {
      return userCss;
    }

    switch (strategy) {
      case EpubStyleMergeStrategy.userOnly:
        return userCss;

      case EpubStyleMergeStrategy.authorOnly:
        return originalCss;

      case EpubStyleMergeStrategy.userPriority:
        // 用户样式在后，优先级更高
        return '$originalCss\n\n/* User Styles */\n$userCss';

      case EpubStyleMergeStrategy.authorPriority:
        // 原书样式在后，优先级更高（但用户样式使用!important）
        return '$userCss\n\n/* Author Styles */\n$originalCss';
    }
  }

  /// 提取CSS中的字体定义
  List<String> extractFontFamilies(String css) {
    final fontFamilies = <String>[];
    final fontFaceRegex = RegExp(
      '@font-face\\s*{[^}]*font-family:\\s*["\']?([^"\';{}]+)["\']?',
      multiLine: true,
      caseSensitive: false,
    );

    final matches = fontFaceRegex.allMatches(css);
    for (final match in matches) {
      if (match.groupCount >= 1) {
        final fontFamily = match.group(1)?.trim();
        if (fontFamily != null && fontFamily.isNotEmpty) {
          fontFamilies.add(fontFamily);
        }
      }
    }

    return fontFamilies;
  }

  /// 提取CSS中的字体文件路径
  Map<String, String> extractFontUrls(String css) {
    final fontUrls = <String, String>{};
    final fontFaceRegex = RegExp(
      '@font-face\\s*{([^}]*)}',
      multiLine: true,
      caseSensitive: false,
    );
    final fontFamilyRegex = RegExp(
      'font-family:\\s*["\']?([^"\';{}]+)["\']?',
      caseSensitive: false,
    );
    final urlRegex = RegExp(
      'url\\(["\']?([^"\'()]+)["\']?\\)',
      caseSensitive: false,
    );

    final matches = fontFaceRegex.allMatches(css);
    for (final match in matches) {
      final fontFaceBlock = match.group(1);
      if (fontFaceBlock == null) continue;

      // 提取font-family
      final familyMatch = fontFamilyRegex.firstMatch(fontFaceBlock);
      if (familyMatch == null) continue;
      final fontFamily = familyMatch.group(1)?.trim();
      if (fontFamily == null) continue;

      // 提取url
      final urlMatch = urlRegex.firstMatch(fontFaceBlock);
      if (urlMatch == null) continue;
      final fontUrl = urlMatch.group(1)?.trim();
      if (fontUrl == null) continue;

      fontUrls[fontFamily] = fontUrl;
    }

    return fontUrls;
  }

  /// 清理CSS（移除不必要的样式）
  String cleanCss(String css, EpubConfig config) {
    var cleanedCss = css;

    // 移除注释
    cleanedCss = cleanedCss.replaceAll(
      RegExp(r'/\*.*?\*/', multiLine: true),
      '',
    );

    // 移除多余空白
    cleanedCss = cleanedCss.replaceAll(RegExp(r'\s+'), ' ');

    // 根据配置移除特定样式
    if (!config.preserveOriginalStyle) {
      // 移除颜色定义
      cleanedCss = cleanedCss.replaceAll(
        RegExp(r'color:\s*[^;]+;', caseSensitive: false),
        '',
      );
      cleanedCss = cleanedCss.replaceAll(
        RegExp(r'background(-color)?:\s*[^;]+;', caseSensitive: false),
        '',
      );

      // 移除字体大小定义
      cleanedCss = cleanedCss.replaceAll(
        RegExp(r'font-size:\s*[^;]+;', caseSensitive: false),
        '',
      );
    }

    return cleanedCss.trim();
  }

  /// 将HTML内容包装为完整页面
  String wrapHtmlContent(
    String htmlContent,
    String css,
    ReadConfig readConfig,
  ) {
    return '''
<!DOCTYPE html>
<html>
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <style>
    $css
  </style>
</head>
<body>
  $htmlContent
</body>
</html>
    ''';
  }

  /// 获取文本对齐CSS值
  String _getTextAlignCss(int alignValue) {
    switch (alignValue) {
      case 0:
        return 'left';
      case 1:
        return 'center';
      case 2:
        return 'justify';
      default:
        return 'justify';
    }
  }

  /// 生成夜间模式CSS覆盖
  String generateNightModeCss() {
    return '''
      /* Night Mode Override */
      * {
        background-color: #1e1e1e !important;
        color: #e0e0e0 !important;
      }

      img {
        opacity: 0.8 !important;
        filter: brightness(0.8) !important;
      }

      a {
        color: #64b5f6 !important;
      }
    ''';
  }

  /// 生成护眼模式CSS覆盖
  String generateEyeCareModeCss() {
    return '''
      /* Eye Care Mode Override */
      * {
        background-color: #c5e1a5 !important;
        color: #3e2723 !important;
      }

      img {
        opacity: 0.9 !important;
      }
    ''';
  }

  /// 应用阅读主题
  String applyTheme(String css, String theme) {
    switch (theme) {
      case 'dark':
        return '$css\n${generateNightModeCss()}';
      case 'eyeCare':
        return '$css\n${generateEyeCareModeCss()}';
      default:
        return css;
    }
  }

  /// 优化CSS性能（移除无用选择器）
  String optimizeCss(String css) {
    // 移除空规则
    var optimized = css.replaceAll(RegExp(r'[^}]+{\s*}'), '');

    // 移除重复分号
    optimized = optimized.replaceAll(RegExp(r';+'), ';');

    // 移除规则前后空白
    optimized = optimized.replaceAll(RegExp(r'\s*{\s*'), '{');
    optimized = optimized.replaceAll(RegExp(r'\s*}\s*'), '}');
    optimized = optimized.replaceAll(RegExp(r'\s*;\s*'), ';');

    return optimized.trim();
  }

  /// 注入字体CSS
  String injectFontCss(String css, Map<String, String> fontFamilyToUrl) {
    if (fontFamilyToUrl.isEmpty) return css;

    final buffer = StringBuffer();

    // 添加@font-face声明
    fontFamilyToUrl.forEach((family, url) {
      buffer.writeln('''
        @font-face {
          font-family: '$family';
          src: url('$url');
        }
      ''');
    });

    buffer.writeln(css);
    return buffer.toString();
  }

  /// 解析内联样式
  Map<String, String> parseInlineStyle(String? styleAttr) {
    final styles = <String, String>{};
    if (styleAttr == null || styleAttr.isEmpty) return styles;

    final declarations = styleAttr.split(';');
    for (final declaration in declarations) {
      final parts = declaration.split(':');
      if (parts.length == 2) {
        final property = parts[0].trim();
        final value = parts[1].trim();
        if (property.isNotEmpty && value.isNotEmpty) {
          styles[property] = value;
        }
      }
    }

    return styles;
  }

  /// 应用内联样式优化
  String optimizeInlineStyle(String styleAttr, EpubConfig config) {
    final styles = parseInlineStyle(styleAttr);

    // 根据配置移除某些样式
    if (!config.preserveOriginalStyle) {
      styles.remove('color');
      styles.remove('background-color');
      styles.remove('font-size');
    }

    // 重新组合样式
    return styles.entries.map((e) => '${e.key}: ${e.value}').join('; ');
  }
}
