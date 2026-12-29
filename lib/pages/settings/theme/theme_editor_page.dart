import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';
import 'package:legado_ios/pages/settings/theme/theme_preview_dialog.dart';

/// Theme editor page for creating and editing custom themes
class ThemeEditorPage extends StatefulWidget {
  final CustomTheme? themeToEdit;

  const ThemeEditorPage({super.key, this.themeToEdit});

  @override
  State<ThemeEditorPage> createState() => _ThemeEditorPageState();
}

class _ThemeEditorPageState extends State<ThemeEditorPage> {
  late TextEditingController _nameController;
  late TextEditingController _descriptionController;

  late bool _isDark;
  late ThemeCategory _category;

  // Store palettes by brightness so changing the primary mode never relabels
  // either palette or discards edits made before switching.
  ThemeColors? _lightColors;
  ThemeColors? _darkColors;

  ThemeColors get _colors => _isDark
      ? _darkColors ?? ThemePresets.defaultDark.colors
      : _lightColors ?? ThemePresets.defaultLight.colors;

  void _setColors(ThemeColors colors) {
    setState(() {
      if (_isDark) {
        _darkColors = colors;
      } else {
        _lightColors = colors;
      }
    });
  }

  // Typography
  late double _fontScale;
  late double _lineHeight;

  // Spacing
  late double _borderRadius;
  late double _cardElevation;

  // Effects
  late bool _enableAnimations;
  late bool _enableShadows;
  bool _saving = false;
  late final Record _original;

  Record get _draft => (
    _nameController.text,
    _descriptionController.text,
    _isDark,
    _category,
    _lightColors,
    _darkColors,
    _fontScale,
    _lineHeight,
    _borderRadius,
    _cardElevation,
    _enableAnimations,
    _enableShadows,
  );

  @override
  void initState() {
    super.initState();
    _initializeFromTheme();
    _original = _draft;
  }

