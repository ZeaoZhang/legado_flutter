import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/providers/rule_subscription_provider.dart';
import 'package:legado_ios/services/subscription/rule_subscription_service.dart';
import 'package:legado_ios/pages/source/subscription/rule_subscription_edit_dialog.dart';

/// 规则订阅管理页面
class RuleSubscriptionPage extends StatefulWidget {
  const RuleSubscriptionPage({super.key});

  @override
  State<RuleSubscriptionPage> createState() => _RuleSubscriptionPageState();
}

class _RuleSubscriptionPageState extends State<RuleSubscriptionPage> {
  RuleSubscriptionType? _selectedType;
  bool _runningUpdate = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      context.read<RuleSubscriptionProvider>().loadSubscriptions();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('规则订阅'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _runningUpdate
                ? null
                : () => _reviewUpdate(dueOnly: true),
            tooltip: '更新到期订阅',
          ),
          PopupMenuButton<String>(
            tooltip: '订阅操作',
            enabled: !_runningUpdate,
            onSelected: (value) {
              if (value == 'refresh_all') {
                _reviewUpdate();
              } else if (value == 'clear_all') {
                _clearAllSubscriptions();
              }
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: 'refresh_all', child: Text('更新所有订阅')),
              const PopupMenuItem(value: 'clear_all', child: Text('清空所有订阅')),
            ],
          ),
        ],
      ),
      body: Column(
        children: [
          _buildTypeFilter(),
          Expanded(
            child: Consumer<RuleSubscriptionProvider>(
              builder: (context, provider, child) {
                if (provider.isLoading) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (provider.error != null) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text('错误: ${provider.error}'),
                        ElevatedButton(
                          onPressed: () {
                            provider.clearError();
                            provider.loadSubscriptions();
                          },
                          child: const Text('重试'),
                        ),
                      ],
                    ),
                  );
                }

                final subscriptions = _selectedType == null
                    ? provider.subscriptions
                    : provider.getSubscriptionsByType(_selectedType!);

                if (subscriptions.isEmpty) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          Icons.subscriptions_outlined,
                          size: 64,
                          color: Theme.of(context).colorScheme.outline,
                        ),
                        const SizedBox(height: 16),
                        Text(
                          '暂无订阅',
                          style: TextStyle(
                            color: Theme.of(
                              context,
                            ).colorScheme.onSurfaceVariant,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  );
                }

                return ReorderableListView.builder(
                  itemCount: subscriptions.length,
                  onReorder: (oldIndex, newIndex) {
                    _reorderSubscriptions(
                      provider,
                      subscriptions,
                      oldIndex,
                      newIndex,
                    );
                  },
                  itemBuilder: (context, index) {
                    final subscription = subscriptions[index];
                    return _buildSubscriptionItem(
                      subscription,
                      provider,
                      key: ValueKey(subscription.id),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        key: const ValueKey('rule-subscription-add-button'),
        heroTag: 'subscription_fab',
        tooltip: '添加规则订阅',
        onPressed: _addSubscription,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildTypeFilter() {
    return Container(
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          _buildFilterChip('全部', null),
          _buildFilterChip('书源', RuleSubscriptionType.bookSource),
          _buildFilterChip('RSS', RuleSubscriptionType.rssSource),
          _buildFilterChip('替换规则', RuleSubscriptionType.replaceRule),
          _buildFilterChip('HTTP TTS', RuleSubscriptionType.httpTts),
          _buildFilterChip('主题', RuleSubscriptionType.theme),
        ],
      ),
    );
  }

  Widget _buildFilterChip(String label, RuleSubscriptionType? type) {
    final isSelected = _selectedType == type;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: FilterChip(
        label: Text(label),
        selected: isSelected,
        onSelected: (selected) {
          setState(() {
            _selectedType = selected ? type : null;
          });
        },
      ),
    );
  }

  Widget _buildSubscriptionItem(
    RuleSubscription subscription,
    RuleSubscriptionProvider provider, {
    required Key key,
  }) {
    final summary = provider.changeSummary(subscription.id);

    return Card(
      key: key,
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: _buildStatusIcon(subscription),
        title: Text(subscription.name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              subscription.url,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _buildTypeChip(subscription.typeDisplayName),
                if (subscription.autoUpdate)
                  Icon(Icons.autorenew, size: 16, semanticLabel: '已启用自动更新', color: Theme.of(context).colorScheme.primary),
                Text(
                  '${subscription.ruleCount} 条规则',
                  style: const TextStyle(fontSize: 12),
                ),
              ],
            ),
            if (summary != null) Text('上次更新 · $summary'),
            if (subscription.lastError != null) ...[
              const SizedBox(height: 4),
              Text(
                '错误: ${subscription.lastError}',
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
        trailing: PopupMenuButton<String>(
          tooltip: '${subscription.name}的操作',
          enabled: !_runningUpdate,
          key: ValueKey('rule-subscription-menu-${subscription.id}'),
          onSelected: (value) =>
              _handleSubscriptionAction(value, subscription, provider),
          itemBuilder: (context) => [
            PopupMenuItem(
              key: ValueKey('rule-subscription-refresh-${subscription.id}'),
              value: 'refresh',
              child: const Text('立即更新'),
            ),
            const PopupMenuItem(value: 'edit', child: Text('编辑')),
            PopupMenuItem(
              value: 'toggle_auto',
              child: Text(subscription.autoUpdate ? '禁用自动更新' : '启用自动更新'),
            ),
            const PopupMenuItem(value: 'delete', child: Text('删除')),
          ],
        ),
        onTap: _runningUpdate ? null : () => _editSubscription(subscription),
      ),
    );
  }

  Widget _buildStatusIcon(RuleSubscription subscription) {
    IconData icon;
    Color color;

    switch (subscription.status) {
      case 1: // 更新中
        icon = Icons.sync;
        color = Theme.of(context).colorScheme.primary;
        break;
      case 2: // 失败
        icon = Icons.error_outline;
        color = Theme.of(context).colorScheme.error;
        break;
      default: // 正常
        icon = Icons.check_circle_outline;
        color = Colors.green;
    }

    return Icon(icon, color: color);
  }

  Widget _buildTypeChip(String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: Theme.of(context).primaryColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, color: Theme.of(context).primaryColor),
      ),
    );
  }

  void _handleSubscriptionAction(
    String action,
    RuleSubscription subscription,
    RuleSubscriptionProvider provider,
  ) async {
    switch (action) {
      case 'refresh':
        await _reviewUpdate(subscription: subscription);
        break;
      case 'edit':
        await _editSubscription(subscription);
        break;
      case 'toggle_auto':
        await provider.setAutoUpdate(subscription.id, !subscription.autoUpdate);
        break;
      case 'delete':
        await _deleteSubscription(subscription, provider);
        break;
    }
  }

  Future<void> _addSubscription() async {
    final provider = context.read<RuleSubscriptionProvider>();
    final maxOrder = await provider.getMaxOrder();

    if (!mounted) return;

    final subscription = RuleSubscription(
      name: '',
      url: '',
      customOrder: maxOrder + 1,
    );

    final result = await showDialog<RuleSubscription>(
      context: context,
      builder: (context) =>
          RuleSubscriptionEditDialog(subscription: subscription, isNew: true),
    );

    if (result != null) {
      await provider.addSubscription(result);
    }
  }

  Future<void> _editSubscription(RuleSubscription subscription) async {
    final result = await showDialog<RuleSubscription>(
      context: context,
      builder: (context) =>
          RuleSubscriptionEditDialog(subscription: subscription),
    );

    if (result != null && mounted) {
      await context.read<RuleSubscriptionProvider>().updateSubscription(result);
    }
  }

  Future<void> _deleteSubscription(
    RuleSubscription subscription,
    RuleSubscriptionProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除订阅'),
        content: Text('确定要删除订阅 "${subscription.name}" 吗?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await provider.deleteSubscription(subscription.id);
    }
  }

  Future<void> _reviewUpdate({
    RuleSubscription? subscription,
    bool dueOnly = false,
  }) async {
    if (_runningUpdate) return;
    final provider = context.read<RuleSubscriptionProvider>();
    setState(() => _runningUpdate = true);
    final cancelToken = CancelToken();
    try {
      final pending = provider.previewUpdates(
        cancelToken: cancelToken,
        subscription: subscription,
        dueOnly: dueOnly,
      );
      final confirmed = await showDialog<List<SubscriptionUpdatePreview>>(
        context: context,
        builder: (context) => FutureBuilder(
          future: pending,
          builder: (context, snapshot) {
            final previews = snapshot.data;
            return AlertDialog(
              title: Text(
                subscription == null
                    ? (dueOnly ? '到期订阅更新预览' : '全部订阅更新预览')
                    : '订阅更新预览',
              ),
              content: switch (snapshot.connectionState) {
                ConnectionState.done when snapshot.hasError => const Text(
                  '无法读取订阅，请重试。',
                ),
                ConnectionState.done
                    when previews == null || previews.isEmpty =>
                  Text(dueOnly ? '没有到期订阅。' : '没有订阅。'),
                ConnectionState.done => SizedBox(
                  width: 500,
                  height: MediaQuery.sizeOf(context).height * 0.45,
                  child: _SubscriptionUpdateDetails(previews: previews!),
                ),
                _ => const Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    LinearProgressIndicator(),
                    SizedBox(height: 12),
                    Text('正在获取规则并比较本机配置…'),
                  ],
                ),
              },
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('取消'),
                ),
                if (previews?.any((preview) => preview.error == null) ?? false)
                  FilledButton(
                    onPressed: () => Navigator.pop(context, previews),
                    child: const Text('应用已预览更新'),
                  ),
              ],
            );
          },
        ),
      );
      if (confirmed == null || !mounted) return;
      final failures = await provider.applyUpdates(confirmed);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('订阅更新结果'),
          content: SizedBox(
            width: 500,
            height: MediaQuery.sizeOf(context).height * 0.45,
            child: _SubscriptionUpdateDetails(
              previews: confirmed,
              failures: failures,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
    } finally {
      cancelToken.cancel();
      if (mounted) setState(() => _runningUpdate = false);
    }
  }

  Future<void> _clearAllSubscriptions() async {
    final provider = context.read<RuleSubscriptionProvider>();
    final currentCount = provider.subscriptions.length;

    if (currentCount == 0) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('没有订阅可以清空')));
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('清空订阅'),
        content: Text('确定要清空所有 $currentCount 个订阅吗? 此操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.error,
              foregroundColor: Theme.of(context).colorScheme.onError,
            ),
            child: const Text('清空'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      try {
        final count = await provider.clearAllSubscriptions();
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('成功清空 $count 个订阅')));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('清空失败: $e'), backgroundColor: Colors.red),
          );
        }
      }
    }
  }

  void _reorderSubscriptions(
    RuleSubscriptionProvider provider,
    List<RuleSubscription> subscriptions,
    int oldIndex,
    int newIndex,
  ) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }

    final item = subscriptions.removeAt(oldIndex);
    subscriptions.insert(newIndex, item);

    provider.reorderSubscriptions(subscriptions);
  }
}

