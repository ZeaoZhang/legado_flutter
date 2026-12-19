import 'package:legado_ios/utils/logger.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:epub_view/epub_view.dart';
import 'package:legado_ios/models/epub_chapter.dart';

/// EPUB字体管理器
///
/// 负责提取、加载和管理EPUB内嵌字体
class EpubFontManager {
  // 已加载的字体缓存
  final Map<String, bool> _loadedFonts = {};

  // 字体文件缓存目录
  Directory? _fontCacheDir;

  /// 初始化字体缓存目录
  Future<void> initialize() async {
    final appDir = await getApplicationDocumentsDirectory();
    _fontCacheDir = Directory('${appDir.path}/epub_fonts');
    if (!await _fontCacheDir!.exists()) {
      await _fontCacheDir!.create(recursive: true);
    }
  }

  /// 从EPUB提取内嵌字体
  Future<List<EpubEmbeddedFont>> extractEmbeddedFonts(EpubBook epubBook) async {
    final fonts = <EpubEmbeddedFont>[];

    // 遍历所有资源 - EpubContent contains Fonts property
    final fontResources = epubBook.Content?.Fonts?.values;
    if (fontResources == null) return fonts;

    for (final resource in fontResources) {
      // ContentType is enum, check by filename instead
      final fileName = resource.FileName ?? '';

      // 检查是否为字体文件 based on filename extension
      if (_isFontFile(fileName)) {
        final fontData = resource.Content;
        if (fontData == null || fontData.isEmpty) continue;

        final href = resource.FileName ?? '';
        final fontFamily = _extractFontFamily(href);
        final format = EpubEmbeddedFont.inferFormat(href);

        fonts.add(
          EpubEmbeddedFont(
            fontFamily: fontFamily,
            href: href,
            format: format,
            data: fontData,
          ),
        );
      }
    }

    AppLogger.instance.debug('EPUB字体: 提取到 ${fonts.length} 个内嵌字体');
    return fonts;
  }

  /// 判断是否为字体资源 - check by file extension
  bool _isFontFile(String fileName) {
    final lowerName = fileName.toLowerCase();
    return lowerName.endsWith('.ttf') ||
        lowerName.endsWith('.otf') ||
        lowerName.endsWith('.woff') ||
        lowerName.endsWith('.woff2');
  }

  /// 从文件名提取字体族名
  String _extractFontFamily(String href) {
    final fileName = href.split('/').last;
    final nameWithoutExt = fileName.split('.').first;

    // 移除常见后缀（如-Regular, -Bold等）
    final cleaned = nameWithoutExt.replaceAll(
      RegExp(r'-(Regular|Bold|Italic|Light|Medium)$'),
      '',
    );

    return cleaned;
  }

  /// 加载字体到Flutter
  Future<bool> loadFont(EpubEmbeddedFont font) async {
    final fontKey = '${font.fontFamily}_${font.format}';

    // 检查是否已加载
    if (_loadedFonts.containsKey(fontKey)) {
      return _loadedFonts[fontKey]!;
    }

    try {
      // 保存字体文件到缓存目录
      await _saveFontToCache(font);

      // 使用FontLoader加载字体
      final loader = FontLoader(font.fontFamily);
      loader.addFont(
        Future.value(ByteData.view(Uint8List.fromList(font.data).buffer)),
      );
      await loader.load();

      _loadedFonts[fontKey] = true;
      AppLogger.instance.debug('EPUB字体: 成功加载字体 ${font.fontFamily}');
      return true;
    } catch (e) {
      AppLogger.instance.debug('EPUB字体: 加载字体 ${font.fontFamily} 失败: $e');
      _loadedFonts[fontKey] = false;
      return false;
    }
  }

  /// 批量加载字体
  Future<List<String>> loadFonts(List<EpubEmbeddedFont> fonts) async {
    final loadedFamilies = <String>[];

    for (final font in fonts) {
      final success = await loadFont(font);
      if (success) {
        loadedFamilies.add(font.fontFamily);
      }
    }

    return loadedFamilies;
  }

