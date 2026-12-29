import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/pages/dict/dict_query_dialog.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';

/// Dictionary query history page
class DictQueryHistoryPage extends StatefulWidget {
  const DictQueryHistoryPage({super.key});

  @override
  State<DictQueryHistoryPage> createState() => _DictQueryHistoryPageState();
}

class _DictQueryHistoryPageState extends State<DictQueryHistoryPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  String _searchKeyword = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) context.read<DictProvider>().loadQueryHistory();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colorTokens = AppColorTokens.of(context);
    final provider = context.watch<DictProvider>();
    final hasRecords = provider.queryHistory.isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('查询历史'),
        actions: [
          if (hasRecords)
            PopupMenuButton<String>(
              tooltip: '查询历史操作',
              onSelected: _handleMenuAction,
              itemBuilder: (context) => [
                const PopupMenuItem(
                  value: 'delete_old',
                  child: Row(
                    children: [
                      Icon(Icons.delete_outline),
                      SizedBox(width: 8),
                      Flexible(child: Text('删除30天前记录')),
                    ],
                  ),
                ),
                PopupMenuItem(
                  value: 'clear_all',
                  child: Row(
                    children: [
                      Icon(Icons.delete_sweep, color: colorTokens.destructive),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '清空所有历史',
                          style: TextStyle(color: colorTokens.destructive),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
        ],
        bottom: !hasRecords
            ? null
            : TabBar(
                controller: _tabController,
                isScrollable: true,
                tabs: const [
                  Tab(text: '最近查询', icon: Icon(Icons.access_time)),
                  Tab(text: '常用词汇', icon: Icon(Icons.star)),
                ],
              ),
      ),
      body: SafeArea(top: false, child: _content(provider)),
    );
  }

  Widget _content(DictProvider provider) {
    if (provider.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (provider.error != null) {
      return AppStatusPanel(
        icon: Icons.error_outline,
        title: '加载查询历史失败',
        message: provider.error,
        children: [
          const SizedBox(height: 16),
          FilledButton(
            onPressed: provider.loadQueryHistory,
            child: const Text('重试'),
          ),
        ],
      );
    }
    if (provider.queryHistory.isEmpty) {
      return const AppStatusPanel(
        icon: Icons.history,
        title: '暂无查询历史',
        message: '查询过的词语和查询次数会显示在这里。',
      );
    }
    // 复用已加载的历史，输入关键词时不用重复请求数据库。
    final keyword = _searchKeyword.trim().toLowerCase();
    final recent = provider.queryHistory
        .where((item) => item.word.toLowerCase().contains(keyword))
        .toList();
    final frequent = recent.toList()
      ..sort((a, b) {
        final byCount = b.queryCount.compareTo(a.queryCount);
        return byCount == 0 ? b.queryTime.compareTo(a.queryTime) : byCount;
      });
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: TextField(
            decoration: const InputDecoration(
              hintText: '搜索历史记录',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (value) => setState(() => _searchKeyword = value),
          ),
        ),
        Expanded(
          child: recent.isEmpty
              ? const AppStatusPanel(icon: Icons.search_off, title: '没有找到匹配的记录')
              : TabBarView(
                  controller: _tabController,
                  children: [
                    _buildHistoryList(recent, sortByTime: true),
                    _buildHistoryList(frequent, sortByTime: false),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _buildHistoryList(
    List<DictQueryHistory> history, {
    required bool sortByTime,
  }) {
    return ListView.builder(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: history.length,
      itemBuilder: (context, index) =>
          _buildHistoryItem(history[index], sortByTime: sortByTime),
    );
  }

  Widget _buildHistoryItem(
    DictQueryHistory history, {
    required bool sortByTime,
  }) {
    return Builder(
      builder: (context) {
        final primaryColor = Theme.of(context).colorScheme.primary;
        return Card(
          margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: ListTile(
            leading: CircleAvatar(
              backgroundColor: primaryColor.withValues(alpha: 0.15),
              child: Text(
                history.queryCount > 99 ? '99+' : history.queryCount.toString(),
                style: TextStyle(
                  color: primaryColor,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            title: Text(
              history.word,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (history.dictName.isNotEmpty)
                  Text(
                    '词典: ${history.dictName}',
                    style: TextStyle(fontSize: 12, color: primaryColor),
                  ),
                Text(
                  sortByTime
                      ? history.formattedQueryTime
                      : '查询 ${history.queryCount} 次 · ${history.formattedQueryTime}',
                  style: TextStyle(
                    fontSize: 11,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            trailing: IconButton(
              icon: const Icon(Icons.close, size: 20),
              onPressed: () => _deleteHistoryItem(history),
              tooltip: '删除',
            ),
            onTap: () => _queryWord(history.word),
          ),
        );
      },
    );
  }

  void _handleMenuAction(String action) async {
    final provider = Provider.of<DictProvider>(context, listen: false);

    switch (action) {
      case 'delete_old':
        _showDeleteOldDialog(provider);
        break;
      case 'clear_all':
        _showClearAllDialog(provider);
        break;
    }
  }

  void _showDeleteOldDialog(DictProvider provider) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除旧记录'),
        content: const Text('确定要删除30天前的查询记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              final count = await provider.deleteOldQueryHistory(days: 30);
              _showMessage('已删除 $count 条记录');
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  void _showClearAllDialog(DictProvider provider) {
    final colorTokens = AppColorTokens.of(context);
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空历史'),
        content: const Text('确定要清空所有查询历史吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () async {
              Navigator.of(context).pop();
              await provider.clearQueryHistory();
              _showMessage('已清空所有历史');
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: colorTokens.destructive,
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );
  }

  void _deleteHistoryItem(DictQueryHistory history) async {
    final provider = Provider.of<DictProvider>(context, listen: false);

    // Show confirmation dialog
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除记录'),
        content: Text('确定要删除"${history.word}"的查询记录吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      final success = await provider.deleteQueryHistoryItem(history.word);
      if (success) {
        _showMessage('记录已删除');
      } else {
        _showMessage('删除失败');
      }
    }
  }

  void _queryWord(String word) {
    showDictQueryDialog(context, word);
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
