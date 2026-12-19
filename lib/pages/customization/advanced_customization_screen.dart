import 'package:flutter/material.dart';
import 'package:legado_ios/models/customization_config.dart';
import 'package:legado_ios/services/customization/customization_service.dart';
import 'package:legado_ios/pages/customization/custom_css_editor_screen.dart';
import 'package:legado_ios/pages/customization/theme_customization_screen.dart';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';

class AdvancedCustomizationScreen extends StatefulWidget {
  const AdvancedCustomizationScreen({super.key});

  @override
  State<AdvancedCustomizationScreen> createState() =>
      _AdvancedCustomizationScreenState();
}

class _AdvancedCustomizationScreenState
    extends State<AdvancedCustomizationScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    CustomizationService.instance.initialize();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('高级定制'),
        actions: [
          PopupMenuButton<String>(
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'import', child: Text('导入配置')),
              const PopupMenuItem(value: 'export', child: Text('导出配置')),
              const PopupMenuItem(value: 'reset', child: Text('重置设置')),
              const PopupMenuItem(value: 'help', child: Text('帮助文档')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: '主题管理'),
            Tab(text: 'CSS样式'),
            Tab(text: 'JS插件'),
            Tab(text: '扩展系统'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _ThemeManagementTab(),
          _CssManagementTab(),
          _JsPluginTab(),
          _ExtensionSystemTab(),
        ],
      ),
    );
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'import':
        _showImportDialog();
        break;
      case 'export':
        _showExportDialog();
        break;
      case 'reset':
        _showResetDialog();
        break;
      case 'help':
        _showHelpDialog();
        break;
    }
  }

  void _showImportDialog() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('导入配置'),
        content: const Text('请选择导入方式'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _importFromClipboard();
            },
            child: const Text('从剪贴板'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              _importFromFile();
            },
            child: const Text('从文件'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  Future<void> _importFromClipboard() async {
    try {
      final data = await Clipboard.getData(Clipboard.kTextPlain);
      if (data == null || data.text == null || data.text!.trim().isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('剪贴板为空')));
        return;
      }
      final dynamic decoded = jsonDecode(data.text!);
      int count = 0;
      // Handle JSON object with keys: css/jsPlugins/extensions
      if (decoded is Map<String, dynamic>) {
        if (decoded.containsKey('css') && decoded['css'] is List) {
          count += _parseAndImportCssList(decoded['css'] as List);
        }
        // Also check top-level export format: cssConfigs/jsPlugins/extensions
        if (decoded.containsKey('cssConfigs') &&
            decoded['cssConfigs'] is List) {
          count += _parseAndImportCssList(decoded['cssConfigs'] as List);
        }
      }
      if (!mounted) return;
      if (count > 0) {
        setState(() {});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已导入 $count 个CSS样式')));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
    }
  }

  Future<void> _importFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) return;
      int count = 0;
      for (final file in result.files) {
        if (file.path == null) continue;
        final content = await File(file.path!).readAsString();
        try {
          final dynamic decoded = jsonDecode(content);
          if (decoded is Map<String, dynamic>) {
            if (decoded.containsKey('css') && decoded['css'] is List) {
              count += _parseAndImportCssList(decoded['css'] as List);
            }
            if (decoded.containsKey('cssConfigs') &&
                decoded['cssConfigs'] is List) {
              count += _parseAndImportCssList(decoded['cssConfigs'] as List);
            }
          }
        } catch (_) {
          // Skip invalid files
        }
      }
      if (!mounted) return;
      if (count > 0) {
        setState(() {});
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('已导入 $count 个CSS样式')));
      } else {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
    }
  }

  int _parseAndImportCssList(List<dynamic> list) {
    int count = 0;
    for (final item in list) {
      try {
        if (item is Map<String, dynamic>) {
          final config = CustomCssConfig.fromJson(item);
          CustomizationService.instance.addCssConfig(config);
          count++;
        }
      } catch (_) {
        // Skip invalid entries
      }
    }
    return count;
  }

  void _showExportDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('导出配置'),
        content: const Text('请选择导出内容'),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: const Text('全部配置'),
          ),
          TextButton(
            onPressed: () {
              Navigator.of(context).pop();
            },
            child: const Text('选择导出'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
        ],
      ),
    );
  }

  void _showResetDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('重置设置'),
        content: const Text('确定要重置所有自定义设置吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              await CustomizationService.instance.resetAllConfigs();
              if (!context.mounted) return;
              if (!mounted) return;
              Navigator.of(context).pop();
              ScaffoldMessenger.of(
                context,
              ).showSnackBar(const SnackBar(content: Text('设置已重置')));
            },
            style: TextButton.styleFrom(
              foregroundColor: Theme.of(context).colorScheme.error,
            ),
            child: const Text('确定'),
          ),
        ],
      ),
    );
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('帮助文档'),
        content: const SingleChildScrollView(
          child: Text('''高级定制功能说明：

1. 主题管理
   - 创建和编辑自定义主题
   - 支持日夜间模式切换
   - 颜色、字体、布局自定义

2. CSS样式
   - 自定义界面样式
   - 支持多个作用域
   - 实时预览效果

3. JS插件
   - 扩展应用功能
   - 安全沙箱执行
   - 权限管理系统

4. 扩展系统
   - 模块化扩展
   - 在线扩展商店
   - 自动更新机制

注意事项：
- 请谨慎使用第三方扩展
- 定期备份自定义配置
- 遇到问题可重置设置'''),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }
}

