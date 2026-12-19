import 'package:flutter/material.dart';
import 'package:legado_ios/models/customization_config.dart';
import 'package:legado_ios/services/customization/customization_service.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

class CustomCssEditorScreen extends StatefulWidget {
  final CustomCssConfig? initialConfig;

  const CustomCssEditorScreen({super.key, this.initialConfig});

  @override
  State<CustomCssEditorScreen> createState() => _CustomCssEditorScreenState();
}

class _CustomCssEditorScreenState extends State<CustomCssEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _contentController = TextEditingController();

  String _selectedScope = 'global';
  bool _enabled = true;
  int _priority = 0;

  final List<String> _availableScopes = [
    'global',
    'reading',
    'bookshelf',
    'search',
    'settings',
  ];

  final Map<String, String> _scopeDescriptions = {
    'global': '全局样式，影响整个应用',
    'reading': '阅读界面专用样式',
    'bookshelf': '书架界面专用样式',
    'search': '搜索界面专用样式',
    'settings': '设置界面专用样式',
  };

  @override
  void initState() {
    super.initState();
    if (widget.initialConfig != null) {
      _loadConfigData();
    }
  }

  void _loadConfigData() {
    final config = widget.initialConfig!;
    _nameController.text = config.name;
    _descriptionController.text = config.description;
    _contentController.text = config.content;
    _selectedScope = config.scope;
    _enabled = config.enabled;
    _priority = config.priority;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.initialConfig == null ? '新建CSS样式' : '编辑CSS样式'),
        actions: [
          IconButton(
            tooltip: '保存 CSS 样式',
            icon: const Icon(Icons.save),
            onPressed: _saveConfig,
          ),
          PopupMenuButton<String>(
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'preview', child: Text('预览样式')),
              const PopupMenuItem(value: 'format', child: Text('格式化代码')),
              const PopupMenuItem(value: 'template', child: Text('插入模板')),
              const PopupMenuItem(value: 'help', child: Text('帮助文档')),
            ],
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildBasicInfo(),
                  const SizedBox(height: 16),
                  _buildScopeSettings(),
                  const SizedBox(height: 16),
                  _buildCssEditor(),
                  const SizedBox(height: 16),
                  _buildAdvancedSettings(),
                ],
              ),
            ),
            _buildToolbar(),
          ],
        ),
      ),
    );
  }

  Widget _buildBasicInfo() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '基本信息',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '样式名称',
                border: OutlineInputBorder(),
                hintText: '请输入样式名称',
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入样式名称';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _descriptionController,
              decoration: const InputDecoration(
                labelText: '样式描述',
                border: OutlineInputBorder(),
                hintText: '请输入样式描述（可选）',
              ),
              maxLines: 2,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildScopeSettings() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '作用范围',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: _selectedScope,
              decoration: const InputDecoration(
                labelText: '应用范围',
                border: OutlineInputBorder(),
              ),
              items: _availableScopes.map((scope) {
                return DropdownMenuItem(value: scope, child: Text(scope));
              }).toList(),
              onChanged: (value) {
                setState(() {
                  _selectedScope = value!;
                });
              },
            ),
            const SizedBox(height: 8),
            Text(
              _scopeDescriptions[_selectedScope] ?? '',
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            LayoutBuilder(
              builder: (context, constraints) {
                final isCompact = constraints.maxWidth < 480;

                if (isCompact) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('启用样式'),
                        value: _enabled,
                        onChanged: (value) {
                          setState(() {
                            _enabled = value;
                          });
                        },
                      ),
                      const SizedBox(height: 12),
                      _buildPriorityControl(),
                    ],
                  );
                }

                return Row(
                  children: [
                    Expanded(
                      child: SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('启用样式'),
                        value: _enabled,
                        onChanged: (value) {
                          setState(() {
                            _enabled = value;
                          });
                        },
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(child: _buildPriorityControl()),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPriorityControl() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('优先级: $_priority'),
        Slider(
          value: _priority.toDouble(),
          min: 0,
          max: 100,
          divisions: 20,
          label: _priority.toString(),
          onChanged: (value) {
            setState(() {
              _priority = value.round();
            });
          },
        ),
      ],
    );
  }

  Widget _buildCssEditor() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'CSS代码',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Container(
              height: 300,
              decoration: BoxDecoration(
                border: Border.all(
                  color: Theme.of(context).colorScheme.outlineVariant,
                ),
                borderRadius: BorderRadius.circular(8),
              ),
              child: TextFormField(
                controller: _contentController,
                decoration: const InputDecoration(
                  border: InputBorder.none,
                  contentPadding: EdgeInsets.all(16),
                  hintText:
                      '请输入CSS代码...\n\n示例:\n.reading-content {\n  font-size: 16px;\n  line-height: 1.6;\n  color: #333;\n}',
                ),
                maxLines: null,
                expands: true,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 14),
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return '请输入CSS代码';
                  }
                  return null;
                },
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 16,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '支持标准CSS语法，请注意作用范围避免样式冲突',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildAdvancedSettings() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '高级设置',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            const Text(
              'CSS变量参考',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: const Text(
                '''可用的CSS变量：
--primary-color: 主色调
--accent-color: 强调色
--background-color: 背景色
--text-color: 文本颜色
--font-size: 字体大小
--line-height: 行高

示例用法：
color: var(--primary-color);
font-size: var(--font-size);''',
                style: TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildToolbar() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(
          top: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < 420) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    TextButton.icon(
                      onPressed: _insertCommonCss,
                      icon: const Icon(Icons.add),
                      label: const Text('常用样式'),
                    ),
                    TextButton.icon(
                      onPressed: _validateCss,
                      icon: const Icon(Icons.check_circle),
                      label: const Text('验证语法'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    '字符数: ${_contentController.text.length}',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            );
          }

          return Row(
            children: [
              TextButton.icon(
                onPressed: _insertCommonCss,
                icon: const Icon(Icons.add),
                label: const Text('常用样式'),
              ),
              const SizedBox(width: 16),
              TextButton.icon(
                onPressed: _validateCss,
                icon: const Icon(Icons.check_circle),
                label: const Text('验证语法'),
              ),
              const Spacer(),
              Text(
                '字符数: ${_contentController.text.length}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  void _handleMenuAction(String action) {
    switch (action) {
      case 'preview':
        _previewStyle();
        break;
      case 'format':
        _formatCode();
        break;
      case 'template':
        _showTemplateDialog();
        break;
      case 'help':
        _showHelpDialog();
        break;
    }
  }

  void _previewStyle() {
    final css = _contentController.text.trim();
    if (css.isEmpty) {
      showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('CSS预览'),
          content: const Text('暂无CSS内容可预览'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('确定'),
            ),
          ],
        ),
      );
      return;
    }

    final scope = _selectedScope;
    final preview = css.length > 500 ? '${css.substring(0, 500)}...' : css;

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('CSS预览'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 500),
          child: SingleChildScrollView(
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '示例文本',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: const Text(
                      'ABCDEFGHIJ abcdefghij\n0123456789\n春眠不觉晓，处处闻啼鸟。\n夜来风雨声，花落知多少。',
                      style: TextStyle(fontSize: 16, height: 1.5),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    '作用域',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Text(scope),
                  const SizedBox(height: 16),
                  const Text(
                    'CSS内容',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    constraints: const BoxConstraints(maxHeight: 300),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: SingleChildScrollView(
                      child: SelectableText(
                        preview,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _formatCode() {
    final formatted = _formatCssCode(_contentController.text);
    _contentController.text = formatted;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('代码已格式化')));
  }

  String _formatCssCode(String css) {
    // 简单的CSS格式化实现
    return css
        .replaceAll(RegExp(r'\s*{\s*'), ' {\n  ')
        .replaceAll(RegExp(r'\s*}\s*'), '\n}\n\n')
        .replaceAll(RegExp(r'\s*;\s*'), ';\n  ')
        .replaceAll(RegExp(r'\n\s*\n\s*\n'), '\n\n')
        .trim();
  }

  void _showTemplateDialog() {
    showDialog(
      context: context,
      builder: (context) => _TemplateDialog(
        onTemplateSelected: (template) {
          final cursorPos = _contentController.selection.start;
          final text = _contentController.text;
          final newText =
              text.substring(0, cursorPos) +
              template +
              text.substring(cursorPos);
          _contentController.text = newText;
          _contentController.selection = TextSelection.fromPosition(
            TextPosition(offset: cursorPos + template.length),
          );
        },
      ),
    );
  }

  void _showHelpDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('CSS帮助'),
        content: const SingleChildScrollView(
          child: Text('''CSS样式指南：

1. 选择器优先级
   - 内联样式 > ID选择器 > 类选择器 > 标签选择器

2. 常用属性
   - color: 文本颜色
   - background-color: 背景色
   - font-size: 字体大小
   - margin/padding: 外边距/内边距
   - border: 边框

3. 响应式设计
   - 使用媒体查询适配不同屏幕
   - 使用相对单位（em, rem, %）

4. 性能优化
   - 避免复杂的选择器
   - 减少重绘和回流
   - 使用CSS变量提高维护性

5. 调试技巧
   - 使用浏览器开发者工具
   - 逐步添加样式规则
   - 注意样式继承和层叠'''),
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

  void _insertCommonCss() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (context) => _CommonCssSheet(
        onCssSelected: (css) {
          final cursorPos = _contentController.selection.start;
          final text = _contentController.text;
          final newText =
              text.substring(0, cursorPos) + css + text.substring(cursorPos);
          _contentController.text = newText;
        },
      ),
    );
  }

  void _validateCss() {
    // 简单的CSS语法验证
    final css = _contentController.text;
    final errors = _validateCssCode(css);

    if (errors.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('CSS语法正确'), backgroundColor: Colors.green),
      );
    } else {
      showDialog(
        context: context,
        builder: (context) => AlertDialog(
          scrollable: true,
          title: const Text('语法错误'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: errors.map((error) => Text('• $error')).toList(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    }
  }

  List<String> _validateCssCode(String css) {
    final errors = <String>[];

    // 检查大括号匹配
    int openBraces = 0;
    for (int i = 0; i < css.length; i++) {
      if (css[i] == '{') {
        openBraces++;
      } else if (css[i] == '}') {
        openBraces--;
        if (openBraces < 0) {
          errors.add('第${i + 1}个字符: 多余的闭合大括号');
          break;
        }
      }
    }
    if (openBraces > 0) {
      errors.add('缺少$openBraces个闭合大括号');
    }

    // 检查基本语法
    final lines = css.split('\n');
    for (int i = 0; i < lines.length; i++) {
      final line = lines[i].trim();
      if (line.isEmpty || line.startsWith('/*') || line.startsWith('//')) {
        continue;
      }

      // 检查属性声明
      if (line.contains(':') && !line.contains('{') && !line.contains('}')) {
        if (!line.endsWith(';') && !line.endsWith('{')) {
          errors.add('第${i + 1}行: 属性声明缺少分号');
        }
      }
    }

    return errors;
  }

  Future<void> _saveConfig() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final config = CustomCssConfig(
      name: _nameController.text.trim(),
      description: _descriptionController.text.trim(),
      scope: _selectedScope,
      content: _contentController.text,
      enabled: _enabled,
      priority: _priority,
      createdAt: widget.initialConfig?.createdAt ?? DateTime.now(),
      updatedAt: DateTime.now(),
    );

    try {
      await CustomizationService.instance.addCssConfig(config);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('CSS样式保存成功')));
        Navigator.of(context).pop(config);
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
    _nameController.dispose();
    _descriptionController.dispose();
    _contentController.dispose();
    super.dispose();
  }
}

class _TemplateDialog extends StatelessWidget {
  final Function(String) onTemplateSelected;

  const _TemplateDialog({required this.onTemplateSelected});

  static const Map<String, String> _templates = {
    '阅读区域样式': '''
.reading-content {
  font-size: 16px;
  line-height: 1.8;
  color: var(--text-color);
  padding: 20px;
}

.reading-content p {
  margin-bottom: 1em;
  text-indent: 2em;
}''',
    '按钮样式': '''
.custom-button {
  background-color: var(--primary-color);
  color: white;
  border: none;
  border-radius: 8px;
  padding: 12px 24px;
  font-size: 16px;
  cursor: pointer;
  transition: all 0.3s ease;
}

.custom-button:hover {
  opacity: 0.8;
  transform: translateY(-2px);
}''',
    '卡片样式': '''
.custom-card {
  background-color: var(--background-color);
  border-radius: 12px;
  padding: 16px;
  margin: 8px;
  box-shadow: 0 2px 8px rgba(0, 0, 0, 0.1);
  transition: box-shadow 0.3s ease;
}

.custom-card:hover {
  box-shadow: 0 4px 16px rgba(0, 0, 0, 0.15);
}''',
    '导航栏样式': '''
.custom-navbar {
  background-color: var(--primary-color);
  color: white;
  padding: 16px;
  display: flex;
  align-items: center;
  justify-content: space-between;
}

.custom-navbar .title {
  font-size: 20px;
  font-weight: bold;
}''',
  };

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('选择模板'),
      content: SizedBox(
        width: double.maxFinite,
        child: ListView.builder(
          shrinkWrap: true,
          itemCount: _templates.length,
          itemBuilder: (context, index) {
            final entry = _templates.entries.elementAt(index);
            return ListTile(
              title: Text(entry.key),
              onTap: () {
                onTemplateSelected(entry.value);
                Navigator.of(context).pop();
              },
            );
          },
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('取消'),
        ),
      ],
    );
  }
}

class _CommonCssSheet extends StatelessWidget {
  final Function(String) onCssSelected;

  const _CommonCssSheet({required this.onCssSelected});

  static const Map<String, String> _commonCss = {
    '居中对齐': 'text-align: center;',
    '字体加粗': 'font-weight: bold;',
    '字体倾斜': 'font-style: italic;',
    '文字阴影': 'text-shadow: 2px 2px 4px rgba(0, 0, 0, 0.3);',
    '圆角边框': 'border-radius: 8px;',
    '阴影效果': 'box-shadow: 0 2px 8px rgba(0, 0, 0, 0.1);',
    '渐变背景': 'background: linear-gradient(45deg, #ff6b6b, #4ecdc4);',
    '过渡动画': 'transition: all 0.3s ease;',
    '绝对定位': 'position: absolute;',
    '相对定位': 'position: relative;',
    '固定定位': 'position: fixed;',
    '弹性布局': 'display: flex;',
    '网格布局': 'display: grid;',
    '隐藏元素': 'display: none;',
    '透明度': 'opacity: 0.8;',
    '旋转变换': 'transform: rotate(45deg);',
    '缩放变换': 'transform: scale(1.2);',
    '媒体查询': '@media (max-width: 768px) {\n  \n}',
  };

  @override
  Widget build(BuildContext context) {
    final sheetHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.45,
      minHeight: 280,
      maxHeight: 420,
      includeBottomInset: false,
    );

    return SafeArea(
      top: false,
      child: SizedBox(
        height: sheetHeight,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '常用CSS属性',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isCompact = constraints.maxWidth < 360;

                    return GridView.builder(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: isCompact ? 1 : 2,
                        childAspectRatio: isCompact ? 4.2 : 3,
                        crossAxisSpacing: 8,
                        mainAxisSpacing: 8,
                      ),
                      itemCount: _commonCss.length,
                      itemBuilder: (context, index) {
                        final entry = _commonCss.entries.elementAt(index);
                        return OutlinedButton(
                          onPressed: () {
                            onCssSelected(entry.value);
                            Navigator.of(context).pop();
                          },
                          child: Text(
                            entry.key,
                            style: const TextStyle(fontSize: 12),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
