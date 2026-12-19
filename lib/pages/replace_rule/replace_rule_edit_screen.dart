import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/providers/replace_rule_provider.dart';
import 'package:legado_ios/widgets/common/confirm_discard.dart';

class ReplaceRuleEditScreen extends StatefulWidget {
  final ReplaceRule? replaceRule;

  const ReplaceRuleEditScreen({super.key, this.replaceRule});

  @override
  State<ReplaceRuleEditScreen> createState() => _ReplaceRuleEditScreenState();
}

class _ReplaceRuleEditScreenState extends State<ReplaceRuleEditScreen> {
  final _formKey = GlobalKey<FormState>();
  bool _isLoading = false;

  // Form controllers
  late TextEditingController _nameController;
  late TextEditingController _patternController;
  late TextEditingController _replacementController;
  late TextEditingController _ruleGroupController;
  late TextEditingController _scopeController;
  late TextEditingController _sortOrderController;
  late TextEditingController _timeoutController;

  bool _isEnabled = true;
  bool _isRegex = false;

  // Test controllers
  final TextEditingController _testTextController = TextEditingController();
  String _testResult = '';

  bool get _isEditing => widget.replaceRule != null;

  bool get _hasChanges {
    final rule = widget.replaceRule;
    return _nameController.text != (rule?.name ?? '') ||
        _patternController.text != (rule?.pattern ?? '') ||
        _replacementController.text != (rule?.replacement ?? '') ||
        _ruleGroupController.text != (rule?.ruleGroup ?? '') ||
        _scopeController.text != (rule?.scope ?? '') ||
        _sortOrderController.text != (rule?.sortOrder.toString() ?? '0') ||
        _timeoutController.text != (rule?.timeout.toString() ?? '3000') ||
        _isEnabled != (rule?.isEnabled ?? true) ||
        _isRegex != (rule?.isRegex ?? false);
  }

  @override
  void initState() {
    super.initState();
    _initializeControllers();
  }

