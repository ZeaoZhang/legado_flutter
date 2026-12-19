import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_html/flutter_html.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// Dictionary query dialog for word lookup
class DictQueryDialog extends StatefulWidget {
  final String initialWord;

  const DictQueryDialog({super.key, required this.initialWord});

  @override
  State<DictQueryDialog> createState() => _DictQueryDialogState();
}

class _DictQueryDialogState extends State<DictQueryDialog>
    with SingleTickerProviderStateMixin {
  late TextEditingController _wordController;
  late TabController _tabController;
  List<DictRule> _enabledRules = [];

  @override
  void initState() {
    super.initState();
    _wordController = TextEditingController(text: widget.initialWord);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDictionaries();
    });
  }

  Future<void> _loadDictionaries() async {
    final provider = Provider.of<DictProvider>(context, listen: false);
    await provider.loadDictRules();

    setState(() {
      _enabledRules = provider.enabledDictRules;
    });

    if (_enabledRules.isNotEmpty) {
      _tabController = TabController(length: _enabledRules.length, vsync: this);
      if (widget.initialWord.trim().isNotEmpty) {
        _performQuery();
      }
    }
  }

  @override
  void dispose() {
    _wordController.dispose();
    if (_enabledRules.isNotEmpty) {
      _tabController.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final double dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.82,
      minHeight: 360,
      maxHeight: 720,
      verticalMargin: 24,
    );

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: SizedBox(
        width: MediaQuery.of(context).size.width * 0.9,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: dialogHeight, maxWidth: 720),
          child: Column(
            children: [
              // Header with search
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(4),
                    topRight: Radius.circular(4),
                  ),
                ),
                child: LayoutBuilder(
                  builder: (BuildContext context, BoxConstraints constraints) {
                    final Widget searchField = TextField(
                      controller: _wordController,
                      decoration: const InputDecoration(
                        hintText: '输入要查询的单词',
                        border: OutlineInputBorder(),
                        isDense: true,
                        prefixIcon: Icon(Icons.search),
                      ),
                      onSubmitted: (_) => _performQuery(),
                    );

                    final List<Widget> actionButtons = <Widget>[
                      IconButton(
                        icon: const Icon(Icons.search),
                        onPressed: _performQuery,
                        tooltip: '查询',
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.of(context).pop(),
                        tooltip: '关闭',
                      ),
                    ];

                    if (constraints.maxWidth < 420) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: <Widget>[
                          searchField,
                          const SizedBox(height: 12),
                          Align(
                            alignment: Alignment.centerRight,
                            child: Wrap(spacing: 4, children: actionButtons),
                          ),
                        ],
                      );
                    }

                    return Row(
                      children: <Widget>[
                        Expanded(child: searchField),
                        const SizedBox(width: 8),
                        ...actionButtons,
                      ],
                    );
                  },
                ),
              ),

              // Tab bar for dictionaries
              if (_enabledRules.isNotEmpty)
                TabBar(
                  controller: _tabController,
                  isScrollable: true,
                  tabs: _enabledRules
                      .map((rule) => Tab(text: rule.name))
                      .toList(),
                ),

              // Content area
              Expanded(child: _buildContent()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildContent() {
    return Consumer<DictProvider>(
      builder: (context, provider, child) {
        if (_enabledRules.isEmpty) {
          return Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.book_outlined,
                  size: 64,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 16),
                Text(
                  '没有启用的词典',
                  style: TextStyle(
                    fontSize: 16,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(
                  onPressed: () {
                    Navigator.of(context).pop();
                    context.go('/dict/rules');
                  },
                  child: const Text('去添加词典'),
                ),
              ],
            ),
          );
        }

        if (provider.isQuerying) {
          return const Center(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CircularProgressIndicator(),
                SizedBox(height: 16),
                Text('正在查询...'),
              ],
            ),
          );
        }

        if (provider.currentWord == null) {
          return Center(
            child: Text(
              '输入单词并点击查询',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          );
        }

        return TabBarView(
          controller: _tabController,
          children: _enabledRules.map((rule) {
            return _buildDictResultView(rule, provider);
          }).toList(),
        );
      },
    );
  }

  Widget _buildDictResultView(DictRule rule, DictProvider provider) {
    final result = provider.queryResults[rule.name];
    final colorTokens = AppColorTokens.of(context);

    if (result == null) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.info_outline,
              size: 48,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 16),
            Text(
              '点击查询按钮开始',
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    if (result.startsWith('查询失败')) {
      return Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.error_outline, size: 48, color: colorTokens.error),
            const SizedBox(height: 16),
            Text(
              result,
              style: TextStyle(color: colorTokens.error),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            ElevatedButton(
              onPressed: () => _performQueryForRule(rule),
              child: const Text('重试'),
            ),
          ],
        ),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Action buttons
          Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              IconButton(
                icon: const Icon(Icons.content_copy),
                onPressed: () => _copyResult(result),
                tooltip: '复制结果',
              ),
              IconButton(
                icon: const Icon(Icons.refresh),
                onPressed: () => _performQueryForRule(rule),
                tooltip: '刷新',
              ),
            ],
          ),
          const Divider(),

          // Result content
          _buildResultContent(result),
        ],
      ),
    );
  }

  Widget _buildResultContent(String result) {
    // Try to detect if result is HTML
    if (result.trim().startsWith('<')) {
      return Html(
        data: result,
        style: {
          "body": Style(
            fontSize: FontSize(14),
            margin: Margins.zero,
            padding: HtmlPaddings.zero,
          ),
        },
      );
    } else {
      // Plain text
      return SelectableText(result, style: const TextStyle(fontSize: 14));
    }
  }

  void _performQuery() async {
    final word = _wordController.text.trim();
    if (word.isEmpty) {
      _showMessage('请输入要查询的单词');
      return;
    }

    final provider = Provider.of<DictProvider>(context, listen: false);
    await provider.lookupWordInAllParallel(word);
  }

  void _performQueryForRule(DictRule rule) async {
    final word = _wordController.text.trim();
    if (word.isEmpty) {
      _showMessage('请输入要查询的单词');
      return;
    }

    final provider = Provider.of<DictProvider>(context, listen: false);
    await provider.lookupWord(word, rule);
  }

  void _copyResult(String result) {
    Clipboard.setData(ClipboardData(text: result));
    _showMessage('已复制到剪贴板');
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}

/// Helper method to show dictionary query dialog
Future<void> showDictQueryDialog(BuildContext context, String word) async {
  return showDialog(
    context: context,
    builder: (context) => DictQueryDialog(initialWord: word),
  );
}
