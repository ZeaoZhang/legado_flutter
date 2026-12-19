import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/models/theme_config.dart';
import 'package:legado_ios/services/theme/theme_service.dart';

class ThemeCustomizationScreen extends StatefulWidget {
  final ThemeConfig? initialTheme;

  const ThemeCustomizationScreen({super.key, this.initialTheme});

  @override
  State<ThemeCustomizationScreen> createState() =>
      _ThemeCustomizationScreenState();
}

class _ThemeCustomizationScreenState extends State<ThemeCustomizationScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  late ThemeConfig _currentTheme;
  final _formKey = GlobalKey<FormState>();

  // Form controllers
  final _themeNameController = TextEditingController();
  final _primaryColorController = TextEditingController();
  final _accentColorController = TextEditingController();
  final _backgroundColorController = TextEditingController();
  final _bottomBackgroundController = TextEditingController();
  final _statusBarColorController = TextEditingController();
  final _navigationBarColorController = TextEditingController();
  final _textColorController = TextEditingController();
  final _secondaryTextColorController = TextEditingController();
  final _dividerColorController = TextEditingController();
  final _customCssController = TextEditingController();
  final _backgroundImageController = TextEditingController();

  bool _isNightTheme = false;
  bool _enableCustomCss = false;
  bool _enableAnimations = true;
  int _backgroundBlur = 0;
  double _cornerRadius = 8.0;
  double _shadowElevation = 2.0;
  double _fontScale = 1.0;
  int _animationDuration = 300;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);

    if (widget.initialTheme != null) {
      _currentTheme = widget.initialTheme!;
      _loadThemeData();
    } else {
      _currentTheme = ThemeConfig(
        themeName: '新主题',
        isNightTheme: false,
        primaryColor: '#795548',
        accentColor: '#E53935',
        backgroundColor: '#F5F5F5',
        bottomBackground: '#EEEEEE',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      );
      _loadThemeData();
    }
  }

  void _loadThemeData() {
    _themeNameController.text = _currentTheme.themeName;
    _primaryColorController.text = _currentTheme.primaryColor;
    _accentColorController.text = _currentTheme.accentColor;
    _backgroundColorController.text = _currentTheme.backgroundColor;
    _bottomBackgroundController.text = _currentTheme.bottomBackground ?? '';
    _statusBarColorController.text = _currentTheme.statusBarColor ?? '';
    _navigationBarColorController.text = _currentTheme.navigationBarColor ?? '';
    _textColorController.text = _currentTheme.textColor ?? '';
    _secondaryTextColorController.text = _currentTheme.secondaryTextColor ?? '';
    _dividerColorController.text = _currentTheme.dividerColor ?? '';
    _customCssController.text = _currentTheme.customCss ?? '';
    _backgroundImageController.text = _currentTheme.backgroundImage ?? '';

    _isNightTheme = _currentTheme.isNightTheme;
    _enableCustomCss = _currentTheme.enableCustomCss;
    _enableAnimations = _currentTheme.enableAnimations;
    _backgroundBlur = _currentTheme.backgroundBlur;
    _cornerRadius = _currentTheme.cornerRadius;
    _shadowElevation = _currentTheme.shadowElevation;
    _fontScale = _currentTheme.fontScale;
    _animationDuration = _currentTheme.animationDuration;
  }

  void _updateCurrentTheme() {
    _currentTheme = _currentTheme.copyWith(
      themeName: _themeNameController.text,
      isNightTheme: _isNightTheme,
      primaryColor: _primaryColorController.text,
      accentColor: _accentColorController.text,
      backgroundColor: _backgroundColorController.text,
      bottomBackground: _bottomBackgroundController.text,
      statusBarColor: _statusBarColorController.text.isEmpty
          ? null
          : _statusBarColorController.text,
      navigationBarColor: _navigationBarColorController.text.isEmpty
          ? null
          : _navigationBarColorController.text,
      textColor: _textColorController.text.isEmpty
          ? null
          : _textColorController.text,
      secondaryTextColor: _secondaryTextColorController.text.isEmpty
          ? null
          : _secondaryTextColorController.text,
      dividerColor: _dividerColorController.text.isEmpty
          ? null
          : _dividerColorController.text,
      enableCustomCss: _enableCustomCss,
      customCss: _customCssController.text.isEmpty
          ? null
          : _customCssController.text,
      backgroundImage: _backgroundImageController.text.isEmpty
          ? null
          : _backgroundImageController.text,
      backgroundBlur: _backgroundBlur,
      cornerRadius: _cornerRadius,
      shadowElevation: _shadowElevation,
      fontScale: _fontScale,
      animationDuration: _animationDuration,
      enableAnimations: _enableAnimations,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('主题定制'),
        actions: [
          IconButton(
            tooltip: '保存主题',
            icon: const Icon(Icons.save),
            onPressed: _saveTheme,
          ),
          PopupMenuButton<String>(
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'preview', child: Text('预览主题')),
              const PopupMenuItem(value: 'reset', child: Text('重置')),
              const PopupMenuItem(value: 'export', child: Text('导出主题')),
              const PopupMenuItem(value: 'import', child: Text('导入主题')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: '基本设置'),
            Tab(text: '颜色配置'),
            Tab(text: '样式设置'),
            Tab(text: '高级选项'),
          ],
        ),
      ),
      body: Form(
        key: _formKey,
        child: TabBarView(
          controller: _tabController,
          children: [
            _buildBasicSettings(),
            _buildColorSettings(),
            _buildStyleSettings(),
            _buildAdvancedSettings(),
          ],
        ),
      ),
    );
  }

  Widget _buildBasicSettings() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextFormField(
          controller: _themeNameController,
          decoration: const InputDecoration(
            labelText: '主题名称',
            border: OutlineInputBorder(),
          ),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return '请输入主题名称';
            }
            return null;
          },
          onChanged: (_) => _updateCurrentTheme(),
        ),
        const SizedBox(height: 16),
        SwitchListTile(
          title: const Text('夜间主题'),
          subtitle: const Text('启用后将使用深色配色方案'),
          value: _isNightTheme,
          onChanged: (value) {
            setState(() {
              _isNightTheme = value;
              _updateCurrentTheme();
            });
          },
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '预览',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Container(
                  decoration: BoxDecoration(
                    color: _currentTheme.backgroundColorValue,
                    borderRadius: BorderRadius.circular(_cornerRadius),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.1),
                        blurRadius: _shadowElevation,
                        offset: Offset(0, _shadowElevation / 2),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        height: 60,
                        decoration: BoxDecoration(
                          color: _currentTheme.primaryColorValue,
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(_cornerRadius),
                            topRight: Radius.circular(_cornerRadius),
                          ),
                        ),
                        child: const Center(
                          child: Text(
                            '应用栏示例',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '示例文本',
                              style: TextStyle(
                                color:
                                    _currentTheme.textColorValue ??
                                    (_isNightTheme
                                        ? Colors.white
                                        : Colors.black),
                                fontSize: 16 * _fontScale,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '次要文本示例',
                              style: TextStyle(
                                color:
                                    _currentTheme.secondaryTextColorValue ??
                                    (_isNightTheme
                                        ? Colors.grey[300]
                                        : Colors.grey[600]),
                                fontSize: 14 * _fontScale,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Container(
                              height: 1,
                              color:
                                  _currentTheme.dividerColorValue ??
                                  (_isNightTheme
                                      ? Colors.grey[700]
                                      : Colors.grey[300]),
                            ),
                            const SizedBox(height: 16),
                            ElevatedButton(
                              onPressed: () {},
                              style: ElevatedButton.styleFrom(
                                backgroundColor: _currentTheme.accentColorValue,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    _cornerRadius,
                                  ),
                                ),
                              ),
                              child: const Text('示例按钮'),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildColorSettings() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _buildColorField(
          '主色调',
          _primaryColorController,
          _currentTheme.primaryColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '强调色',
          _accentColorController,
          _currentTheme.accentColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '背景色',
          _backgroundColorController,
          _currentTheme.backgroundColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '底部背景色',
          _bottomBackgroundController,
          _currentTheme.bottomBackgroundValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '状态栏颜色',
          _statusBarColorController,
          _currentTheme.statusBarColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '导航栏颜色',
          _navigationBarColorController,
          _currentTheme.navigationBarColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '文本颜色',
          _textColorController,
          _currentTheme.textColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '次要文本颜色',
          _secondaryTextColorController,
          _currentTheme.secondaryTextColorValue,
        ),
        const SizedBox(height: 16),
        _buildColorField(
          '分割线颜色',
          _dividerColorController,
          _currentTheme.dividerColorValue,
        ),
      ],
    );
  }

  Widget _buildColorField(
    String label,
    TextEditingController controller,
    Color? color,
  ) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final picker = Semantics(
          button: true,
          label: '选择$label',
          child: GestureDetector(
            onTap: () => _pickColor(controller),
            child: Container(
              width: 50,
              height: 50,
              decoration: BoxDecoration(
                color: color ?? Colors.transparent,
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
        );

        final field = TextFormField(
          controller: controller,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            hintText: '#RRGGBB',
          ),
          validator: (value) {
            if (value != null && value.isNotEmpty) {
              if (!RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(value)) {
                return '请输入有效的颜色值 (#RRGGBB)';
              }
            }
            return null;
          },
          onChanged: (_) => setState(() => _updateCurrentTheme()),
        );

        if (constraints.maxWidth < 420) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              field,
              const SizedBox(height: 12),
              Align(alignment: Alignment.centerRight, child: picker),
            ],
          );
        }

        return Row(
          children: [
            Expanded(child: field),
            const SizedBox(width: 16),
            picker,
          ],
        );
      },
    );
  }

  Widget _buildStyleSettings() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '背景设置',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _backgroundImageController,
                  decoration: const InputDecoration(
                    labelText: '背景图片路径',
                    border: OutlineInputBorder(),
                    hintText: '留空表示不使用背景图片',
                  ),
                  onChanged: (_) => _updateCurrentTheme(),
                ),
                const SizedBox(height: 16),
                Text('背景模糊度: $_backgroundBlur'),
                Slider(
                  value: _backgroundBlur.toDouble(),
                  min: 0,
                  max: 25,
                  divisions: 25,
                  onChanged: (value) {
                    setState(() {
                      _backgroundBlur = value.round();
                      _updateCurrentTheme();
                    });
                  },
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '样式参数',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Text('圆角半径: ${_cornerRadius.toStringAsFixed(1)}'),
                Slider(
                  value: _cornerRadius,
                  min: 0,
                  max: 20,
                  onChanged: (value) {
                    setState(() {
                      _cornerRadius = value;
                      _updateCurrentTheme();
                    });
                  },
                ),
                const SizedBox(height: 16),
                Text('阴影强度: ${_shadowElevation.toStringAsFixed(1)}'),
                Slider(
                  value: _shadowElevation,
                  min: 0,
                  max: 10,
                  onChanged: (value) {
                    setState(() {
                      _shadowElevation = value;
                      _updateCurrentTheme();
                    });
                  },
                ),
                const SizedBox(height: 16),
                Text('字体缩放: ${_fontScale.toStringAsFixed(2)}'),
                Slider(
                  value: _fontScale,
                  min: 0.5,
                  max: 2.0,
                  onChanged: (value) {
                    setState(() {
                      _fontScale = value;
                      _updateCurrentTheme();
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAdvancedSettings() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '动画设置',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('启用动画'),
                  value: _enableAnimations,
                  onChanged: (value) {
                    setState(() {
                      _enableAnimations = value;
                      _updateCurrentTheme();
                    });
                  },
                ),
                const SizedBox(height: 16),
                Text('动画持续时间: ${_animationDuration}ms'),
                Slider(
                  value: _animationDuration.toDouble(),
                  min: 100,
                  max: 1000,
                  divisions: 18,
                  onChanged: _enableAnimations
                      ? (value) {
                          setState(() {
                            _animationDuration = value.round();
                            _updateCurrentTheme();
                          });
                        }
                      : null,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  '自定义CSS',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                SwitchListTile(
                  title: const Text('启用自定义CSS'),
                  subtitle: const Text('允许使用自定义CSS样式'),
                  value: _enableCustomCss,
                  onChanged: (value) {
                    setState(() {
                      _enableCustomCss = value;
                      _updateCurrentTheme();
                    });
                  },
                ),
                if (_enableCustomCss) ...[
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _customCssController,
                    decoration: const InputDecoration(
                      labelText: 'CSS代码',
                      border: OutlineInputBorder(),
                      hintText: '输入自定义CSS样式...',
                    ),
                    maxLines: 10,
                    onChanged: (_) => _updateCurrentTheme(),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _pickColor(TextEditingController controller) {
    // 这里可以使用flutter_colorpicker或类似的包
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'preview':
        _previewTheme();
        break;
      case 'reset':
        _resetTheme();
        break;
      case 'export':
        _exportTheme();
        break;
      case 'import':
        _importTheme();
        break;
    }
  }

  void _previewTheme() {
    _updateCurrentTheme();
    if (_currentTheme.validate()) {
      ThemeService.instance.setCurrentTheme(_currentTheme);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('主题预览已应用')));
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('主题配置无效，请检查设置')));
    }
  }

  void _resetTheme() {
    setState(() {
      if (widget.initialTheme != null) {
        _currentTheme = widget.initialTheme!;
      } else {
        _currentTheme = ThemeConfig(
          themeName: '新主题',
          isNightTheme: false,
          primaryColor: '#795548',
          accentColor: '#E53935',
          backgroundColor: '#F5F5F5',
          bottomBackground: '#EEEEEE',
          createdAt: DateTime.now(),
          updatedAt: DateTime.now(),
        );
      }
      _loadThemeData();
    });
  }

  void _exportTheme() {
    _updateCurrentTheme();
    final jsonString = ThemeService.instance.exportThemeToJson(_currentTheme);
    Clipboard.setData(ClipboardData(text: jsonString));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('主题已复制到剪贴板')));
  }

  void _importTheme() {
    // 可以从剪贴板或文件导入主题配置
  }

  Future<void> _saveTheme() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    _updateCurrentTheme();

    if (!_currentTheme.validate()) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('主题配置无效，请检查设置')));
      return;
    }

    try {
      await ThemeService.instance.addTheme(_currentTheme);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('主题保存成功')));
        Navigator.of(context).pop(_currentTheme);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    }
  }

  @override
  void dispose() {
    _tabController.dispose();
    _themeNameController.dispose();
    _primaryColorController.dispose();
    _accentColorController.dispose();
    _backgroundColorController.dispose();
    _bottomBackgroundController.dispose();
    _statusBarColorController.dispose();
    _navigationBarColorController.dispose();
    _textColorController.dispose();
    _secondaryTextColorController.dispose();
    _dividerColorController.dispose();
    _customCssController.dispose();
    _backgroundImageController.dispose();
    super.dispose();
  }
}
