import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/utils/logger.dart';

/// 字体管理服务
class FontManagerService {
  FontManagerService._();

  static final FontManagerService instance = FontManagerService._();

  /// 平台通道
  static const MethodChannel _channel = MethodChannel('legado/fonts');

  /// 已加载的字体缓存
  final Map<String, bool> _loadedFonts = <String, bool>{};

  /// 字体文件扩展名正则
  static final RegExp _fontRegex = RegExp(
    r'\.(otf|ttf)$',
    caseSensitive: false,
  );

  /// 默认预览文本
  static const Map<String, String> _defaultPreviewTexts = <String, String>{
    'zh': '永字八法\n横竖撇捺点折钩提\n一二三四五六七八九十',
    'en':
        'The quick brown fox jumps over the lazy dog\n'
        'ABCDEFGHIJKLMNOPQRSTUVWXYZ\n'
        'abcdefghijklmnopqrstuvwxyz\n'
        '0123456789',
    'numbers': '0123456789',
    'punctuation':
        ',.;:!?()[]{}""'
        '—-',
  };

  /// 内置字体列表 - 阅读 App 常用字体
  static const List<Map<String, String>> _builtinFonts = <Map<String, String>>[
    // 宋体类 - 适合长时间阅读
    <String, String>{
      'id': 'builtin_source_han_serif',
      'name': '思源宋体',
      'family': 'SourceHanSerifSC',
      'description': '开源宋体，清晰优雅',
    },
    // 黑体类 - 现代简洁
    <String, String>{
      'id': 'builtin_source_han_sans',
      'name': '思源黑体',
      'family': 'SourceHanSansSC',
      'description': '开源黑体，简洁现代',
    },
    // 楷体类 - 文艺阅读
    <String, String>{
      'id': 'builtin_lxgw_wenkai',
      'name': '霞鹜文楷',
      'family': 'LXGWWenKai',
      'description': '开源楷体，阅读首选',
    },
    // iOS 系统字体
    <String, String>{
      'id': 'builtin_pingfang',
      'name': '苹方',
      'family': 'PingFang SC',
      'description': 'iOS 系统字体',
    },
    <String, String>{
      'id': 'builtin_heiti',
      'name': '黑体-简',
      'family': 'Heiti SC',
      'description': 'iOS 黑体',
    },
    <String, String>{
      'id': 'builtin_songti',
      'name': '宋体-简',
      'family': 'Songti SC',
      'description': 'iOS 宋体',
    },
    <String, String>{
      'id': 'builtin_kaiti',
      'name': '楷体-简',
      'family': 'Kaiti SC',
      'description': 'iOS 楷体',
    },
  ];

  /// 获取系统字体列表
  Future<List<FontInfo>> getSystemFonts() async {
    try {
      final List<dynamic>? fontFamilies = await _channel
          .invokeMethod<List<dynamic>>('getSystemFonts');
      if (fontFamilies == null || fontFamilies.isEmpty) {
        return _getDefaultSystemFonts();
      }

      return fontFamilies.map((dynamic family) {
        final String fontFamily = family as String;
        return FontInfo(
          id: 'system_${fontFamily.toLowerCase().replaceAll(' ', '_')}',
          name: fontFamily,
          family: fontFamily,
          type: FontType.system,
          isDefault: fontFamily == 'System',
        );
      }).toList();
    } catch (e) {
      // 如果平台通道调用失败，返回默认系统字体列表
      return _getDefaultSystemFonts();
    }
  }

  /// 获取默认系统字体列表（平台通道失败时使用）
  List<FontInfo> _getDefaultSystemFonts() {
    return <FontInfo>[
      const FontInfo(
        id: 'system_default',
        name: '系统默认',
        family: 'System',
        type: FontType.system,
        isDefault: true,
      ),
      const FontInfo(
        id: 'system_serif',
        name: 'Serif',
        family: 'Serif',
        type: FontType.system,
      ),
      const FontInfo(
        id: 'system_sans_serif',
        name: 'Sans Serif',
        family: 'SansSerif',
        type: FontType.system,
      ),
      const FontInfo(
        id: 'system_monospace',
        name: 'Monospace',
        family: 'Monospace',
        type: FontType.system,
      ),
    ];
  }

  /// 获取内置字体列表
  Future<List<FontInfo>> getBuiltinFonts() async {
    return _builtinFonts.map((Map<String, String> font) {
      return FontInfo(
        id: font['id']!,
        name: font['name']!,
        family: font['family']!,
        type: FontType.builtin,
        previewTexts: _defaultPreviewTexts,
      );
    }).toList();
  }

