import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/browser_provider.dart';

/// 浏览器菜单
class BrowserMenu extends StatelessWidget {
  /// 构造函数
  const BrowserMenu({super.key, this.onExtractCookie});

  /// Cookie提取回调
  final VoidCallback? onExtractCookie;

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        return PopupMenuButton<String>(
          icon: const Icon(Icons.more_vert),
          tooltip: '菜单',
          onSelected: (String value) {
            _handleMenuAction(context, provider, value);
          },
          itemBuilder: (BuildContext context) {
            return <PopupMenuEntry<String>>[
              // 桌面模式
              PopupMenuItem<String>(
                value: 'desktop_mode',
                child: _buildMenuItemContent(
                  provider.config.enableDesktopMode
                      ? Icons.smartphone
                      : Icons.computer,
                  provider.config.enableDesktopMode ? '移动模式' : '桌面模式',
                ),
              ),

              const PopupMenuDivider(),

              // 调试面板
              PopupMenuItem<String>(
                value: 'debug_panel',
                child: _buildMenuItemContent(
                  provider.showDebugPanel
                      ? Icons.bug_report_outlined
                      : Icons.bug_report,
                  provider.showDebugPanel ? '隐藏调试面板' : '显示调试面板',
                ),
              ),

              // JavaScript调试
              PopupMenuItem<String>(
                value: 'js_debug',
                child: _buildMenuItemContent(
                  provider.config.enableJsDebug ? Icons.code_off : Icons.code,
                  provider.config.enableJsDebug ? '关闭JS调试' : '开启JS调试',
                ),
              ),

              // 网络日志
              PopupMenuItem<String>(
                value: 'network_log',
                child: _buildMenuItemContent(
                  provider.config.enableNetworkLog
                      ? Icons.network_check
                      : Icons.network_wifi,
                  provider.config.enableNetworkLog ? '关闭网络日志' : '开启网络日志',
                ),
              ),

              const PopupMenuDivider(),

              // 提取Cookie
              const PopupMenuItem<String>(
                value: 'extract_cookie',
                child: _BrowserMenuItemContent(
                  icon: Icons.cookie,
                  label: '提取Cookie',
                ),
              ),

              // 查看源码
              const PopupMenuItem<String>(
                value: 'view_source',
                child: _BrowserMenuItemContent(
                  icon: Icons.source,
                  label: '查看源码',
                ),
              ),

              const PopupMenuDivider(),

              // 清除历史
              const PopupMenuItem<String>(
                value: 'clear_history',
                child: _BrowserMenuItemContent(
                  icon: Icons.history,
                  label: '清除历史',
                ),
              ),

              // 清除缓存
              const PopupMenuItem<String>(
                value: 'clear_cache',
                child: _BrowserMenuItemContent(
                  icon: Icons.cleaning_services,
                  label: '清除缓存',
                ),
              ),
            ];
          },
        );
      },
    );
  }

  void _handleMenuAction(
    BuildContext context,
    BrowserProvider provider,
    String action,
  ) {
    switch (action) {
      case 'desktop_mode':
        provider.toggleDesktopMode();
        break;

      case 'debug_panel':
        provider.toggleDebugPanel();
        break;

      case 'js_debug':
        provider.toggleJsDebug();
        break;

      case 'network_log':
        provider.toggleNetworkLog();
        break;

      case 'extract_cookie':
        if (onExtractCookie != null) {
          onExtractCookie!();
        }
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Cookie已提取并保存')));
        break;

      case 'view_source':
        provider.setDebugTab('html');
        if (!provider.showDebugPanel) {
          provider.toggleDebugPanel();
        }
        break;

      case 'clear_history':
        _showConfirmDialog(context, '清除历史记录', '确定要清除所有浏览历史吗？', () {
          provider.clearHistory();
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('历史记录已清除')));
        });
        break;

      case 'clear_cache':
        _showConfirmDialog(context, '清除缓存', '确定要清除所有缓存数据吗？', () {
          provider.clearConsoleMessages();
          provider.clearNetworkRequests();
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('缓存已清除')));
        });
        break;
    }
  }

  void _showConfirmDialog(
    BuildContext context,
    String title,
    String message,
    VoidCallback onConfirm,
  ) {
    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          scrollable: true,
          title: Text(
            title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          content: Text(message, textAlign: TextAlign.center),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('取消'),
            ),
            TextButton(
              onPressed: () {
                Navigator.of(context).pop();
                onConfirm();
              },
              child: const Text('确定'),
            ),
          ],
        );
      },
    );
  }

  /// 构建菜单项内容
  Widget _buildMenuItemContent(IconData icon, String label) {
    return _BrowserMenuItemContent(icon: icon, label: label);
  }
}

/// 浏览器菜单项内容
class _BrowserMenuItemContent extends StatelessWidget {
  const _BrowserMenuItemContent({required this.icon, required this.label});

  /// 图标
  final IconData icon;

  /// 标题
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon),
        const SizedBox(width: 12.0),
        Expanded(
          child: Text(label, maxLines: 2, overflow: TextOverflow.ellipsis),
        ),
      ],
    );
  }
}