  void _initializeControllers() {
    final rule = widget.replaceRule;

    _nameController = TextEditingController(text: rule?.name ?? '');
    _patternController = TextEditingController(text: rule?.pattern ?? '');
    _replacementController = TextEditingController(
      text: rule?.replacement ?? '',
    );
    _ruleGroupController = TextEditingController(text: rule?.ruleGroup ?? '');
    _scopeController = TextEditingController(text: rule?.scope ?? '');
    _sortOrderController = TextEditingController(
      text: rule?.sortOrder.toString() ?? '0',
    );
    _timeoutController = TextEditingController(
      text: rule?.timeout.toString() ?? '3000',
    );

    _isEnabled = rule?.isEnabled ?? true;
    _isRegex = rule?.isRegex ?? false;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _patternController.dispose();
    _replacementController.dispose();
    _ruleGroupController.dispose();
    _scopeController.dispose();
    _sortOrderController.dispose();
    _timeoutController.dispose();
    _testTextController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? '编辑替换规则' : '添加替换规则'),
        actions: [
          if (_isLoading)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            TextButton(
              onPressed: _save,
              child: Text(
                '保存',
                style: TextStyle(
                  color: theme.colorScheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      body: Form(
        key: _formKey,
        canPop: !_isLoading && !_hasChanges,
        onChanged: () => setState(() {}),
        onPopInvokedWithResult: (didPop, result) async {
          if (!didPop && !_isLoading) {
            await confirmDiscardAndPop(context, '未保存的替换规则将丢失。');
          }
        },
        child: DefaultTabController(
          length: 2,
          child: Column(
            children: [
              const TabBar(
                isScrollable: true,
                tabs: [
                  Tab(text: '规则设置'),
                  Tab(text: '测试规则'),
                ],
              ),
              Expanded(
                child: TabBarView(children: [_buildRuleTab(), _buildTestTab()]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRuleTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          TextFormField(
            controller: _nameController,
            decoration: const InputDecoration(
              labelText: '规则名称 *',
              border: OutlineInputBorder(),
              hintText: '例如：去除广告',
            ),
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '请输入规则名称';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _patternController,
            decoration: const InputDecoration(
              labelText: '匹配模式 *',
              border: OutlineInputBorder(),
              hintText: '要匹配的文本或正则表达式',
            ),
            maxLines: 3,
            validator: (value) {
              if (value == null || value.trim().isEmpty) {
                return '请输入匹配模式';
              }
              if (_isRegex) {
                try {
                  RegExp(value);
                } catch (e) {
                  return '正则表达式格式错误: $e';
                }
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _replacementController,
            decoration: const InputDecoration(
              labelText: '替换内容 *',
              border: OutlineInputBorder(),
              hintText: '替换后的文本（可使用\$1、\$2等引用分组）',
            ),
            maxLines: 3,
            validator: (value) {
              if (value == null) {
                return '请输入替换内容';
              }
              return null;
            },
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _ruleGroupController,
            decoration: const InputDecoration(
              labelText: '分组',
              border: OutlineInputBorder(),
              hintText: '规则分组（可选）',
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            controller: _scopeController,
            decoration: const InputDecoration(
              labelText: '作用域',
              border: OutlineInputBorder(),
              hintText: '限制规则应用的范围（可选）',
            ),
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final Widget sortOrderField = TextFormField(
                controller: _sortOrderController,
                decoration: const InputDecoration(
                  labelText: '排序序号',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                validator: (value) {
                  if (value != null && value.isNotEmpty) {
                    if (int.tryParse(value) == null) {
                      return '请输入有效数字';
                    }
                  }
                  return null;
                },
              );

              final Widget timeoutField = TextFormField(
                controller: _timeoutController,
                decoration: const InputDecoration(
                  labelText: '超时时间(ms)',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.number,
                validator: (value) {
                  if (value != null && value.isNotEmpty) {
                    final timeout = int.tryParse(value);
                    if (timeout == null || timeout < 0) {
                      return '请输入有效的超时时间';
                    }
                  }
                  return null;
                },
              );

              if (constraints.maxWidth < 520) {
                return Column(
                  children: [
                    sortOrderField,
                    const SizedBox(height: 16),
                    timeoutField,
                  ],
                );
              }

              return Row(
                children: [
                  Expanded(child: sortOrderField),
                  const SizedBox(width: 16),
                  Expanded(child: timeoutField),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            title: const Text('启用规则'),
            subtitle: const Text('是否启用此替换规则'),
            value: _isEnabled,
            onChanged: (value) {
              setState(() {
                _isEnabled = value;
              });
            },
          ),
          SwitchListTile(
            title: const Text('正则表达式'),
            subtitle: const Text('将匹配模式作为正则表达式处理'),
            value: _isRegex,
            onChanged: (value) {
              setState(() {
                _isRegex = value;
              });
              // Re-validate pattern when regex mode changes
              _formKey.currentState?.validate();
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
                    '使用说明',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '• 匹配模式：要替换的文本或正则表达式\n'
                    '• 替换内容：替换后的文本，正则模式下可使用 \$1、\$2 引用分组\n'
                    '• 作用域：限制规则的应用范围，如 "title" 仅在标题中应用\n'
                    '• 排序序号：数值越小优先级越高\n'
                    '• 正则表达式示例：\n'
                    '  - 匹配：(\\d{4})年(\\d{1,2})月\n'
                    '  - 替换：\$1-\$2',
                    style: TextStyle(
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTestTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          '测试文本:',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _testTextController,
          decoration: const InputDecoration(
            border: OutlineInputBorder(),
            hintText: '输入要测试的文本...',
          ),
          minLines: 4,
          maxLines: 8,
          textAlignVertical: TextAlignVertical.top,
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (BuildContext context, BoxConstraints constraints) {
            final Widget testButton = ElevatedButton.icon(
              onPressed: _testRule,
              icon: const Icon(Icons.play_arrow),
              label: const Text('测试规则'),
            );
            final Widget clearButton = OutlinedButton.icon(
              onPressed: () {
                _testTextController.clear();
                setState(() {
                  _testResult = '';
                });
              },
              icon: const Icon(Icons.clear),
              label: const Text('清空'),
            );

            if (constraints.maxWidth < 420) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [testButton, const SizedBox(height: 12), clearButton],
              );
            }

            return Row(
              children: [
                Expanded(child: testButton),
                const SizedBox(width: 16),
                Expanded(child: clearButton),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        const Text(
          '测试结果:',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        Container(
          constraints: const BoxConstraints(minHeight: 120),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            _testResult.isEmpty ? '点击"测试规则"查看结果' : _testResult,
            style: TextStyle(
              color: _testResult.isEmpty
                  ? Theme.of(context).colorScheme.onSurfaceVariant
                  : Theme.of(context).colorScheme.onSurface,
              fontFamily: 'monospace',
            ),
          ),
        ),
        const SizedBox(height: 16),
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
                    Text(
                      '当前规则预览:',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: primaryColor,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text('匹配: ${_patternController.text}'),
                    Text('替换: ${_replacementController.text}'),
                    Text('正则: ${_isRegex ? "是" : "否"}'),
                  ],
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  void _testRule() {
    final pattern = _patternController.text.trim();
    final replacement = _replacementController.text;
    final testText = _testTextController.text;

    if (pattern.isEmpty) {
      setState(() {
        _testResult = '错误：匹配模式不能为空';
      });
      return;
    }

    if (testText.isEmpty) {
      setState(() {
        _testResult = '错误：测试文本不能为空';
      });
      return;
    }

    try {
      String result;
      if (_isRegex) {
        final regex = RegExp(pattern, multiLine: true);
        result = testText.replaceAll(regex, replacement);
      } else {
        result = testText.replaceAll(pattern, replacement);
      }

      setState(() {
        _testResult = result;
      });
    } catch (e) {
      setState(() {
        _testResult = '错误：$e';
      });
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    setState(() {
      _isLoading = true;
    });

    try {
      final replaceRule = ReplaceRule(
        id: widget.replaceRule?.id ?? DateTime.now().millisecondsSinceEpoch,
        name: _nameController.text.trim(),
        pattern: _patternController.text.trim(),
        replacement: _replacementController.text,
        ruleGroup: _ruleGroupController.text.trim().isEmpty
            ? null
            : _ruleGroupController.text.trim(),
        scope: _scopeController.text.trim().isEmpty
            ? null
            : _scopeController.text.trim(),
        isEnabled: _isEnabled,
        isRegex: _isRegex,
        sortOrder: int.tryParse(_sortOrderController.text) ?? 0,
        timeout: int.tryParse(_timeoutController.text) ?? 3000,
      );

      final provider = context.read<ReplaceRuleProvider>();
      if (_isEditing) {
        await provider.updateReplaceRule(replaceRule);
      } else {
        await provider.addReplaceRule(replaceRule);
      }

      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_isEditing ? '更新成功' : '添加成功')));
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败: $e')));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }
}