  /// 获取自定义字体列表
  Future<List<FontInfo>> getCustomFonts() async {
    final String fontDir = await getFontDirectory();
    final Directory dir = Directory(fontDir);

    if (!await dir.exists()) {
      await dir.create(recursive: true);
      return <FontInfo>[];
    }

    final List<FileSystemEntity> files = dir.listSync();
    final List<FontInfo> fonts = <FontInfo>[];

    for (final FileSystemEntity entity in files) {
      if (entity is File && _fontRegex.hasMatch(entity.path)) {
        final FileStat stat = await entity.stat();
        final String fileName = entity.path.split('/').last;
        final String fontFamily = fileName.replaceAll(_fontRegex, '');

        fonts.add(
          FontInfo(
            id: 'custom_${fontFamily.toLowerCase().replaceAll(' ', '_')}',
            name: fileName,
            family: fontFamily,
            type: FontType.custom,
            filePath: entity.path,
            fileSize: stat.size,
            importTime: stat.modified,
            previewTexts: _defaultPreviewTexts,
          ),
        );
      }
    }

    // 按名称排序
    fonts.sort((FontInfo a, FontInfo b) => a.name.compareTo(b.name));
    return fonts;
  }

  /// 导入字体文件
  Future<FontInfo?> importFont(String sourcePath) async {
    try {
      // 验证字体文件
      if (!await validateFont(sourcePath)) {
        return null;
      }

      final File sourceFile = File(sourcePath);
      if (!await sourceFile.exists()) {
        return null;
      }

      // 获取目标目录
      final String fontDir = await getFontDirectory();
      final Directory dir = Directory(fontDir);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }

      // 复制文件到字体目录
      final String fileName = sourcePath.split('/').last;
      final String targetPath = '$fontDir/$fileName';
      final File targetFile = await sourceFile.copy(targetPath);

      // 获取文件信息
      final FileStat stat = await targetFile.stat();
      final String fontFamily = fileName.replaceAll(_fontRegex, '');

      // 加载字体到Flutter
      await loadFont(targetPath, fontFamily);

      // 创建FontInfo
      return FontInfo(
        id: 'custom_${fontFamily.toLowerCase().replaceAll(' ', '_')}',
        name: fileName,
        family: fontFamily,
        type: FontType.custom,
        filePath: targetPath,
        fileSize: stat.size,
        importTime: DateTime.now(),
        previewTexts: _defaultPreviewTexts,
      );
    } catch (e) {
      return null;
    }
  }

  /// 删除自定义字体
  Future<bool> deleteCustomFont(String fontId) async {
    try {
      final List<FontInfo> fonts = await getCustomFonts();
      final FontInfo? font = fonts.cast<FontInfo?>().firstWhere(
        (FontInfo? f) => f?.id == fontId,
        orElse: () => null,
      );

      if (font == null || font.filePath == null) {
        return false;
      }

      final File file = File(font.filePath!);
      if (await file.exists()) {
        await file.delete();
      }

      // 从缓存中移除
      _loadedFonts.remove(font.family);

      return true;
    } catch (e) {
      return false;
    }
  }

  /// 加载字体到Flutter
  Future<void> loadFont(String fontPath, String fontFamily) async {
    // 检查是否已加载
    if (_loadedFonts[fontFamily] == true) {
      return;
    }

    try {
      final File file = File(fontPath);
      if (!await file.exists()) {
        return;
      }

      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        return;
      }

      final FontLoader fontLoader = FontLoader(fontFamily);
      fontLoader.addFont(Future<ByteData>.value(ByteData.view(bytes.buffer)));
      await fontLoader.load();

      _loadedFonts[fontFamily] = true;
    } catch (e, stackTrace) {
      AppLogger.instance.error(
        '[FontManagerService] 加载字体[$fontFamily]失败',
        e,
        stackTrace,
      );
    }
  }

  /// 获取字体文件目录
  Future<String> getFontDirectory() async {
    final Directory appDir = await getApplicationDocumentsDirectory();
    return '${appDir.path}/fonts';
  }

  /// 验证字体文件
  Future<bool> validateFont(String filePath) async {
    try {
      // 检查文件扩展名
      if (!_fontRegex.hasMatch(filePath)) {
        return false;
      }

      final File file = File(filePath);
      if (!await file.exists()) {
        return false;
      }

      // 检查文件大小（不能为空，不能超过50MB）
      final FileStat stat = await file.stat();
      if (stat.size == 0 || stat.size > 50 * 1024 * 1024) {
        return false;
      }

      // 简单验证：读取文件头，检查是否是TrueType或OpenType字体
      final RandomAccessFile randomAccessFile = await file.open();
      final List<int> header = await randomAccessFile.read(4);
      await randomAccessFile.close();

      // TrueType: 0x00010000 或 'true'
      // OpenType: 'OTTO'
      if (header.isEmpty) {
        return false;
      }

      final String headerStr = String.fromCharCodes(header);
      return headerStr == 'OTTO' ||
          headerStr == 'true' ||
          (header[0] == 0x00 &&
              header[1] == 0x01 &&
              header[2] == 0x00 &&
              header[3] == 0x00);
    } catch (e) {
      return false;
    }
  }

  /// 获取字体预览文本
  String getPreviewText(String language) {
    return _defaultPreviewTexts[language] ?? _defaultPreviewTexts['zh']!;
  }

  /// 批量加载字体
  Future<void> loadAllCustomFonts() async {
    final List<FontInfo> customFonts = await getCustomFonts();
    for (final FontInfo font in customFonts) {
      if (font.filePath != null) {
        await loadFont(font.filePath!, font.family);
      }
    }
  }

  /// 清除字体缓存
  void clearCache() {
    _loadedFonts.clear();
  }
}