  void _initializeFromTheme() {
    final theme = widget.themeToEdit;

    _nameController = TextEditingController(text: theme?.name ?? '');
    _descriptionController = TextEditingController(
      text: theme?.description ?? '',
    );

    _isDark = theme?.isDark ?? false;
    _category = theme?.category ?? ThemeCategory.custom;

    if (theme == null) {
      _lightColors = _newLightPalette();
    } else {
      _lightColors = theme.isDark ? theme.alternateColors : theme.colors;
      _darkColors = theme.isDark ? theme.colors : theme.alternateColors;
    }

    _fontScale = theme?.typography.fontScale ?? 1.0;
    _lineHeight = theme?.typography.lineHeight ?? 1.5;

    _borderRadius = theme?.spacing.borderRadius ?? 8.0;
    _cardElevation = theme?.spacing.cardElevation ?? 2.0;

    _enableAnimations = theme?.effects.enableAnimations ?? true;
    _enableShadows = theme?.effects.enableShadows ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final savedElevation = widget.themeToEdit?.spacing.cardElevation ?? 0.0;
    final maxCardElevation = savedElevation > 8.0 ? savedElevation : 8.0;

    return PopScope(
      canPop: !_saving && _draft == _original,
      onPopInvokedWithResult: (didPop, result) async {
        if (!didPop && !_saving) {
          await confirmDiscardAndPop(context, '未保存的主题修改将丢失。');
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.themeToEdit == null ? '创建主题' : '编辑主题'),
          actions: [
            TextButton(
              onPressed: _saving ? null : _saveTheme,
              child: const Text(
                '保存',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Basic info
            _buildSection('基本信息', [
              TextField(
                controller: _nameController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '主题名称',
                  hintText: '输入主题名称',
                ),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _descriptionController,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: '主题描述',
                  hintText: '输入主题描述（可选）',
                ),
                maxLines: 2,
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                title: const Text('深色主题'),
                value: _isDark,
                onChanged: (value) => setState(() => _isDark = value),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<ThemeCategory>(
                initialValue: _category,
                isExpanded: true,
                itemHeight: null,
                decoration: const InputDecoration(labelText: '主题分类'),
                items: ThemeCategory.values.map((category) {
                  return DropdownMenuItem(
                    value: category,
                    child: Row(
                      children: [
                        Icon(category.icon, size: 20),
                        const SizedBox(width: 8),
                        Flexible(child: Text(category.displayName)),
                      ],
                    ),
                  );
                }).toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _category = value);
                  }
                },
              ),
            ]),

            const SizedBox(height: 24),

            // Colors
            _buildSection('颜色配置', [
              _buildColorTile('主色调', _colors.primary, (color) {
                if (color == _colors.primary) return;
                _setColors(
                  _colors.copyWith(
                    primary: color,
                    primaryVariant: _adjustBrightness(color, -0.2),
                    onPrimary: _getContrastColor(color),
                  ),
                );
              }),
              _buildColorTile('辅助色', _colors.secondary, (color) {
                if (color == _colors.secondary) return;
                _setColors(
                  _colors.copyWith(
                    secondary: color,
                    secondaryVariant: _adjustBrightness(color, -0.2),
                    onSecondary: _getContrastColor(color),
                  ),
                );
              }),
              _buildColorTile('背景色', _colors.background, (color) {
                if (color == _colors.background) return;
                _setColors(
                  _colors.copyWith(
                    background: color,
                    onBackground: _getContrastColor(color),
                  ),
                );
              }),
              _buildColorTile('表面色', _colors.surface, (color) {
                if (color == _colors.surface) return;
                _setColors(
                  _colors.copyWith(
                    surface: color,
                    onSurface: _getContrastColor(color),
                  ),
                );
              }),
              _buildColorTile('错误色', _colors.error, (color) {
                if (color == _colors.error) return;
                _setColors(
                  _colors.copyWith(
                    error: color,
                    onError: _getContrastColor(color),
                  ),
                );
              }),
            ]),

            const SizedBox(height: 24),

            // Typography
            _buildSection('字体设置', [
              ListTile(
                title: const Text('字体缩放'),
                subtitle: Slider(
                  value: _fontScale,
                  min: 0.5,
                  max: 2.0,
                  divisions: 30,
                  label: '${_fontScale.toStringAsFixed(2)}x',
                  onChanged: (value) => setState(() => _fontScale = value),
                ),
              ),
              ListTile(
                title: const Text('行高'),
                subtitle: Slider(
                  value: _lineHeight,
                  min: 1.0,
                  max: 2.5,
                  divisions: 30,
                  label: _lineHeight.toStringAsFixed(1),
                  onChanged: (value) => setState(() => _lineHeight = value),
                ),
              ),
            ]),

            const SizedBox(height: 24),

            // Spacing
            _buildSection('间距设置', [
              ListTile(
                title: const Text('圆角半径'),
                subtitle: Slider(
                  value: _borderRadius,
                  min: 0,
                  max: 32,
                  divisions: 16,
                  label: '${_borderRadius.toInt()}px',
                  onChanged: (value) => setState(() => _borderRadius = value),
                ),
              ),
              ListTile(
                title: const Text('卡片阴影'),
                subtitle: Slider(
                  value: _cardElevation.clamp(0.0, maxCardElevation),
                  min: 0,
                  max: maxCardElevation,
                  divisions: 16,
                  label: _cardElevation.toStringAsFixed(1),
                  onChanged: (value) => setState(() => _cardElevation = value),
                ),
              ),
            ]),

            const SizedBox(height: 24),

            // Effects
            _buildSection('视觉效果', [
              SwitchListTile(
                title: const Text('启用动画'),
                value: _enableAnimations,
                onChanged: (value) => setState(() => _enableAnimations = value),
              ),
              SwitchListTile(
                title: const Text('启用阴影'),
                value: _enableShadows,
                onChanged: (value) => setState(() => _enableShadows = value),
              ),
            ]),

            const SizedBox(height: 32),

            // Preview button
            ElevatedButton.icon(
              onPressed: _saving ? null : _previewTheme,
              icon: const Icon(Icons.visibility),
              label: const Text('预览主题'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSection(String title, List<Widget> children) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(children: children),
          ),
        ),
      ],
    );
  }

  Widget _buildColorTile(
    String label,
    Color color,
    Function(Color) onColorChanged,
  ) {
    return ListTile(
      title: Text(label),
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.grey),
        ),
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => _pickColor(label, color, onColorChanged),
    );
  }

  void _pickColor(
    String label,
    Color currentColor,
    Function(Color) onColorChanged,
  ) {
    Color pickerColor = currentColor;

    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('选择$label'),
        content: SingleChildScrollView(
          child: ColorPicker(
            pickerColor: pickerColor,
            onColorChanged: (color) => pickerColor = color,
            pickerAreaHeightPercent: 0.8,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () {
              onColorChanged(pickerColor);
              Navigator.pop(context);
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  ThemeColors _newLightPalette() {
    const primary = Color(0xFF2196F3);
    const secondary = Color(0xFF03DAC6);
    const background = Color(0xFFFFFFFF);
    const error = Color(0xFFB00020);
    return ThemeColors(
      primary: primary,
      primaryVariant: _adjustBrightness(primary, -0.2),
      secondary: secondary,
      secondaryVariant: _adjustBrightness(secondary, -0.2),
      background: background,
      surface: background,
      error: error,
      onPrimary: _getContrastColor(primary),
      onSecondary: _getContrastColor(secondary),
      onBackground: _getContrastColor(background),
      onSurface: _getContrastColor(background),
      onError: _getContrastColor(error),
    );
  }

  CustomTheme _buildTheme() {
    final original = widget.themeToEdit;
    final now = DateTime.now();
    final description = _descriptionController.text;
    return CustomTheme(
      id: original?.id ?? 'custom_${now.millisecondsSinceEpoch}',
      name: _nameController.text.isEmpty ? '未命名主题' : _nameController.text,
      description: description == (original?.description ?? '')
          ? original?.description
          : description.isEmpty
          ? null
          : description,
      isDark: _isDark,
      category: _category,
      colors: _colors,
      alternateColors: _isDark ? _lightColors : _darkColors,
      typography: (original?.typography ?? const ThemeTypography()).copyWith(
        fontScale: _fontScale,
        lineHeight: _lineHeight,
      ),
      spacing: (original?.spacing ?? const ThemeSpacing()).copyWith(
        borderRadius: _borderRadius,
        cardElevation: _cardElevation,
      ),
      effects: (original?.effects ?? const ThemeEffects()).copyWith(
        enableAnimations: _enableAnimations,
        enableShadows: _enableShadows,
      ),
      createdAt: original?.createdAt ?? now,
      updatedAt: now,
      author: original?.author,
      version: original?.version ?? '1.0.0',
    );
  }

  Color _getContrastColor(Color color) =>
      ThemeBuilderService.contrastingForeground(color);

  Color _adjustBrightness(Color color, double amount) {
    final hsl = HSLColor.fromColor(color);
    return hsl
        .withLightness((hsl.lightness + amount).clamp(0.0, 1.0))
        .toColor();
  }

  void _previewTheme() {
    final preview = _buildTheme();
    showDialog<void>(
      context: context,
      builder: (_) => ThemePreviewDialog(theme: preview),
    );
  }

  Future<void> _saveTheme() async {
    if (_saving) return;
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入主题名称')));
      return;
    }

    final theme = _buildTheme();
    final errors = theme.validate();

    if (errors.isNotEmpty) {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('主题配置错误'),
          content: Text(errors.join('\n')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      return;
    }

    final themeProvider = context.read<ThemeProvider>();
    setState(() => _saving = true);
    try {
      if (widget.themeToEdit != null) {
        await themeProvider.updateCustomTheme(widget.themeToEdit!.id, theme);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('主题已更新')));
        }
      } else {
        await themeProvider.addCustomTheme(theme);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('主题已创建')));
        }
      }

      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
        setState(() => _saving = false);
      }
    }
  }
}
