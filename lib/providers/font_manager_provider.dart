import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:legado_ios/models/font_info.dart';
import 'package:legado_ios/services/font/font_manager_service.dart';

/// 字体管理Provider
class FontManagerProvider extends ChangeNotifier {
  FontManagerProvider() {
    _init();
  }

  /// 字体管理服务
  final FontManagerService _service = FontManagerService.instance;

  /// SharedPreferences键值
  static const String _keySelectedFontFamily = 'selected_font_family';
  static const String _keySelectedFontId = 'selected_font_id';

  /// 系统字体列表
  List<FontInfo> _systemFonts = <FontInfo>[];

  /// 内置字体列表
  List<FontInfo> _builtinFonts = <FontInfo>[];

  /// 自定义字体列表
  List<FontInfo> _customFonts = <FontInfo>[];

  /// 当前选中的字体族名
  String _selectedFontFamily = 'System';

  /// 当前选中的字体ID
  String _selectedFontId = 'system_default';

  /// 是否正在加载
  bool _isLoading = false;

  /// 获取系统字体列表
  List<FontInfo> get systemFonts => _systemFonts;

  /// 获取内置字体列表
  List<FontInfo> get builtinFonts => _builtinFonts;

  /// 获取自定义字体列表
  List<FontInfo> get customFonts => _customFonts;

  /// 获取所有字体列表
  List<FontInfo> get allFonts => <FontInfo>[
    ..._systemFonts,
    ..._builtinFonts,
    ..._customFonts,
  ];

  /// 获取当前选中的字体族名
  String get selectedFontFamily => _selectedFontFamily;

  /// 获取当前选中的字体ID
  String get selectedFontId => _selectedFontId;

  /// 获取是否正在加载
  bool get isLoading => _isLoading;

  /// 获取当前选中的字体信息
  FontInfo? get selectedFont {
    return allFonts.cast<FontInfo?>().firstWhere(
      (FontInfo? font) => font?.id == _selectedFontId,
      orElse: () => null,
    );
  }

  /// 初始化
  Future<void> _init() async {
    await _loadSelectedFont();
    await loadFonts();
  }

  /// 从SharedPreferences加载选中的字体
  Future<void> _loadSelectedFont() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      _selectedFontFamily = prefs.getString(_keySelectedFontFamily) ?? 'System';
      _selectedFontId = prefs.getString(_keySelectedFontId) ?? 'system_default';
    } catch (e) {
      // 使用默认值
      _selectedFontFamily = 'System';
      _selectedFontId = 'system_default';
    }
  }

  /// 保存选中的字体到SharedPreferences
  Future<void> _saveSelectedFont() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setString(_keySelectedFontFamily, _selectedFontFamily);
      await prefs.setString(_keySelectedFontId, _selectedFontId);
    } catch (e) {
      // 保存失败，忽略
    }
  }

  /// 加载所有字体
  Future<void> loadFonts() async {
    _isLoading = true;
    notifyListeners();

    try {
      // 并行加载所有类型的字体
      final List<dynamic> results = await Future.wait(<Future<dynamic>>[
        _service.getSystemFonts(),
        _service.getBuiltinFonts(),
        _service.getCustomFonts(),
      ]);

      _systemFonts = results[0] as List<FontInfo>;
      _builtinFonts = results[1] as List<FontInfo>;
      _customFonts = results[2] as List<FontInfo>;

      // 加载所有自定义字体到Flutter
      await _service.loadAllCustomFonts();
    } catch (e) {
      // 加载失败，使用空列表
      _systemFonts = <FontInfo>[];
      _builtinFonts = <FontInfo>[];
      _customFonts = <FontInfo>[];
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  /// 刷新字体列表
  Future<void> refreshFonts() async {
    await loadFonts();
  }

  /// 导入字体
  Future<bool> importFont(String filePath) async {
    try {
      final FontInfo? font = await _service.importFont(filePath);
      if (font != null) {
        _customFonts.add(font);
        // 按名称排序
        _customFonts.sort((FontInfo a, FontInfo b) => a.name.compareTo(b.name));
        notifyListeners();
        return true;
      }
      return false;
    } catch (e) {
      return false;
    }
  }

  /// 删除字体
  Future<bool> deleteFont(String fontId) async {
    try {
      final bool success = await _service.deleteCustomFont(fontId);
      if (success) {
        _customFonts.removeWhere((FontInfo f) => f.id == fontId);

        // 如果删除的是当前选中的字体，切换到默认字体
        if (_selectedFontId == fontId) {
          await selectFont('system_default', 'System');
        }

        notifyListeners();
      }
      return success;
    } catch (e) {
      return false;
    }
  }

  /// 选择字体
  Future<void> selectFont(String fontId, String fontFamily) async {
    _selectedFontId = fontId;
    _selectedFontFamily = fontFamily;
    await _saveSelectedFont();
    notifyListeners();
  }

  /// 根据字体信息选择字体
  Future<void> selectFontInfo(FontInfo font) async {
    await selectFont(font.id, font.family);
  }

  /// 搜索字体
  List<FontInfo> searchFonts(String query) {
    if (query.isEmpty) {
      return allFonts;
    }

    final String lowerQuery = query.toLowerCase();
    return allFonts.where((FontInfo font) {
      return font.name.toLowerCase().contains(lowerQuery) ||
          font.family.toLowerCase().contains(lowerQuery);
    }).toList();
  }

  /// 按类型过滤字体
  List<FontInfo> filterByType(FontType type) {
    return allFonts.where((FontInfo font) => font.type == type).toList();
  }

  /// 获取默认字体
  FontInfo getDefaultFont() {
    return _systemFonts.firstWhere(
      (FontInfo font) => font.isDefault,
      orElse: () => const FontInfo(
        id: 'system_default',
        name: '系统默认',
        family: 'System',
        type: FontType.system,
        isDefault: true,
      ),
    );
  }

  /// 清除缓存
  void clearCache() {
    _service.clearCache();
  }

  @override
  void dispose() {
    clearCache();
    super.dispose();
  }
}
