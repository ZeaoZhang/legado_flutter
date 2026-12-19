import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/apis/source/book_source_debug_service.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// Book source list item widget
class BookSourceListItem extends StatelessWidget {
  const BookSourceListItem({
    super.key,
    required this.source,
    required this.onTap,
    this.onLongPress,
    this.onToggleEnabled,
    this.onEdit,
    this.onDelete,
    this.onDebug,
    this.isSelected = false,
    this.showActions = true,
  });

  final BookSource source;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final ValueChanged<bool>? onToggleEnabled;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;
  final VoidCallback? onDebug;
  final bool isSelected;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      elevation: isSelected ? 4 : 1,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final isCompact = constraints.maxWidth < 520;

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSourceInfo(
                      context,
                      theme,
                      colorScheme,
                      compact: true,
                    ),
                    if (_hasBottomActions) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          if (onToggleEnabled != null) ...[
                            Switch(
                              value: source.enabled,
                              onChanged: onToggleEnabled,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                            ),
                            const SizedBox(width: 8),
                          ],
                          const Spacer(),
                          if (showActions && !isSelected) _buildActionMenu(),
                          if (isSelected) _buildSelectedIndicator(colorScheme),
                        ],
                      ),
                    ],
                  ],
                );
              }

              return Row(
                children: [
                  if (onToggleEnabled != null) ...[
                    Switch(
                      value: source.enabled,
                      onChanged: onToggleEnabled,
                      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: _buildSourceInfo(
                      context,
                      theme,
                      colorScheme,
                      compact: false,
                    ),
                  ),
                  if (showActions && !isSelected) _buildActionMenu(),
                  if (isSelected) _buildSelectedIndicator(colorScheme),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  bool get _hasBottomActions =>
      onToggleEnabled != null || (showActions && !isSelected) || isSelected;

  Widget _buildSourceInfo(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme, {
    required bool compact,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildTitleRow(context, theme, colorScheme, compact: compact),
        const SizedBox(height: 4),
        Text(
          source.bookSourceUrl,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurface.withValues(alpha: 0.6),
          ),
          maxLines: compact ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
        if (source.bookSourceComment != null &&
            source.bookSourceComment!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              source.bookSourceComment!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colorScheme.onSurface.withValues(alpha: 0.5),
                fontStyle: FontStyle.italic,
              ),
              maxLines: compact ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  Widget _buildTitleRow(
    BuildContext context,
    ThemeData theme,
    ColorScheme colorScheme, {
    required bool compact,
  }) {
    final hasGroup =
        source.bookSourceGroup != null && source.bookSourceGroup!.isNotEmpty;

    if (!hasGroup) {
      return Text(
        source.bookSourceName,
        style: theme.textTheme.bodyLarge?.copyWith(fontWeight: FontWeight.w500),
        maxLines: compact ? 2 : 1,
        overflow: TextOverflow.ellipsis,
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final shouldWrapGroup = compact || constraints.maxWidth < 280;
        final maxGroupWidth = math.min(
          constraints.maxWidth * (shouldWrapGroup ? 0.9 : 0.42),
          180.0,
        );

        final groupChip = Container(
          constraints: BoxConstraints(maxWidth: maxGroupWidth),
          margin: EdgeInsets.only(left: shouldWrapGroup ? 0 : 8),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          decoration: BoxDecoration(
            color: colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            source.bookSourceGroup!,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colorScheme.onPrimaryContainer,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        );

        if (shouldWrapGroup) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                source.bookSourceName,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 6),
              groupChip,
            ],
          );
        }

        return Row(
          children: [
            Expanded(
              child: Text(
                source.bookSourceName,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w500,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            groupChip,
          ],
        );
      },
    );
  }

  Widget _buildActionMenu() {
    return PopupMenuButton<String>(
      onSelected: (value) {
        switch (value) {
          case 'edit':
            onEdit?.call();
            break;
          case 'debug':
            onDebug?.call();
            break;
          case 'delete':
            onDelete?.call();
            break;
        }
      },
      itemBuilder: (context) => [
        if (onEdit != null)
          const PopupMenuItem(
            value: 'edit',
            child: ListTile(
              leading: Icon(Icons.edit),
              title: Text('编辑'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (onDebug != null)
          const PopupMenuItem(
            value: 'debug',
            child: ListTile(
              leading: Icon(Icons.bug_report),
              title: Text('调试'),
              contentPadding: EdgeInsets.zero,
            ),
          ),
        if (onDelete != null)
          const PopupMenuItem(
            value: 'delete',
            child: ListTile(
              leading: Icon(Icons.delete, color: Colors.red),
              title: Text('删除', style: TextStyle(color: Colors.red)),
              contentPadding: EdgeInsets.zero,
            ),
          ),
      ],
    );
  }

  Widget _buildSelectedIndicator(ColorScheme colorScheme) {
    return Icon(
      Icons.check_circle,
      color: colorScheme.primary,
      semanticLabel: '已选择',
    );
  }
}

/// Book source group chip
class BookSourceGroupChip extends StatelessWidget {
  const BookSourceGroupChip({
    super.key,
    required this.groupName,
    required this.count,
    required this.isSelected,
    required this.onTap,
  });

  final String groupName;
  final int count;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return FilterChip(
      label: Text('$groupName ($count)'),
      selected: isSelected,
      onSelected: (_) => onTap(),
      selectedColor: colorScheme.primaryContainer,
      backgroundColor: colorScheme.surfaceContainerHighest,
      labelStyle: TextStyle(
        color: isSelected
            ? colorScheme.onPrimaryContainer
            : colorScheme.onSurfaceVariant,
      ),
    );
  }
}

/// Book source import/export buttons
class SourceImportExportButtons extends StatelessWidget {
  const SourceImportExportButtons({
    super.key,
    required this.onImportFile,
    required this.onImportUrl,
    required this.onExport,
    required this.onScan,
  });

  final VoidCallback onImportFile;
  final VoidCallback onImportUrl;
  final VoidCallback onExport;
  final VoidCallback onScan;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double buttonWidth = constraints.maxWidth < 360
            ? math.max((constraints.maxWidth - 12) / 2, 0).toDouble()
            : math.min((constraints.maxWidth - 36) / 4, 100.0).toDouble();

        return Wrap(
          alignment: WrapAlignment.spaceEvenly,
          runAlignment: WrapAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: buttonWidth,
              child: _buildButton(
                context,
                icon: Icons.file_upload,
                label: '导入文件',
                onTap: onImportFile,
              ),
            ),
            SizedBox(
              width: buttonWidth,
              child: _buildButton(
                context,
                icon: Icons.link,
                label: '导入链接',
                onTap: onImportUrl,
              ),
            ),
            SizedBox(
              width: buttonWidth,
              child: _buildButton(
                context,
                icon: Icons.qr_code_scanner,
                label: '扫码导入',
                onTap: onScan,
              ),
            ),
            SizedBox(
              width: buttonWidth,
              child: _buildButton(
                context,
                icon: Icons.file_download,
                label: '导出',
                onTap: onExport,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _buildButton(
    BuildContext context, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 28, semanticLabel: label),
            const SizedBox(height: 4),
            Text(
              label,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Book source debug dialog
class SourceDebugDialog extends StatefulWidget {
  const SourceDebugDialog({
    super.key,
    required this.source,
    this.initialInput,
    this.initialStepType = DebugStepType.search,
  });

  final BookSource source;
  final String? initialInput;
  final DebugStepType initialStepType;

  @override
  State<SourceDebugDialog> createState() => _SourceDebugDialogState();
}

class _SourceDebugDialogState extends State<SourceDebugDialog> {
  final TextEditingController _urlController = TextEditingController();
  final List<String> _logs = [];
  bool _isDebugging = false;
  late DebugStepType _stepType;

  @override
  void initState() {
    super.initState();
    _stepType = widget.initialStepType;
    _urlController.text =
        widget.initialInput ?? _defaultInputForStep(_stepType);
  }

  @override
  void dispose() {
    _urlController.dispose();
    super.dispose();
  }

  String _defaultInputForStep(DebugStepType stepType) {
    switch (stepType) {
      case DebugStepType.search:
        return widget.source.ruleSearch?.checkKeyWord?.trim().isNotEmpty == true
            ? widget.source.ruleSearch!.checkKeyWord!.trim()
            : '玄幻';
      case DebugStepType.explore:
        return widget.source.exploreUrl
                ?.split('\n')
                .map((line) => line.trim())
                .firstWhere((line) => line.isNotEmpty, orElse: () => '') ??
            '';
      case DebugStepType.bookInfo:
        return '';
      case DebugStepType.toc:
        return '++';
      case DebugStepType.content:
        return '--';
      case DebugStepType.connectivity:
        return '';
    }
  }

  String _debugInput() {
    final value = _urlController.text.trim();
    switch (_stepType) {
      case DebugStepType.toc:
        if (value.isEmpty || value == '++') {
          return '++${widget.source.bookSourceUrl}';
        }
        return value.startsWith('++') ? value : '++$value';
      case DebugStepType.content:
        if (value.isEmpty || value == '--') {
          return '--${widget.source.bookSourceUrl}';
        }
        return value.startsWith('--') ? value : '--$value';
      case DebugStepType.bookInfo:
        return value.isEmpty ? widget.source.bookSourceUrl : value;
      case DebugStepType.explore:
      case DebugStepType.search:
      case DebugStepType.connectivity:
        return value;
    }
  }

  List<DebugStepType> get _steps {
    if (_stepType == DebugStepType.connectivity) {
      return const [DebugStepType.connectivity];
    }
    return [_stepType];
  }

  String get _inputLabel {
    switch (_stepType) {
      case DebugStepType.search:
        return '搜索关键字';
      case DebugStepType.explore:
        return '发现分类或地址';
      case DebugStepType.bookInfo:
        return '详情页URL';
      case DebugStepType.toc:
        return '目录URL';
      case DebugStepType.content:
        return '章节URL';
      case DebugStepType.connectivity:
        return '测试输入';
    }
  }

  String get _inputHint {
    switch (_stepType) {
      case DebugStepType.search:
        return '输入关键词，例如 玄幻';
      case DebugStepType.explore:
        return '可输入 分类::URL';
      case DebugStepType.bookInfo:
        return '输入书籍详情页URL';
      case DebugStepType.toc:
        return '输入目录URL，++ 前缀会自动补齐';
      case DebugStepType.content:
        return '输入章节URL，-- 前缀会自动补齐';
      case DebugStepType.connectivity:
        return '留空即可测试书源主页';
    }
  }

  void _startDebug() async {
    setState(() {
      _isDebugging = true;
      _logs.clear();
      _logs.add('开始调试书源: ${widget.source.bookSourceName}');
      _logs.add('输入: ${_debugInput()}');
    });

    try {
      final debugService = BookSourceDebugService.instance;
      final config = DebugConfig(
        testKeyword: _debugInput().isNotEmpty ? _debugInput() : '玄幻',
        steps: _steps,
      );
      final result = await debugService.startDebugSession(
        widget.source,
        customInput: _debugInput(),
        config: config,
      );

      if (mounted) {
        setState(() {
          // 将日志条目转换为字符串
          for (final log in result.logs) {
            _logs.add('[${log.formattedTime}] ${log.message}');
          }
          _logs.add('调试完成: ${result.isSuccessful ? "成功" : "失败"}');
          _isDebugging = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _logs.add('调试出错: $e');
          _isDebugging = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.7,
      minHeight: 360,
      maxHeight: 640,
    );

    return Dialog(
      child: Container(
        width: MediaQuery.of(context).size.width * 0.9,
        height: dialogHeight,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '调试书源',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildStepChip(DebugStepType.search, '搜索'),
                _buildStepChip(DebugStepType.explore, '发现'),
                _buildStepChip(DebugStepType.bookInfo, '详情'),
                _buildStepChip(DebugStepType.toc, '目录'),
                _buildStepChip(DebugStepType.content, '正文'),
              ],
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _urlController,
              decoration: InputDecoration(
                labelText: _inputLabel,
                hintText: _inputHint,
                border: const OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            ElevatedButton.icon(
              onPressed: _isDebugging ? null : _startDebug,
              icon: _isDebugging
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                      ),
                    )
                  : const Icon(Icons.play_arrow),
              label: Text(_isDebugging ? '调试中...' : '开始调试'),
            ),
            const SizedBox(height: 16),
            Text('调试日志', style: Theme.of(context).textTheme.titleMedium),
            const Divider(),
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Colors.black87,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: ListView.builder(
                  itemCount: _logs.length,
                  itemBuilder: (context, index) {
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        _logs[index],
                        style: const TextStyle(
                          color: Colors.green,
                          fontFamily: 'monospace',
                          fontSize: 12,
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: _logs.join('\n')));
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('日志已复制到剪贴板')));
                  },
                  child: const Text('复制日志'),
                ),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('关闭'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildStepChip(DebugStepType stepType, String label) {
    return ChoiceChip(
      label: Text(label),
      selected: _stepType == stepType,
      onSelected: _isDebugging
          ? null
          : (selected) {
              if (!selected) return;
              setState(() {
                _stepType = stepType;
                _urlController.text = _defaultInputForStep(stepType);
              });
            },
    );
  }
}

/// Source rule syntax helper
class SourceRuleSyntaxHelper extends StatelessWidget {
  const SourceRuleSyntaxHelper({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return ExpansionTile(
      leading: const Icon(Icons.help_outline),
      title: const Text('规则语法帮助'),
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildSyntaxItem(
                theme,
                'XPath',
                '//div[@class="content"]//text()',
                '使用XPath语法选择元素',
              ),
              const SizedBox(height: 12),
              _buildSyntaxItem(
                theme,
                'JSONPath',
                '\$.data[*].title',
                '使用JSONPath解析JSON数据',
              ),
              const SizedBox(height: 12),
              _buildSyntaxItem(
                theme,
                'CSS选择器',
                'div.content > p',
                '使用CSS选择器选择元素',
              ),
              const SizedBox(height: 12),
              _buildSyntaxItem(
                theme,
                '正则表达式',
                '<title>(.*?)</title>',
                '使用正则表达式提取内容',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSyntaxItem(
    ThemeData theme,
    String title,
    String example,
    String description,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: Colors.grey.shade100,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            example,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          description,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.7),
          ),
        ),
      ],
    );
  }
}
