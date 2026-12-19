import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/debug/debug_models.dart';
import 'package:legado_ios/providers/debug/book_source_debug_provider.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Variable inspector panel for debugging
class DebugVariableInspector extends StatefulWidget {
  const DebugVariableInspector({super.key});

  @override
  State<DebugVariableInspector> createState() => _DebugVariableInspectorState();
}

class _DebugVariableInspectorState extends State<DebugVariableInspector> {
  bool _expandAll = false;
  final _expansionOverrides = <String>{};
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceDebugProvider>(
      builder: (context, provider, child) {
        final variables = provider.variables;

        return Column(
          children: [
            // Search bar
            _buildSearchBar(),

            const Divider(height: 1),

            // Variables tree
            Expanded(
              child: variables.isEmpty
                  ? _buildEmptyState()
                  : _buildVariableTree(variables),
            ),

            // Footer
            _buildFooter(variables),
          ],
        );
      },
    );
  }

  Widget _buildSearchBar() {
    final theme = Theme.of(context);

    return Container(
      padding: const EdgeInsets.all(12),
      color: theme.cardColor,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact =
              constraints.maxWidth < 360 ||
              ResponsiveUtils.isSmallScreen(context);

          final searchField = TextField(
            controller: _searchController,
            decoration: InputDecoration(
              hintText: '搜索变量名...',
              prefixIcon: const Icon(Icons.search, size: 20),
              suffixIcon: _searchQuery.isNotEmpty
                  ? IconButton(
                      tooltip: '清空变量搜索',
                      icon: const Icon(Icons.clear, size: 20),
                      constraints: const BoxConstraints(
                        minWidth: 44,
                        minHeight: 44,
                      ),
                      padding: EdgeInsets.zero,
                      onPressed: () {
                        _searchController.clear();
                        setState(() {
                          _searchQuery = '';
                        });
                      },
                    )
                  : null,
              border: const OutlineInputBorder(),
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 8,
              ),
            ),
            onChanged: (value) {
              setState(() {
                _searchQuery = value.toLowerCase();
              });
            },
          );

          final collapse = _expandAll || _expansionOverrides.isNotEmpty;
          final toggleButton = IconButton(
            icon: Icon(collapse ? Icons.unfold_less : Icons.unfold_more),
            tooltip: collapse ? '全部折叠' : '全部展开',
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.zero,
            onPressed: () {
              setState(() {
                _expandAll = !collapse;
                _expansionOverrides.clear();
              });
            },
          );

          if (isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                searchField,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: toggleButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: searchField),
              const SizedBox(width: 8),
              toggleButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.code_off,
              size: 64,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text('暂无变量', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(
              '调试过程中的变量将显示在这里',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVariableTree(Map<String, dynamic> variables) {
    // Convert to DebugVariable list
    final variableList = variables.entries.map((entry) {
      return DebugVariable.fromValue(entry.key, entry.value);
    }).toList();

    // Apply search filter
    final filteredVariables = _searchQuery.isEmpty
        ? variableList
        : variableList.where((v) {
            return v.name.toLowerCase().contains(_searchQuery) ||
                v.displayValue.toLowerCase().contains(_searchQuery);
          }).toList();

    if (filteredVariables.isEmpty && _searchQuery.isNotEmpty) {
      final theme = Theme.of(context);
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.search_off,
                size: 48,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 16),
              Text(
                '没有找到匹配的变量',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      );
    }

    // Build only visible rows, even for expanded lists with many children.
    final rows = <(DebugVariable, String, int, bool)>[];
    void append(DebugVariable variable, String path, int depth) {
      final expanded = _expandAll != _expansionOverrides.contains(path);
      rows.add((variable, path, depth, expanded));
      if (!expanded || variable.children == null) return;
      for (final child in variable.children!) {
        final separator = variable.type == 'List' ? '' : '.';
        append(child, '$path$separator${child.name}', depth + 1);
      }
    }

    for (final variable in filteredVariables) {
      append(variable, variable.name, 0);
    }
    return ListView.builder(
      padding: const EdgeInsets.all(8),
      itemCount: rows.length,
      itemBuilder: (context, index) {
        final (variable, path, depth, expanded) = rows[index];
        return _buildVariableItem(variable, path, depth, expanded);
      },
    );
  }

  Widget _buildVariableItem(
    DebugVariable variable,
    String path,
    int depth,
    bool isExpanded,
  ) {
    final hasChildren =
        variable.isExpandable && variable.children?.isNotEmpty == true;

    return Container(
      margin: EdgeInsets.only(left: depth.clamp(0, 4) * 12.0, bottom: 4),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Theme.of(context).dividerColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: hasChildren
                ? () {
                    setState(() {
                      if (!_expansionOverrides.remove(path)) {
                        _expansionOverrides.add(path);
                      }
                    });
                  }
                : null,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 380;
                  final isVeryCompact = constraints.maxWidth < 300;

                  final leading = SizedBox(
                    width: 44,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (hasChildren)
                          Icon(
                            isExpanded
                                ? Icons.arrow_drop_down
                                : Icons.arrow_right,
                            size: 20,
                          )
                        else
                          const SizedBox(width: 20),
                        const SizedBox(width: 8),
                        Icon(
                          _getTypeIcon(variable.type),
                          size: 16,
                          color: _getTypeColor(variable.type),
                        ),
                      ],
                    ),
                  );

                  final nameSection = Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        variable.name,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: isVeryCompact ? 2 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        variable.type,
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          fontFamily: 'monospace',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  );

                  final valueSection = SelectableText(
                    variable.displayValue,
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                      fontFamily: 'monospace',
                    ),
                    maxLines: isCompact ? 5 : 3,
                  );

                  final copyButton = IconButton(
                    icon: const Icon(Icons.copy, size: 16),
                    tooltip: '复制变量：$path',
                    constraints: const BoxConstraints(
                      minWidth: 48,
                      minHeight: 48,
                    ),
                    padding: EdgeInsets.zero,
                    onPressed: () =>
                        _copyToClipboard(variable.value.toString()),
                  );

                  if (isCompact) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (isVeryCompact)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              leading,
                              const SizedBox(width: 8),
                              Expanded(child: nameSection),
                            ],
                          )
                        else
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              leading,
                              const SizedBox(width: 8),
                              Expanded(child: nameSection),
                              const SizedBox(width: 8),
                              copyButton,
                            ],
                          ),
                        if (isVeryCompact) ...[
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: copyButton,
                          ),
                        ],
                        const SizedBox(height: 8),
                        Padding(
                          padding: const EdgeInsets.only(left: 52),
                          child: valueSection,
                        ),
                      ],
                    );
                  }

                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      leading,
                      const SizedBox(width: 8),
                      Expanded(child: nameSection),
                      const SizedBox(width: 8),
                      Expanded(flex: 2, child: valueSection),
                      const SizedBox(width: 8),
                      copyButton,
                    ],
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(Map<String, dynamic> variables) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
      ),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Icon(
            Icons.code,
            size: 16,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          Text(
            '共 ${variables.length} 个变量',
            style: TextStyle(
              fontSize: 12,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  IconData _getTypeIcon(String type) {
    switch (type.toLowerCase()) {
      case 'string':
        return Icons.text_fields;
      case 'int':
      case 'double':
      case 'num':
        return Icons.pin;
      case 'bool':
        return Icons.toggle_on;
      case 'list':
        return Icons.list;
      case 'map':
        return Icons.data_object;
      case 'null':
        return Icons.block;
      default:
        return Icons.code;
    }
  }

  Color _getTypeColor(String type) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    final colors = AppColorTokens.of(context);
    switch (type.toLowerCase()) {
      case 'string':
        return colors.success;
      case 'int':
      case 'double':
      case 'num':
        return primaryColor;
      case 'bool':
        return Colors.purple;
      case 'list':
        return colors.warning;
      case 'map':
        return Colors.teal;
      case 'null':
        return Colors.grey;
      default:
        return Colors.brown;
    }
  }

  void _copyToClipboard(String text) {
    Clipboard.setData(ClipboardData(text: text));
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制到剪贴板'), duration: Duration(seconds: 1)),
    );
  }
}
