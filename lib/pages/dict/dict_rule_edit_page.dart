import 'package:flutter/material.dart';
import 'package:legado_ios/models/dict_rule.dart';

/// Dictionary rule edit page
class DictRuleEditPage extends StatefulWidget {
  final DictRule? dictRule;

  const DictRuleEditPage({super.key, this.dictRule});

  @override
  State<DictRuleEditPage> createState() => _DictRuleEditPageState();
}

class _DictRuleEditPageState extends State<DictRuleEditPage> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameController;
  late TextEditingController _urlRuleController;
  late TextEditingController _showRuleController;
  late bool _enabled;
  late int _sortNumber;

  bool get isEditing => widget.dictRule != null;

  @override
  void initState() {
    super.initState();
    final rule = widget.dictRule;

    _nameController = TextEditingController(text: rule?.name ?? '');
    _urlRuleController = TextEditingController(text: rule?.urlRule ?? '');
    _showRuleController = TextEditingController(text: rule?.showRule ?? '');
    _enabled = rule?.enabled ?? true;
    _sortNumber = rule?.sortNumber ?? 0;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlRuleController.dispose();
    _showRuleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(isEditing ? '编辑词典规则' : '添加词典规则'),
        actions: [
          IconButton(
            icon: const Icon(Icons.save),
            onPressed: _saveRule,
            tooltip: '保存',
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            // Help card
            Builder(
              builder: (context) {
                final primaryColor = Theme.of(context).colorScheme.primary;
                return Card(
                  color: primaryColor.withValues(alpha: 0.1),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline, color: primaryColor),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '配置说明',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  color: primaryColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          '• URL规则: 使用 \${key} 作为查询词占位符\n'
                          '• 显示规则: 可选，用于从响应中提取内容\n'
                          '• 留空显示规则将返回原始响应',
                          style: TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            // Name field
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '词典名称',
                hintText: '例如: 有道词典',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.label),
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入词典名称';
                }
                return null;
              },
            ),

            const SizedBox(height: 16),

            // URL Rule field
            TextFormField(
              controller: _urlRuleController,
              decoration: const InputDecoration(
                labelText: 'URL规则',
                hintText: 'https://dict.youdao.com/w/eng/\${key}',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
              maxLines: 3,
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return '请输入URL规则';
                }
                if (!value.contains('\${key}') && !value.contains('{{key}}')) {
                  return 'URL规则必须包含 \${key} 或 {{key}} 占位符';
                }
                return null;
              },
            ),

            const SizedBox(height: 16),

            // Show Rule field
            TextFormField(
              controller: _showRuleController,
              decoration: const InputDecoration(
                labelText: '显示规则（可选）',
                hintText: '例如: .content@text',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.filter_list),
                helperText: '用于从响应中提取特定内容，留空则返回完整响应',
                helperMaxLines: 5,
              ),
              maxLines: 5,
            ),

            const SizedBox(height: 16),

            // Sort Number field
            TextFormField(
              initialValue: _sortNumber.toString(),
              decoration: const InputDecoration(
                labelText: '排序号',
                hintText: '数字越小越靠前',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.sort),
              ),
              keyboardType: TextInputType.number,
              onChanged: (value) {
                _sortNumber = int.tryParse(value) ?? 0;
              },
            ),

            const SizedBox(height: 16),

            // Enabled switch
            SwitchListTile(
              title: const Text('启用此词典'),
              subtitle: const Text('禁用后不会在查询中使用'),
              value: _enabled,
              onChanged: (value) {
                setState(() {
                  _enabled = value;
                });
              },
            ),

            const SizedBox(height: 24),

            // Example section
            Card(
              child: ExpansionTile(
                title: const Text('配置示例'),
                leading: const Icon(Icons.lightbulb_outline),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _buildExample(
                          '有道词典',
                          'https://dict.youdao.com/w/eng/\${key}',
                          '.trans-container@html',
                        ),
                        const Divider(height: 24),
                        _buildExample(
                          'Bing词典',
                          'https://cn.bing.com/dict/search?q=\${key}',
                          '.qdef@html',
                        ),
                        const Divider(height: 24),
                        _buildExample(
                          'Cambridge词典',
                          'https://dictionary.cambridge.org/dictionary/english/\${key}',
                          '.entry-body__el@html',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 24),

            // Save button
            ElevatedButton.icon(
              onPressed: _saveRule,
              icon: const Icon(Icons.save),
              label: Text(isEditing ? '保存修改' : '添加词典'),
              style: ElevatedButton.styleFrom(
                padding: const EdgeInsets.all(16),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildExample(String name, String url, String showRule) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          name,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
        ),
        const SizedBox(height: 8),
        Text(
          'URL: $url',
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontFamily: 'monospace',
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '显示规则: $showRule',
          style: TextStyle(
            fontSize: 13,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontFamily: 'monospace',
          ),
        ),
      ],
    );
  }

  void _saveRule() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final rule = DictRule(
      name: _nameController.text.trim(),
      urlRule: _urlRuleController.text.trim(),
      showRule: _showRuleController.text.trim(),
      enabled: _enabled,
      sortNumber: _sortNumber,
      lastUpdateTime: DateTime.now().millisecondsSinceEpoch,
    );

    Navigator.of(context).pop(rule);
  }
}
