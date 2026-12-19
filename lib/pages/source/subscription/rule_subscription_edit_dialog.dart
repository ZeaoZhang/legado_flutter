import 'package:flutter/material.dart';
import 'package:legado_ios/models/rule_subscription.dart';

/// 规则订阅编辑对话框
class RuleSubscriptionEditDialog extends StatefulWidget {
  final RuleSubscription subscription;
  final bool isNew;

  const RuleSubscriptionEditDialog({
    super.key,
    required this.subscription,
    this.isNew = false,
  });

  @override
  State<RuleSubscriptionEditDialog> createState() =>
      _RuleSubscriptionEditDialogState();
}

class _RuleSubscriptionEditDialogState
    extends State<RuleSubscriptionEditDialog> {
  late TextEditingController _nameController;
  late TextEditingController _urlController;
  late RuleSubscriptionType _selectedType;
  late bool _autoUpdate;
  late int _updateInterval;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.subscription.name);
    _urlController = TextEditingController(text: widget.subscription.url);
    _selectedType = widget.subscription.typeEnum;
    _autoUpdate = widget.subscription.autoUpdate;
    _updateInterval = widget.subscription.updateInterval;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _urlController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isNew ? '添加订阅' : '编辑订阅'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 订阅名称
            TextField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: '订阅名称',
                hintText: '请输入订阅名称',
              ),
            ),
            const SizedBox(height: 16),

            // 订阅URL
            TextField(
              controller: _urlController,
              decoration: const InputDecoration(
                labelText: '订阅URL',
                hintText: '请输入订阅URL',
              ),
              maxLines: 2,
            ),
            const SizedBox(height: 16),

            // 订阅类型
            DropdownButtonFormField<RuleSubscriptionType>(
              initialValue: _selectedType,
              decoration: const InputDecoration(labelText: '订阅类型'),
              items: RuleSubscriptionType.values.map((type) {
                final isImplemented = RuleSubscription.isTypeImplemented(type);
                return DropdownMenuItem(
                  value: type,
                  enabled: isImplemented,
                  child: Row(
                    children: [
                      Text(
                        _getTypeDisplayName(type),
                        style: TextStyle(
                          color: isImplemented
                              ? null
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      if (!isImplemented) ...[
                        const SizedBox(width: 8),
                        Text(
                          '(开发中)',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) {
                  setState(() {
                    _selectedType = value;
                  });
                }
              },
            ),
            const SizedBox(height: 16),

            // 自动更新开关
            SwitchListTile(
              title: const Text('启用自动更新'),
              subtitle: Text(
                _autoUpdate ? '每 $_updateInterval 小时自动更新一次' : '需要手动更新',
              ),
              value: _autoUpdate,
              onChanged: (value) {
                setState(() {
                  _autoUpdate = value;
                });
              },
              contentPadding: EdgeInsets.zero,
            ),

            // 更新间隔
            if (_autoUpdate) ...[
              const SizedBox(height: 8),
              Text(
                '更新间隔: $_updateInterval 小时',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              Slider(
                value: _updateInterval.toDouble(),
                min: 1,
                max: 168, // 7天
                divisions: 23,
                label: '$_updateInterval 小时',
                onChanged: (value) {
                  setState(() {
                    _updateInterval = value.toInt();
                  });
                },
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        ElevatedButton(onPressed: _save, child: const Text('保存')),
      ],
    );
  }

  String _getTypeDisplayName(RuleSubscriptionType type) {
    switch (type) {
      case RuleSubscriptionType.bookSource:
        return '书源';
      case RuleSubscriptionType.rssSource:
        return 'RSS';
      case RuleSubscriptionType.replaceRule:
        return '替换规则';
      case RuleSubscriptionType.httpTts:
        return 'HTTP TTS';
      case RuleSubscriptionType.theme:
        return '主题';
    }
  }

  void _save() {
    final name = _nameController.text.trim();
    final url = _urlController.text.trim();

    if (name.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入订阅名称')));
      return;
    }

    if (url.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请输入订阅URL')));
      return;
    }

    // 简单的URL验证
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('URL必须以 http:// 或 https:// 开头')),
      );
      return;
    }

    final updatedSubscription = widget.subscription.copyWith(
      name: name,
      url: url,
      type: _selectedType.value,
      autoUpdate: _autoUpdate,
      updateInterval: _updateInterval,
    );

    Navigator.pop(context, updatedSubscription);
  }
}
