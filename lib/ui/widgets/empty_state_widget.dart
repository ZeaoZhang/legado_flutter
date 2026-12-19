import 'package:flutter/material.dart';
import 'package:legado_ios/ui/components/app_status_panel.dart';

/// 空状态类型枚举
enum EmptyStateType {
  noSources, // 无书源
  noSearchResults, // 搜索无结果
  noExploreContent, // 发现无内容
  noHistory, // 无历史记录
  networkError, // 网络错误或超时
  ruleMismatch, // 规则不匹配或站点结构变更
  antiBotBlocked, // 防爬未通过(Cloudflare/登录/探针页)
  error, // 通用错误
}

/// 空状态操作
class EmptyStateAction {
  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isPrimary; // 是否为主要操作

  const EmptyStateAction({
    required this.label,
    required this.icon,
    required this.onPressed,
    this.isPrimary = false,
  });
}

/// 空状态Widget
class EmptyStateWidget extends StatelessWidget {
  final EmptyStateType type;
  final String? customTitle;
  final String? customMessage;
  final List<EmptyStateAction>? actions;

  const EmptyStateWidget({
    super.key,
    required this.type,
    this.customTitle,
    this.customMessage,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final config = _getEmptyStateConfig(type);
    return AppStatusPanel(
      icon: config.icon,
      title: customTitle ?? config.title,
      message: customMessage ?? config.message,
      children: [
        if (config.reasons != null && config.reasons!.isNotEmpty) ...[
          const SizedBox(height: 20),
          _buildReasonsList(context, config.reasons!),
        ],
        if (config.suggestions != null && config.suggestions!.isNotEmpty) ...[
          const SizedBox(height: 16),
          _buildSuggestionsList(context, config.suggestions!),
        ],
        if (actions != null && actions!.isNotEmpty) ...[
          const SizedBox(height: 24),
          _buildActionButtons(context),
        ],
      ],
    );
  }

  /// 构建原因列表
  Widget _buildReasonsList(BuildContext context, List<String> reasons) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '可能的原因：',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 8),
          ...reasons.map(
            (reason) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: theme.textTheme.bodyMedium),
                  Expanded(
                    child: Text(reason, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 构建建议列表
  Widget _buildSuggestionsList(BuildContext context, List<String> suggestions) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.lightbulb_outline,
                size: 20,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                '建议：',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          ...suggestions.map(
            (suggestion) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '• ',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                    ),
                  ),
                  Expanded(
                    child: Text(suggestion, style: theme.textTheme.bodyMedium),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// 构建操作按钮
  Widget _buildActionButtons(BuildContext context) {
    final items = actions!;
    final index = items.indexWhere((action) => action.isPrimary);
    final primaryAction = index < 0 ? null : items[index];
    return Column(
      children: [
        if (primaryAction != null) ...[
          FilledButton.icon(
            onPressed: primaryAction.onPressed,
            icon: Icon(primaryAction.icon),
            label: Text(primaryAction.label, textAlign: TextAlign.center),
          ),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: WrapAlignment.center,
          children: [
            for (var i = 0; i < items.length; i++)
              if (i != index)
                OutlinedButton.icon(
                  onPressed: items[i].onPressed,
                  icon: Icon(items[i].icon, size: 18),
                  label: Text(items[i].label, textAlign: TextAlign.center),
                ),
          ],
        ),
      ],
    );
  }

  /// 获取空状态配置
  _EmptyStateConfig _getEmptyStateConfig(EmptyStateType type) {
    switch (type) {
      case EmptyStateType.noSources:
        return _EmptyStateConfig(
          icon: Icons.source,
          title: '还没有添加书源',
          message: '书源是获取书籍内容的来源，就像书店一样\n添加书源后才能搜索和发现书籍',
          suggestions: ['点击下方按钮添加你的第一个书源'],
        );

      case EmptyStateType.noSearchResults:
        return _EmptyStateConfig(
          icon: Icons.search_off,
          title: '未找到搜索结果',
          message: '没有找到符合条件的书籍',
          reasons: ['书名或作者名输入有误', '当前书源暂时无法访问', '书源未收录此书籍'],
          suggestions: ['尝试使用不同的关键词', '检查书源状态', '添加更多书源以扩大搜索范围'],
        );

      case EmptyStateType.noExploreContent:
        return _EmptyStateConfig(
          icon: Icons.explore_off,
          title: '暂无发现内容',
          message: '当前没有可显示的内容',
          reasons: ['当前书源的发现功能暂时不可用', '网络连接问题', '书源规则需要更新'],
          suggestions: ['下拉刷新重试', '切换到其他书源', '检查网络连接'],
        );

      case EmptyStateType.noHistory:
        return _EmptyStateConfig(
          icon: Icons.history,
          title: '暂无历史记录',
          message: '你还没有搜索过任何内容',
          suggestions: ['开始搜索以建立历史记录'],
        );

      case EmptyStateType.networkError:
        return _EmptyStateConfig(
          icon: Icons.wifi_off,
          title: '网络连接失败',
          message: '无法连接到服务器或请求超时',
          reasons: ['网络连接不稳定', '服务器响应超时', '目标站点暂时不可用'],
          suggestions: ['检查网络连接状态', '稍后重试', '尝试切换到其他书源'],
        );

      case EmptyStateType.ruleMismatch:
        return _EmptyStateConfig(
          icon: Icons.rule,
          title: '规则不匹配',
          message: '书源规则可能已过期，无法正确解析内容',
          reasons: ['目标站点结构发生变更', '书源规则需要更新', '页面内容与预期格式不符'],
          suggestions: ['联系书源维护者更新规则', '尝试使用其他书源', '检查书源是否为最新版本'],
        );

      case EmptyStateType.antiBotBlocked:
        return _EmptyStateConfig(
          icon: Icons.security,
          title: '需要验证',
          message: '该站点启用了防爬验证，暂时无法获取内容',
          reasons: ['站点检测到非人类访问', 'Cloudflare 安全验证', '需要登录或人机验证'],
          suggestions: ['在浏览器中访问该站点完成验证', '等待一段时间后重试', '尝试使用其他书源'],
        );

      case EmptyStateType.error:
        return _EmptyStateConfig(
          icon: Icons.error_outline,
          title: '出错了',
          message: '请求过程中发生未知错误',
          suggestions: ['下拉刷新重试', '如果问题持续，请尝试其他书源'],
        );
    }
  }
}

/// 空状态配置
class _EmptyStateConfig {
  final IconData icon;
  final String title;
  final String message;
  final List<String>? reasons;
  final List<String>? suggestions;

  const _EmptyStateConfig({
    required this.icon,
    required this.title,
    required this.message,
    this.reasons,
    this.suggestions,
  });
}
