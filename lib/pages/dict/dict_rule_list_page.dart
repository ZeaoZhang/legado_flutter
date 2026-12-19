import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Dictionary rule management page
class DictRuleListPage extends StatefulWidget {
  const DictRuleListPage({super.key});

  @override
  State<DictRuleListPage> createState() => _DictRuleListPageState();
}

class _DictRuleListPageState extends State<DictRuleListPage> {
  String _searchKeyword = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<DictProvider>().loadDictRules();
    });
  }

  @override
  Widget build(BuildContext context) {
    final colorTokens = AppColorTokens.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('词典管理'),
        actions: [
          IconButton(
            icon: const Icon(Icons.history),
            onPressed: () => _navigateToHistory(),
            tooltip: '查询历史',
          ),
          IconButton(
            icon: const Icon(Icons.add),
            onPressed: () => _navigateToEdit(null),
            tooltip: '添加词典',
          ),
          PopupMenuButton<String>(
            tooltip: '词典管理操作',
            onSelected: _handleMenuAction,
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'import',
                child: ListTile(
                  leading: Icon(Icons.download),
                  title: Text('导入词典规则'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem(
                value: 'export',
                child: ListTile(
                  leading: Icon(Icons.upload),
                  title: Text('导出词典规则'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem(
                value: 'enable_all',
                child: ListTile(
                  leading: Icon(Icons.check_circle),
                  title: Text('启用全部'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              const PopupMenuItem(
                value: 'disable_all',
                child: ListTile(
                  leading: Icon(Icons.cancel),
                  title: Text('禁用全部'),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
              PopupMenuItem(
                value: 'delete_all',
                child: ListTile(
                  leading: Icon(
                    Icons.delete_sweep,
                    color: colorTokens.destructive,
                  ),
                  title: Text(
                    '删除全部',
                    style: TextStyle(color: colorTokens.destructive),
                  ),
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ],
          ),
        ],
      ),
      body: Consumer<DictProvider>(
        builder: (context, provider, child) {
          if (provider.isLoading) {
            return const Center(child: CircularProgressIndicator());
          }

          if (provider.error != null) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.error_outline, size: 64, color: colorTokens.error),
                  const SizedBox(height: 16),
                  Text(
                    '加载失败: ${provider.error}',
                    style: const TextStyle(fontSize: 16),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 16),
                  ElevatedButton(
                    onPressed: () => provider.loadDictRules(),
                    child: const Text('重试'),
                  ),
                ],
              ),
            );
          }

          return Column(
            children: [
              // Search and stats bar
              Container(
                padding: const EdgeInsets.all(16),
                color: Theme.of(context).cardColor,
                child: Column(
                  children: [
                    // Search field
                    TextField(
                      decoration: const InputDecoration(
                        hintText: '搜索词典名称或URL',
                        prefixIcon: Icon(Icons.search),
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (value) {
                        setState(() {
                          _searchKeyword = value;
                        });
                      },
                    ),
                    const SizedBox(height: 12),

                    // Statistics
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildStatChip(
                          '总计',
                          provider.dictRules.length,
                          Theme.of(context).colorScheme.primary,
                        ),
                        _buildStatChip(
                          '启用',
                          provider.enabledDictRules.length,
                          colorTokens.success,
                        ),
                        _buildStatChip(
                          '禁用',
                          provider.dictRules.length -
                              provider.enabledDictRules.length,
                          colorTokens.warning,
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              // Dictionary list
              Expanded(child: _buildDictList(provider)),
            ],
          );
        },
      ),
    );
  }

  Widget _buildStatChip(String label, int count, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(
          color: Theme.of(context).colorScheme.onSurface,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }

  Widget _buildDictList(DictProvider provider) {
    var rules = provider.dictRules;

    // Apply search filter
    if (_searchKeyword.isNotEmpty) {
      rules = provider.searchDictRules(_searchKeyword);
    }

    if (rules.isEmpty) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              _searchKeyword.isNotEmpty ? Icons.search_off : Icons.book,
              size: 64,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              _searchKeyword.isNotEmpty ? '没有找到匹配的词典' : '暂无词典规则',
              style: TextStyle(
                fontSize: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            if (_searchKeyword.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                '点击右上角 + 号添加词典',
                style: TextStyle(
                  fontSize: 14,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      );
    }

    return ReorderableListView.builder(
      itemCount: rules.length,
      onReorder: (oldIndex, newIndex) {
        provider.reorderDictRules(oldIndex, newIndex);
      },
      itemBuilder: (context, index) {
        final rule = rules[index];
        return _buildDictRuleItem(rule, provider, index);
      },
    );
  }

  Widget _buildDictRuleItem(DictRule rule, DictProvider provider, int index) {
    final colorTokens = AppColorTokens.of(context);
    return Card(
      key: ValueKey(rule.name),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => _navigateToEdit(rule),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final bool isCompact = constraints.maxWidth < 460;

              final Widget leading = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag handle
                  ReorderableDragStartListener(
                    index: index,
                    child: SizedBox.square(
                      dimension: 44,
                      child: Icon(
                        Icons.drag_handle,
                        semanticLabel: '拖动调整词典顺序',
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // Status indicator
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: rule.enabled
                        ? colorTokens.success
                        : Theme.of(context).colorScheme.secondary,
                    child: Text(
                      '${rule.sortNumber}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              );

              final Widget info = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    rule.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    rule.urlRule,
                    maxLines: isCompact ? 2 : 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                  if (rule.showRule.isNotEmpty)
                    Text(
                      '规则: ${rule.showRule}',
                      maxLines: isCompact ? 2 : 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  Text(
                    '更新: ${rule.formattedLastUpdateTime}',
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              );

              final Widget actionBar = Wrap(
                spacing: 4,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.end,
                children: [
                  Semantics(
                    label: '启用${rule.name}',
                    child: Switch(
                      value: rule.enabled,
                      onChanged: (_) =>
                          provider.toggleDictRuleEnabled(rule.name),
                    ),
                  ),
                  PopupMenuButton<String>(
                    tooltip: '${rule.name}的操作',
                    onSelected: (value) =>
                        _handleRuleAction(value, rule, provider),
                    itemBuilder: (context) => [
                      const PopupMenuItem(
                        value: 'test',
                        child: ListTile(
                          leading: Icon(Icons.play_arrow),
                          title: Text('测试'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      const PopupMenuItem(
                        value: 'edit',
                        child: ListTile(
                          leading: Icon(Icons.edit),
                          title: Text('编辑'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'delete',
                        child: ListTile(
                          leading: Icon(
                            Icons.delete,
                            color: colorTokens.destructive,
                          ),
                          title: Text(
                            '删除',
                            style: TextStyle(color: colorTokens.destructive),
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ],
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        leading,
                        const SizedBox(width: 12),
                        Expanded(child: info),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerRight, child: actionBar),
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  leading,
                  const SizedBox(width: 12),
                  Expanded(child: info),
                  const SizedBox(width: 12),
                  actionBar,
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  void _handleMenuAction(String action) async {
    final provider = Provider.of<DictProvider>(context, listen: false);

    switch (action) {
      case 'import':
        _showImportDialog();
        break;
      case 'export':
        await _exportDictRules(provider);
        break;
      case 'enable_all':
        await provider.enableAllDictRules();
        _showMessage('已启用所有词典');
        break;
      case 'disable_all':
        await provider.disableAllDictRules();
        _showMessage('已禁用所有词典');
        break;
      case 'delete_all':
        _showDeleteAllDialog(provider);
        break;
    }
  }

  void _handleRuleAction(String action, DictRule rule, DictProvider provider) {
    switch (action) {
      case 'test':
        _testDictRule(rule, provider);
        break;
      case 'edit':
        _navigateToEdit(rule);
        break;
      case 'delete':
        _showDeleteDialog(rule, provider);
        break;
    }
  }

  void _testDictRule(DictRule rule, DictProvider provider) async {
    _showMessage('正在测试词典...');

    final result = await provider.testDictRule(rule, testWord: 'test');
    final success = result.$1;
    final responseTime = result.$2;
    final error = result.$3;

    if (mounted) {
      if (success) {
        _showMessage('测试成功 (响应时间: ${responseTime}ms)');
      } else {
        _showMessage('测试失败: $error', isError: true);
      }
    }
  }

  void _navigateToEdit(DictRule? rule) async {
    final result = await context.pushToDictRuleEdit(rule);

    if (result != null && mounted) {
      final provider = Provider.of<DictProvider>(context, listen: false);
      if (rule == null) {
        await provider.addDictRule(result);
        _showMessage('词典添加成功');
      } else {
        await provider.updateDictRule(result);
        _showMessage('词典更新成功');
      }
    }
  }

  void _navigateToHistory() {
    context.goToDictQueryHistory();
  }

  void _showDeleteDialog(DictRule rule, DictProvider provider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('删除词典'),
        content: Text('确定要删除词典"${rule.name}"吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await provider.deleteDictRule(rule.name);
              _showMessage('词典已删除');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showDeleteAllDialog(DictProvider provider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('删除所有词典'),
        content: const Text('确定要删除所有词典吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await provider.deleteAllDictRules();
              _showMessage('已删除所有词典');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  Future<void> _showImportDialog() async {
    final provider = Provider.of<DictProvider>(context, listen: false);
    final platform = Theme.of(context).platform;
    final isDesktop =
        platform == TargetPlatform.macOS ||
        platform == TargetPlatform.windows ||
        platform == TargetPlatform.linux;

    final shouldPick = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('导入词典规则'),
        content: const Text('支持导入JSON格式的词典规则文件'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('选择文件'),
          ),
        ],
      ),
    );

    if (shouldPick != true) return;

    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['json'],
      allowMultiple: false,
      withData: !isDesktop,
    );

    if (result == null || result.files.isEmpty) return;

    final file = result.files.first;
    try {
      String content;
      if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else if (file.bytes != null) {
        content = utf8.decode(file.bytes!);
      } else {
        _showMessage('导入失败: 无法读取文件内容', isError: true);
        return;
      }

      final json = jsonDecode(content);
      List<Map<String, dynamic>> jsonList;
      if (json is List) {
        jsonList = json
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
      } else if (json is Map) {
        jsonList = [Map<String, dynamic>.from(json)];
      } else {
        _showMessage('导入失败: 文件格式错误', isError: true);
        return;
      }

      await provider.importDictRules(jsonList);
      _showMessage('已导入 ${jsonList.length} 条词典规则');
    } catch (e) {
      _showMessage('导入失败: 文件格式错误', isError: true);
    }
  }

  Future<void> _exportDictRules(DictProvider provider) async {
    try {
      final rules = provider.exportDictRules();
      if (rules.isEmpty) {
        _showMessage('没有可导出的词典规则');
        return;
      }

      final jsonString = const JsonEncoder.withIndent('  ').convert(rules);

      final directory = await getApplicationDocumentsDirectory();
      final timestamp = DateTime.now().millisecondsSinceEpoch;
      final file = File('${directory.path}/dict_rules_$timestamp.json');
      await file.writeAsString(jsonString);

      if (!mounted) return;
      final shared = await ShareHelper.shareFile(
        file.path,
        context: context,
        text: '词典规则导出',
      );
      if (!mounted || !shared) return;

      _showMessage('已导出 ${rules.length} 条词典规则');
    } catch (e) {
      _showMessage('导出失败: $e', isError: true);
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? AppColorTokens.of(context).error : null,
      ),
    );
  }
}