class _SubscriptionUpdateDetails extends StatelessWidget {
  const _SubscriptionUpdateDetails({required this.previews, this.failures});

  final List<SubscriptionUpdatePreview> previews;
  final Map<int, String>? failures;

  @override
  Widget build(BuildContext context) {
    final totals = <String, int>{};
    var failed = 0;
    for (final preview in previews) {
      if (preview.error != null ||
          (failures?.containsKey(preview.subscription.id) ?? false)) {
        failed++;
        continue;
      }
      for (final section in preview.sections.entries) {
        totals.update(
          section.key,
          (total) => total + section.value.length,
          ifAbsent: () => section.value.length,
        );
      }
    }
    return ListView.builder(
      itemCount: previews.length + 1,
      itemBuilder: (context, index) {
        if (index == 0) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              '${previews.length} 个订阅 · 失败 $failed${totals.isEmpty ? '' : '\n${totals.entries.map((entry) => '${entry.key} ${entry.value}').join(' · ')}'}',
            ),
          );
        }
        final preview = previews[index - 1];
        final error = preview.error ?? failures?[preview.subscription.id];
        return Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${preview.subscription.name} · ${preview.subscription.typeDisplayName}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (error != null)
                Text('更新失败：$error')
              else ...[
                Text(
                  '${failures == null ? '远端' : '已处理'} ${preview.ruleCount} 条规则${preview.version == null ? '' : ' · 版本 ${preview.version}'}',
                ),
                Text(preview.summary),
                for (final section in preview.sections.entries)
                  if (section.value.isNotEmpty && section.key != '未变化')
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text('${section.key}（${section.value.length}）'),
                      children: [
                        for (final item in section.value)
                          ListTile(dense: true, title: Text(item)),
                      ],
                    ),
              ],
            ],
          ),
        );
      },
    );
  }
}