  /// 保存字体到缓存目录
  Future<void> _saveFontToCache(EpubEmbeddedFont font) async {
    if (_fontCacheDir == null) {
      await initialize();
    }

    final extension = _getFileExtension(font.format);
    final fileName = '${font.fontFamily}.$extension';
    final file = File('${_fontCacheDir!.path}/$fileName');

    if (!await file.exists()) {
      await file.writeAsBytes(font.data);
      AppLogger.instance.debug('EPUB字体: 缓存字体文件 $fileName');
    }
  }

  /// 获取字体文件扩展名
  String _getFileExtension(String format) {
    switch (format.toLowerCase()) {
      case 'truetype':
        return 'ttf';
      case 'opentype':
        return 'otf';
      case 'woff':
        return 'woff';
      case 'woff2':
        return 'woff2';
      default:
        return 'ttf';
    }
  }

  /// 生成字体CSS
  String generateFontCss(List<EpubEmbeddedFont> fonts) {
    final buffer = StringBuffer();

    for (final font in fonts) {
      final base64Data = _base64Encode(font.data);
      buffer.writeln('''
        @font-face {
          font-family: '${font.fontFamily}';
          src: url(data:font/${font.format};base64,$base64Data);
        }
      ''');
    }

    return buffer.toString();
  }

  /// Base64编码（分块处理大数据）
  String _base64Encode(List<int> data) {
    // 使用dart:convert中的base64编码
    return base64.encode(data);
  }

  /// 获取已加载的字体列表
  List<String> getLoadedFontFamilies() {
    return _loadedFonts.entries
        .where((entry) => entry.value)
        .map((entry) => entry.key.split('_').first)
        .toSet()
        .toList();
  }

  /// 检查字体是否已加载
  bool isFontLoaded(String fontFamily) {
    return _loadedFonts.keys.any((key) => key.startsWith(fontFamily));
  }

  /// 清理字体缓存
  Future<void> clearFontCache() async {
    if (_fontCacheDir != null && await _fontCacheDir!.exists()) {
      await _fontCacheDir!.delete(recursive: true);
      await _fontCacheDir!.create(recursive: true);
      _loadedFonts.clear();
      AppLogger.instance.debug('EPUB字体: 已清理字体缓存');
    }
  }

  /// 获取字体缓存大小
  Future<int> getFontCacheSize() async {
    if (_fontCacheDir == null || !await _fontCacheDir!.exists()) {
      return 0;
    }

    int totalSize = 0;
    await for (final entity in _fontCacheDir!.list(recursive: true)) {
      if (entity is File) {
        totalSize += await entity.length();
      }
    }

    return totalSize;
  }

  /// 获取格式化的缓存大小
  Future<String> getFormattedCacheSize() async {
    final sizeInBytes = await getFontCacheSize();
    if (sizeInBytes < 1024) {
      return '$sizeInBytes B';
    } else if (sizeInBytes < 1024 * 1024) {
      return '${(sizeInBytes / 1024).toStringAsFixed(2)} KB';
    } else {
      return '${(sizeInBytes / 1024 / 1024).toStringAsFixed(2)} MB';
    }
  }

  /// 从CSS提取字体引用
  List<String> extractFontReferencesFromCss(String css) {
    final fontFamilies = <String>[];
    final regex = RegExp(
      'font-family:\\s*["\']?([^"\';{}]+)["\']?',
      caseSensitive: false,
    );

    final matches = regex.allMatches(css);
    for (final match in matches) {
      final family = match.group(1)?.trim();
      if (family != null && !fontFamilies.contains(family)) {
        // 排除通用字体族
        if (!_isGenericFontFamily(family)) {
          fontFamilies.add(family);
        }
      }
    }

    return fontFamilies;
  }

  /// 判断是否为通用字体族
  bool _isGenericFontFamily(String family) {
    final genericFamilies = [
      'serif',
      'sans-serif',
      'monospace',
      'cursive',
      'fantasy',
      'system-ui',
    ];
    return genericFamilies.contains(family.toLowerCase());
  }
}

// Base64编码使用dart:convert中的实现