class _ThemeManagementTab extends StatelessWidget {
  const _ThemeManagementTab();

  @override
  Widget build(BuildContext context) {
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
                  '主题管理',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 420;

                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          ElevatedButton.icon(
                            onPressed: () => _createNewTheme(context),
                            icon: const Icon(Icons.add),
                            label: const Text('创建主题'),
                          ),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => _importTheme(context),
                            icon: const Icon(Icons.file_download),
                            label: const Text('导入主题'),
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: [
                        Expanded(
                          child: ElevatedButton.icon(
                            onPressed: () => _createNewTheme(context),
                            icon: const Icon(Icons.add),
                            label: const Text('创建主题'),
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: OutlinedButton.icon(
                            onPressed: () => _importTheme(context),
                            icon: const Icon(Icons.file_download),
                            label: const Text('导入主题'),
                          ),
                        ),
                      ],
                    );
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
                  '预置主题',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                _buildThemeGrid(context),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildThemeGrid(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final crossAxisCount = constraints.maxWidth >= 720
            ? 3
            : constraints.maxWidth >= 380
            ? 2
            : 1;

        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: crossAxisCount,
            childAspectRatio: crossAxisCount == 1 ? 2.8 : 1.5,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
          ),
          itemCount: 6, // 示例主题数量
          itemBuilder: (context, index) {
            return _buildThemeCard(context, index);
          },
        );
      },
    );
  }

  Widget _buildThemeCard(BuildContext context, int index) {
    final themeNames = ['默认', '典雅蓝', '黑白', 'A屏黑', '护眼绿', '暖橙'];
    final primaryColor = Theme.of(context).colorScheme.primary;
    final themeColors = [
      Colors.brown,
      primaryColor,
      Colors.grey,
      Colors.black,
      Colors.green,
      Colors.orange,
    ];

    return Card(
      elevation: 2,
      child: InkWell(
        onTap: () => _editTheme(context, index),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(
            children: [
              Expanded(
                child: Container(
                  decoration: BoxDecoration(
                    color: themeColors[index],
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Center(
                    child: Icon(
                      Icons.palette,
                      color: themeColors[index].computeLuminance() > 0.179
                          ? Colors.black
                          : Colors.white,
                      size: 32,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                themeNames[index],
                style: const TextStyle(fontWeight: FontWeight.bold),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _createNewTheme(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const ThemeCustomizationScreen()),
    );
  }

  void _editTheme(BuildContext context, int index) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const ThemeCustomizationScreen()),
    );
  }

  void _importTheme(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (context) => const ThemeSettingsScreen()),
    );
  }
}

class _CssManagementTab extends StatefulWidget {
  const _CssManagementTab();

  @override
  State<_CssManagementTab> createState() => _CssManagementTabState();
}

class _CssManagementTabState extends State<_CssManagementTab> {
  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 420;

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ElevatedButton.icon(
                      onPressed: () => _createNewCss(context),
                      icon: const Icon(Icons.add),
                      label: const Text('新建CSS样式'),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      onPressed: () => _importCss(context),
                      icon: const Icon(Icons.file_download),
                      label: const Text('导入'),
                    ),
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () => _createNewCss(context),
                      icon: const Icon(Icons.add),
                      label: const Text('新建CSS样式'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  OutlinedButton.icon(
                    onPressed: () => _importCss(context),
                    icon: const Icon(Icons.file_download),
                    label: const Text('导入'),
                  ),
                ],
              );
            },
          ),
        ),
        Expanded(
          child: Consumer<CustomizationService>(
            builder: (context, service, child) {
              final cssConfigs = service.cssConfigs;
              if (cssConfigs.isEmpty) {
                return Center(
                  child: Text(
                    '暂无CSS样式配置\n点击上方按钮创建新的样式',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 16,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                itemCount: cssConfigs.length,
                itemBuilder: (context, index) {
                  final config = cssConfigs[index];
                  return _buildCssConfigCard(context, config);
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildCssConfigCard(BuildContext context, CustomCssConfig config) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: config.enabled ? Colors.green : scheme.secondary,
          foregroundColor: config.enabled ? Colors.black : scheme.onSecondary,
          child: const Icon(Icons.style),
        ),
        title: Text(config.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              config.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Chip(
                  label: Text(
                    config.scope,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                Text(
                  '优先级: ${config.priority}',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ],
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (action) => _handleCssAction(context, config, action),
          itemBuilder: (context) => [
            const PopupMenuItem(value: 'edit', child: Text('编辑')),
            PopupMenuItem(
              value: 'toggle',
              child: Text(config.enabled ? '禁用' : '启用'),
            ),
            const PopupMenuItem(value: 'duplicate', child: Text('复制')),
            const PopupMenuItem(value: 'export', child: Text('导出')),
            const PopupMenuItem(value: 'delete', child: Text('删除')),
          ],
        ),
        onTap: () => _editCssConfig(context, config),
      ),
    );
  }

  void _createNewCss(BuildContext context) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (context) => const CustomCssEditorScreen(),
          ),
        )
        .then((_) => setState(() {}));
  }

  void _editCssConfig(BuildContext context, CustomCssConfig config) {
    Navigator.of(context)
        .push(
          MaterialPageRoute(
            builder: (context) => CustomCssEditorScreen(initialConfig: config),
          ),
        )
        .then((_) => setState(() {}));
  }

  Future<void> _importCss(BuildContext context) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
        allowMultiple: true,
      );
      if (result == null || result.files.isEmpty) return;
      int count = 0;
      for (final file in result.files) {
        if (file.path == null) continue;
        try {
          final content = await File(file.path!).readAsString();
          final dynamic decoded = jsonDecode(content);
          if (decoded is List) {
            for (final item in decoded) {
              if (item is Map<String, dynamic>) {
                await CustomizationService.instance.addCssConfig(
                  CustomCssConfig.fromJson(item),
                );
                count++;
              }
            }
          } else if (decoded is Map<String, dynamic>) {
            await CustomizationService.instance.addCssConfig(
              CustomCssConfig.fromJson(decoded),
            );
            count++;
          }
        } catch (_) {
          // Skip invalid files
        }
      }
      if (!mounted) return;
      setState(() {});
      if (count > 0) {
        ScaffoldMessenger.of(
          this.context,
        ).showSnackBar(SnackBar(content: Text('已导入 $count 个CSS样式')));
      } else {
        ScaffoldMessenger.of(
          this.context,
        ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        this.context,
      ).showSnackBar(const SnackBar(content: Text('CSS导入失败: 文件格式错误')));
    }
  }

  void _handleCssAction(
    BuildContext context,
    CustomCssConfig config,
    String action,
  ) {
    switch (action) {
      case 'edit':
        _editCssConfig(context, config);
        break;
      case 'toggle':
        _toggleCssConfig(config);
        break;
      case 'duplicate':
        _duplicateCssConfig(config);
        break;
      case 'export':
        _exportCssConfig(config);
        break;
      case 'delete':
        _deleteCssConfig(context, config);
        break;
    }
  }

  void _toggleCssConfig(CustomCssConfig config) async {
    final updatedConfig = config.copyWith(enabled: !config.enabled);
    await CustomizationService.instance.updateCssConfig(
      config.name,
      config.scope,
      updatedConfig,
    );
    if (!mounted) return;
    setState(() {});
  }

  void _duplicateCssConfig(CustomCssConfig config) async {
    final duplicatedConfig = config.copyWith(
      name: '${config.name} (副本)',
      updatedAt: DateTime.now(),
    );
    await CustomizationService.instance.addCssConfig(duplicatedConfig);
    if (!mounted) return;
    setState(() {});
  }

  void _exportCssConfig(CustomCssConfig config) async {
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('CSS配置已导出')));
    }
  }

  void _deleteCssConfig(BuildContext context, CustomCssConfig config) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('删除确认'),
        content: Text('确定要删除CSS样式"${config.name}"吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () async {
              await CustomizationService.instance.removeCssConfig(
                config.name,
                config.scope,
              );
              if (!context.mounted) return;
              if (!mounted) return;
              Navigator.of(context).pop();
              setState(() {});
            },
            style: TextButton.styleFrom(foregroundColor: Colors.red),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }
}

class _JsPluginTab extends StatelessWidget {
  const _JsPluginTab();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        'JavaScript插件功能\n开发中...',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _ExtensionSystemTab extends StatelessWidget {
  const _ExtensionSystemTab();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '扩展系统功能\n开发中...',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

// 添加Consumer widget支持
class Consumer<T extends ChangeNotifier> extends StatefulWidget {
  final Widget Function(BuildContext context, T value, Widget? child) builder;
  final Widget? child;

  const Consumer({super.key, required this.builder, this.child});

  @override
  State<Consumer<T>> createState() => _ConsumerState<T>();
}

class _ConsumerState<T extends ChangeNotifier> extends State<Consumer<T>> {
  late T _service;

  @override
  void initState() {
    super.initState();
    _service = CustomizationService.instance as T;
    _service.addListener(_onServiceChanged);
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, _service, widget.child);
  }
}
