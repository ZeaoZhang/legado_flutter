import 'package:flutter/cupertino.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

class ThemeEditorScreen extends StatefulWidget {
  final CustomTheme? existingTheme;

  const ThemeEditorScreen({super.key, this.existingTheme});

  @override
  State<ThemeEditorScreen> createState() => _ThemeEditorScreenState();
}

class _ThemeEditorScreenState extends State<ThemeEditorScreen> {
  late String _id;
  late TextEditingController _nameController;
  late bool _isDark;
  late Color _primary;
  late Color _accent;
  late Color _background;
  late Color _surface;
  late double _fontScale;
  late double _lineHeight;

  // Base theme to keep other properties (spacing, effects)
  late CustomTheme _baseTheme;

  @override
  void initState() {
    super.initState();

    if (widget.existingTheme != null) {
      _baseTheme = widget.existingTheme!;
      _id = _baseTheme.id;
      _nameController = TextEditingController(text: _baseTheme.name);
      _isDark = _baseTheme.isDark;
      _primary = _baseTheme.colors.primary;
      _accent = _baseTheme.colors.secondary;
      _background = _baseTheme.colors.background;
      _surface = _baseTheme.colors.surface;
      _fontScale = _baseTheme.typography.fontScale;
      _lineHeight = _baseTheme.typography.lineHeight;
    } else {
      // New theme based on default light
      _baseTheme = ThemePresets.defaultLight;
      _id = 'custom_${DateTime.now().millisecondsSinceEpoch}';
      _nameController = TextEditingController(text: '');
      _isDark = false;
      _primary = const Color(0xFF007AFF);
      _accent = const Color(0xFF34C759);
      _background = const Color(0xFFF2F2F7);
      _surface = const Color(0xFFFFFFFF);
      _fontScale = 1.0;
      _lineHeight = 1.5;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  /// Calculates the best contrast color (black or white) for a given background
  Color _getContrastColor(Color color) {
    return color.computeLuminance() > 0.5 ? Colors.black : Colors.white;
  }

  void _saveTheme() {
    if (_nameController.text.trim().isEmpty) {
      showCupertinoDialog(
        context: context,
        builder: (ctx) => CupertinoAlertDialog(
          title: const Text('提示'),
          content: const Text('请输入主题名称'),
          actions: [
            CupertinoDialogAction(
              child: const Text('确定'),
              onPressed: () => Navigator.pop(ctx),
            ),
          ],
        ),
      );
      return;
    }

    // Build the new theme object
    final onPrimary = _getContrastColor(_primary);
    final onBackground = _getContrastColor(_background);
    final onSurface = _getContrastColor(_surface);
    final onAccent = _getContrastColor(_accent);

    final newColors = _baseTheme.colors.copyWith(
      primary: _primary,
      onPrimary: onPrimary,
      secondary: _accent,
      onSecondary: onAccent,
      background: _background,
      onBackground: onBackground,
      surface: _surface,
      onSurface: onSurface,
      // Update variants slightly
      primaryVariant: _primary, // Simplified for now
      secondaryVariant: _accent,
      // Ensure error colors are readable if background changed drastically,
      // but usually error color is constant. We'll leave it from base.
    );

    final newTypography = _baseTheme.typography.copyWith(
      fontScale: _fontScale,
      lineHeight: _lineHeight,
    );

    final newTheme = _baseTheme.copyWith(
      id: _id,
      name: _nameController.text.trim(),
      isDark: _isDark,
      category: ThemeCategory.custom,
      isPreset: false,
      colors: newColors,
      typography: newTypography,
      updatedAt: DateTime.now(),
    );

    // Save via provider
    final provider = context.read<ThemeProvider>();
    if (widget.existingTheme != null) {
      provider.updateCustomTheme(_id, newTheme);
    } else {
      provider.addCustomTheme(newTheme);
    }

    Navigator.pop(context);
  }

  void _showColorPicker(
    String title,
    Color current,
    ValueChanged<Color> onChanged,
  ) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) {
        final panelHeight = ResponsiveUtils.resolvePanelHeight(
          context,
          factor: 0.62,
          minHeight: 360,
          maxHeight: 560,
        );
        // iOS style container for the picker
        return Container(
          height: panelHeight,
          color: CupertinoColors.systemBackground.resolveFrom(context),
          child: SafeArea(
            top: false,
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CupertinoButton(
                      child: const Text('取消'),
                      onPressed: () => Navigator.pop(context),
                    ),
                    Text(
                      title,
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    CupertinoButton(
                      child: const Text('确定'),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Expanded(
                  child: Material(
                    child: ColorPicker(
                      pickerColor: current,
                      onColorChanged: onChanged,
                      enableAlpha: false,
                      displayThumbColor: true,
                      pickerAreaHeightPercent: 0.7,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: Text(widget.existingTheme != null ? '编辑主题' : '创建主题'),
            leading: iosNavigationBackButton(context),
            backgroundColor: backgroundColor,
            border: null,
            trailing: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: _saveTheme,
              child: const Text('保存'),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 32.0),
              child: Column(
                children: [
                  // 1. Basic Info
                  IOSGroupedList(
                    header: '基本信息',
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 8,
                        ),
                        child: CupertinoTextField(
                          controller: _nameController,
                          placeholder: '主题名称',
                          placeholderStyle: TextStyle(
                            color: Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          decoration: null,
                          style: TextStyle(
                            color: isDarkMode ? Colors.white : Colors.black,
                          ),
                        ),
                      ),
                      _buildIosListDivider(context),
                      IOSListTile(
                        title: '深色模式',
                        trailing: Semantics(
                          label: '深色模式',
                          child: CupertinoSwitch(
                            value: _isDark,
                            onChanged: (v) => setState(() => _isDark = v),
                          ),
                        ),
                      ),
                    ],
                  ),

                  // 2. Preview
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 8,
                    ),
                    child: Text(
                      '预览',
                      style: TextStyle(
                        fontSize: 13,
                        color: isDarkMode ? Colors.white60 : tokens.systemGray,
                      ),
                    ),
                  ),
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 16),
                    height: 180,
                    decoration: BoxDecoration(
                      color: _background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: Colors.grey.withValues(alpha: 0.2),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Stack(
                      children: [
                        // App Bar simulation
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 50,
                          child: Container(
                            decoration: BoxDecoration(
                              color: _primary,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(12),
                              ),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            alignment: Alignment.centerLeft,
                            child: Text(
                              _nameController.text.isEmpty
                                  ? '预览标题'
                                  : _nameController.text,
                              style: TextStyle(
                                color: _getContrastColor(_primary),
                                fontSize: 18 * _fontScale,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                        // Content
                        Positioned(
                          top: 60,
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: _surface,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '示例文本 Title',
                                      style: TextStyle(
                                        color: _getContrastColor(_surface),
                                        fontSize: 16 * _fontScale,
                                        fontWeight: FontWeight.bold,
                                        height: _lineHeight,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      '这是一段正文内容的预览。您可以调整字体大小和行高来查看效果。',
                                      style: TextStyle(
                                        color: _getContrastColor(
                                          _surface,
                                        ).withValues(alpha: 0.8),
                                        fontSize: 14 * _fontScale,
                                        height: _lineHeight,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 8,
                                    ),
                                    decoration: BoxDecoration(
                                      color: _accent,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: Text(
                                      '按钮',
                                      style: TextStyle(
                                        color: _getContrastColor(_accent),
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Colors
                  IOSGroupedList(
                    header: '颜色设置',
                    children: [
                      _buildColorTile(
                        '主色调 (Primary)',
                        _primary,
                        (c) => setState(() => _primary = c),
                      ),
                      _buildIosListDivider(context),
                      _buildColorTile(
                        '背景色 (Background)',
                        _background,
                        (c) => setState(() => _background = c),
                      ),
                      _buildIosListDivider(context),
                      _buildColorTile(
                        '卡片色 (Surface)',
                        _surface,
                        (c) => setState(() => _surface = c),
                      ),
                      _buildIosListDivider(context),
                      _buildColorTile(
                        '强调色 (Accent)',
                        _accent,
                        (c) => setState(() => _accent = c),
                      ),
                    ],
                  ),

                  // 4. Typography
                  IOSGroupedList(
                    header: '字体排版',
                    children: [
                      _buildSliderTile(
                        context,
                        '字体缩放',
                        '${(_fontScale * 100).toInt()}%',
                        _fontScale,
                        0.5,
                        1.5,
                        20,
                        (v) => setState(() => _fontScale = v),
                      ),
                      _buildIosListDivider(context),
                      _buildSliderTile(
                        context,
                        '行高',
                        _lineHeight.toStringAsFixed(1),
                        _lineHeight,
                        1.0,
                        2.5,
                        15,
                        (v) => setState(() => _lineHeight = v),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildColorTile(
    String title,
    Color color,
    ValueChanged<Color> onChanged,
  ) {
    return IOSListTile(
      title: title,
      onTap: () => _showColorPicker(title, color, onChanged),
      trailing: Container(
        width: 32,
        height: 32,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(16), // Circle
          border: Border.all(color: Colors.grey.withValues(alpha: 0.3)),
        ),
      ),
    );
  }

  Widget _buildIosListDivider(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    return Container(
      height: 0.5,
      margin: const EdgeInsets.only(left: 16),
      color: tokens.separator,
    );
  }

  Widget _buildSliderTile(
    BuildContext context,
    String title,
    String valueDisplay,
    double value,
    double min,
    double max,
    int divisions,
    ValueChanged<double> onChanged,
  ) {
    final isDarkMode = Theme.of(context).brightness == Brightness.dark;
    final tokens = AppColorTokens.of(context);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                title,
                style: TextStyle(
                  fontSize: 16,
                  color: isDarkMode ? Colors.white : Colors.black,
                ),
              ),
              Text(
                valueDisplay,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                  color: tokens.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: CupertinoSlider(
              value: value,
              min: min,
              max: max,
              divisions: divisions,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
