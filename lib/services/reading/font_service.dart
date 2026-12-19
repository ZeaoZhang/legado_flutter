import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/utils/logger.dart';

/// 字体类型
enum FontType {
  system, // 系统字体
  asset, // 应用内置字体
  external, // 外部导入字体
}

/// 字体信息
class FontInfo {
  final String name;
  final String displayName;
  final String? family;
  final String? path;
  final FontType type;
  final int? size;
  final DateTime? addedTime;
  final bool isDefault;

  const FontInfo({
    required this.name,
    required this.displayName,
    this.family,
    this.path,
    required this.type,
    this.size,
    this.addedTime,
    this.isDefault = false,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'displayName': displayName,
    'family': family,
    'path': path,
    'type': type.name,
    'size': size,
    'addedTime': addedTime?.millisecondsSinceEpoch,
    'isDefault': isDefault,
  };

  factory FontInfo.fromJson(Map<String, dynamic> json) => FontInfo(
    name: json['name'],
    displayName: json['displayName'],
    family: json['family'],
    path: json['path'],
    type: FontType.values.firstWhere((e) => e.name == json['type']),
    size: json['size'],
    addedTime: json['addedTime'] != null
        ? DateTime.fromMillisecondsSinceEpoch(json['addedTime'])
        : null,
    isDefault: json['isDefault'] ?? false,
  );

  FontInfo copyWith({
    String? name,
    String? displayName,
    String? family,
    String? path,
    FontType? type,
    int? size,
    DateTime? addedTime,
    bool? isDefault,
  }) {
    return FontInfo(
      name: name ?? this.name,
      displayName: displayName ?? this.displayName,
      family: family ?? this.family,
      path: path ?? this.path,
      type: type ?? this.type,
      size: size ?? this.size,
      addedTime: addedTime ?? this.addedTime,
      isDefault: isDefault ?? this.isDefault,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is FontInfo && other.name == name;
  }

  @override
  int get hashCode => name.hashCode;
}

/// 字体管理服务
class FontService {
  static FontService? _instance;

  // SharedPreferences 存储键
  static const String _keyFonts = 'font_service_fonts';
  static const String _keyCurrentFont = 'font_service_current_font';

  final Map<String, FontInfo> _fonts = {};
  final StreamController<List<FontInfo>> _fontsController =
      StreamController.broadcast();

  late Directory _fontDirectory;
  String? _currentFontName;

  // 系统预置字体
  static const List<FontInfo> _systemFonts = [
    FontInfo(
      name: 'system_default',
      displayName: '系统默认',
      type: FontType.system,
      isDefault: true,
    ),
    FontInfo(
      name: 'system_serif',
      displayName: '系统衬线',
      family: 'serif',
      type: FontType.system,
    ),
    FontInfo(
      name: 'system_monospace',
      displayName: '系统等宽',
      family: 'monospace',
      type: FontType.system,
    ),
  ];

  static FontService get instance {
    _instance ??= FontService._();
    return _instance!;
  }

  FontService._() {
    _initializeFonts();
  }

  /// 字体列表变化流
  Stream<List<FontInfo>> get fontsStream => _fontsController.stream;

  /// 当前使用的字体
  String? get currentFontName => _currentFontName;

  /// 获取所有字体
  List<FontInfo> getAllFonts() {
    final fonts = _fonts.values.toList();
    fonts.sort((a, b) {
      // 系统字体排在前面
      if (a.type == FontType.system && b.type != FontType.system) return -1;
      if (a.type != FontType.system && b.type == FontType.system) return 1;

      // 默认字体排在最前面
      if (a.isDefault && !b.isDefault) return -1;
      if (!a.isDefault && b.isDefault) return 1;

      // 按添加时间排序
      if (a.addedTime != null && b.addedTime != null) {
        return b.addedTime!.compareTo(a.addedTime!);
      }

      return a.displayName.compareTo(b.displayName);
    });

    return fonts;
  }

  /// 根据类型获取字体
  List<FontInfo> getFontsByType(FontType type) {
    return _fonts.values.where((font) => font.type == type).toList();
  }

  /// 获取字体信息
  FontInfo? getFontInfo(String name) {
    return _fonts[name];
  }

  /// 获取当前字体信息
  FontInfo? getCurrentFontInfo() {
    if (_currentFontName == null) return null;
    return _fonts[_currentFontName];
  }

  /// 设置当前字体
  Future<bool> setCurrentFont(String fontName) async {
    final font = _fonts[fontName];
    if (font == null) {
      AppLogger.instance.debug('[FontService] 字体不存在: $fontName');
      return false;
    }

    try {
      _currentFontName = fontName;
      await _saveCurrentFont();
      _notifyFontsChanged();

      AppLogger.instance.debug('[FontService] 设置当前字体: ${font.displayName}');
      return true;
    } catch (e) {
      AppLogger.instance.error('[FontService] 设置字体失败: $e');
      return false;
    }
  }

  /// 从资源添加字体
  Future<bool> addAssetFont(
    String assetPath,
    String displayName, {
    String? fontFamily,
  }) async {
    try {
      final fontName = 'asset_${assetPath.split('/').last.split('.').first}';

      if (_fonts.containsKey(fontName)) {
        AppLogger.instance.debug('[FontService] 字体已存在: $fontName');
        return false;
      }

      final fontInfo = FontInfo(
        name: fontName,
        displayName: displayName,
        family: fontFamily,
        path: assetPath,
        type: FontType.asset,
        addedTime: DateTime.now(),
      );

      _fonts[fontName] = fontInfo;
      await _saveFonts();
      _notifyFontsChanged();

      AppLogger.instance.debug('[FontService] 添加资源字体成功: $displayName');
      return true;
    } catch (e) {
      AppLogger.instance.error('[FontService] 添加资源字体失败: $e');
      return false;
    }
  }

  /// 从文件添加字体
  Future<String?> addExternalFont(
    String filePath,
    String displayName, {
    String? fontFamily,
  }) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) {
        AppLogger.instance.debug('[FontService] 字体文件不存在: $filePath');
        return null;
      }

      final fileName = filePath.split('/').last;
      final fontName =
          'external_${fileName.split('.').first}_${DateTime.now().millisecondsSinceEpoch}';
      final targetPath = '${_fontDirectory.path}/$fileName';

      // 复制字体文件到应用目录
      await file.copy(targetPath);

      final fontInfo = FontInfo(
        name: fontName,
        displayName: displayName,
        family: fontFamily,
        path: targetPath,
        type: FontType.external,
        size: await file.length(),
        addedTime: DateTime.now(),
      );

      _fonts[fontName] = fontInfo;
      await _saveFonts();
      _notifyFontsChanged();

      AppLogger.instance.debug('[FontService] 添加外部字体成功: $displayName');
      return fontName;
    } catch (e) {
      AppLogger.instance.error('[FontService] 添加外部字体失败: $e');
      return null;
    }
  }

  /// 从字节数据添加字体
  Future<String?> addFontFromBytes(
    Uint8List fontBytes,
    String fileName,
    String displayName, {
    String? fontFamily,
  }) async {
    try {
      final fontName =
          'external_${fileName.split('.').first}_${DateTime.now().millisecondsSinceEpoch}';
      final targetPath = '${_fontDirectory.path}/$fileName';

      // 保存字体文件
      final file = File(targetPath);
      await file.writeAsBytes(fontBytes);

      final fontInfo = FontInfo(
        name: fontName,
        displayName: displayName,
        family: fontFamily,
        path: targetPath,
        type: FontType.external,
        size: fontBytes.length,
        addedTime: DateTime.now(),
      );

      _fonts[fontName] = fontInfo;
      await _saveFonts();
      _notifyFontsChanged();

      AppLogger.instance.debug('[FontService] 从字节数据添加字体成功: $displayName');
      return fontName;
    } catch (e) {
      AppLogger.instance.error('[FontService] 从字节数据添加字体失败: $e');
      return null;
    }
  }

  /// 删除字体
  Future<bool> deleteFont(String fontName) async {
    try {
      final font = _fonts[fontName];
      if (font == null) {
        AppLogger.instance.debug('[FontService] 字体不存在: $fontName');
        return false;
      }

      // 不能删除系统字体
      if (font.type == FontType.system) {
        AppLogger.instance.debug('[FontService] 不能删除系统字体: $fontName');
        return false;
      }

      // 如果是外部字体，删除文件
      if (font.type == FontType.external && font.path != null) {
        final file = File(font.path!);
        if (await file.exists()) {
          await file.delete();
        }
      }

      _fonts.remove(fontName);

      // 如果删除的是当前字体，重置为默认字体
      if (_currentFontName == fontName) {
        _currentFontName = 'system_default';
        await _saveCurrentFont();
      }

      await _saveFonts();
      _notifyFontsChanged();

      AppLogger.instance.debug('[FontService] 删除字体成功: ${font.displayName}');
      return true;
    } catch (e) {
      AppLogger.instance.error('[FontService] 删除字体失败: $e');
      return false;
    }
  }

  /// 批量删除字体
  Future<int> deleteFonts(List<String> fontNames) async {
    int deletedCount = 0;

    for (final fontName in fontNames) {
      if (await deleteFont(fontName)) {
        deletedCount++;
      }
    }

    return deletedCount;
  }

  /// 获取字体文件大小统计
  Map<String, dynamic> getFontStats() {
    final externalFonts = getFontsByType(FontType.external);
    final totalSize = externalFonts.fold<int>(
      0,
      (sum, font) => sum + (font.size ?? 0),
    );

    return {
      'totalFonts': _fonts.length,
      'systemFonts': getFontsByType(FontType.system).length,
      'assetFonts': getFontsByType(FontType.asset).length,
      'externalFonts': externalFonts.length,
      'totalSize': totalSize,
      'averageSize': externalFonts.isNotEmpty
          ? (totalSize / externalFonts.length).round()
          : 0,
    };
  }

  /// 导出字体配置
  String exportFontConfig() {
    final exportData = {
      'version': '1.0',
      'exportTime': DateTime.now().millisecondsSinceEpoch,
      'currentFont': _currentFontName,
      'fonts': _fonts.values
          .where((font) => font.type != FontType.external) // 不导出外部字体文件
          .map((font) => font.toJson())
          .toList(),
    };

    return jsonEncode(exportData);
  }

  /// 导入字体配置
  Future<Map<String, dynamic>> importFontConfig(String jsonData) async {
    try {
      final data = jsonDecode(jsonData) as Map<String, dynamic>;
      final fontsData = data['fonts'] as List<dynamic>;
      final currentFont = data['currentFont'] as String?;

      int importedCount = 0;
      int skippedCount = 0;
      int failedCount = 0;

      for (final fontData in fontsData) {
        try {
          final fontInfo = FontInfo.fromJson(fontData as Map<String, dynamic>);

          // 跳过系统字体和已存在的字体
          if (fontInfo.type == FontType.system ||
              _fonts.containsKey(fontInfo.name)) {
            skippedCount++;
            continue;
          }

          _fonts[fontInfo.name] = fontInfo;
          importedCount++;
        } catch (e) {
          failedCount++;
          AppLogger.instance.error('[FontService] 导入字体配置失败: $e');
        }
      }

      // 设置当前字体
      if (currentFont != null && _fonts.containsKey(currentFont)) {
        _currentFontName = currentFont;
        await _saveCurrentFont();
      }

      if (importedCount > 0) {
        await _saveFonts();
        _notifyFontsChanged();
      }

      return {
        'success': true,
        'imported': importedCount,
        'skipped': skippedCount,
        'failed': failedCount,
        'total': fontsData.length,
      };
    } catch (e) {
      AppLogger.instance.error('[FontService] 导入字体配置失败: $e');
      return {
        'success': false,
        'error': e.toString(),
        'imported': 0,
        'skipped': 0,
        'failed': 0,
        'total': 0,
      };
    }
  }

  /// 检查字体文件是否有效
  Future<bool> validateFontFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return false;

      final bytes = await file.readAsBytes();
      if (bytes.length < 12) return false;

      // 检查字体文件头部标识
      final header = bytes.sublist(0, 4);

      // TTF字体: 0x00010000 or 0x74727565 (true)
      // OTF字体: 0x4F54544F (OTTO)
      // WOFF字体: 0x774F4646 (wOFF)
      if ((header[0] == 0x00 &&
              header[1] == 0x01 &&
              header[2] == 0x00 &&
              header[3] == 0x00) ||
          (header[0] == 0x74 &&
              header[1] == 0x72 &&
              header[2] == 0x75 &&
              header[3] == 0x65) ||
          (header[0] == 0x4F &&
              header[1] == 0x54 &&
              header[2] == 0x54 &&
              header[3] == 0x4F) ||
          (header[0] == 0x77 &&
              header[1] == 0x4F &&
              header[2] == 0x46 &&
              header[3] == 0x46)) {
        return true;
      }

      return false;
    } catch (e) {
      AppLogger.instance.error('[FontService] 验证字体文件失败: $e');
      return false;
    }
  }

  /// 清理无效字体
  Future<int> cleanupInvalidFonts() async {
    final invalidFonts = <String>[];

    for (final entry in _fonts.entries) {
      final font = entry.value;
      if (font.type == FontType.external && font.path != null) {
        final file = File(font.path!);
        if (!await file.exists()) {
          invalidFonts.add(entry.key);
        }
      }
    }

    return await deleteFonts(invalidFonts);
  }

  /// 初始化字体系统
  Future<void> _initializeFonts() async {
    try {
      // 创建字体目录
      final appDir = await getApplicationDocumentsDirectory();
      _fontDirectory = Directory('${appDir.path}/fonts');
      if (!await _fontDirectory.exists()) {
        await _fontDirectory.create(recursive: true);
      }

      // 添加系统字体
      for (final font in _systemFonts) {
        _fonts[font.name] = font;
      }

      // 加载用户字体
      await _loadFonts();
      await _loadCurrentFont();

      _notifyFontsChanged();
      AppLogger.instance.debug('[FontService] 字体服务初始化完成');
    } catch (e) {
      AppLogger.instance.error('[FontService] 字体服务初始化失败: $e');
    }
  }

  /// 加载字体数据
  Future<void> _loadFonts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final fontsJson = prefs.getString(_keyFonts);
      if (fontsJson != null && fontsJson.isNotEmpty) {
        final List<dynamic> fontsList = jsonDecode(fontsJson);
        for (final fontData in fontsList) {
          try {
            final font = FontInfo.fromJson(fontData as Map<String, dynamic>);
            // 跳过系统字体，它们已经在初始化时添加
            if (font.type != FontType.system) {
              _fonts[font.name] = font;
            }
          } catch (e) {
            AppLogger.instance.error('[FontService] 解析字体数据失败: $e');
          }
        }
      }
      AppLogger.instance.debug('[FontService] 字体数据加载完成，共 ${_fonts.length} 个字体');
    } catch (e) {
      AppLogger.instance.error('[FontService] 加载字体数据失败: $e');
    }
  }

  /// 保存字体数据
  Future<void> _saveFonts() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      // 只保存非系统字体（外部导入的字体）
      final externalFonts = _fonts.values
          .where((font) => font.type != FontType.system)
          .map((font) => font.toJson())
          .toList();
      await prefs.setString(_keyFonts, jsonEncode(externalFonts));
      AppLogger.instance.debug(
        '[FontService] 字体数据保存完成，共 ${externalFonts.length} 个外部字体',
      );
    } catch (e) {
      AppLogger.instance.error('[FontService] 保存字体数据失败: $e');
    }
  }

  /// 加载当前字体配置
  Future<void> _loadCurrentFont() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final savedFontName = prefs.getString(_keyCurrentFont);
      if (savedFontName != null && _fonts.containsKey(savedFontName)) {
        _currentFontName = savedFontName;
      } else {
        _currentFontName = 'system_default';
      }
      AppLogger.instance.debug('[FontService] 当前字体加载完成: $_currentFontName');
    } catch (e) {
      AppLogger.instance.error('[FontService] 加载当前字体失败: $e');
      _currentFontName = 'system_default';
    }
  }

  /// 保存当前字体配置
  Future<void> _saveCurrentFont() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_currentFontName != null) {
        await prefs.setString(_keyCurrentFont, _currentFontName!);
      }
      AppLogger.instance.debug('[FontService] 当前字体保存完成: $_currentFontName');
    } catch (e) {
      AppLogger.instance.error('[FontService] 保存当前字体失败: $e');
    }
  }

  /// 通知字体数据变化
  void _notifyFontsChanged() {
    final fonts = getAllFonts();
    _fontsController.add(fonts);
  }

  /// 释放资源
  void dispose() {
    _fontsController.close();
  }
}
