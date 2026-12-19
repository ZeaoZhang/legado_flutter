import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/browser_provider.dart';
import 'package:legado_ios/pages/browser/widgets/console_viewer.dart';
import 'package:legado_ios/pages/browser/widgets/network_logger.dart';
import 'package:legado_ios/pages/browser/widgets/html_viewer.dart';
import 'package:legado_ios/pages/browser/widgets/cookie_manager.dart';

/// 浏览器调试面板
class BrowserDebugPanel extends StatelessWidget {
  /// 构造函数
  const BrowserDebugPanel({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<BrowserProvider>(
      builder: (BuildContext context, BrowserProvider provider, Widget? child) {
        return DraggableScrollableSheet(
          initialChildSize: 0.4,
          minChildSize: 0.2,
          maxChildSize: 0.9,
          builder: (BuildContext context, ScrollController scrollController) {
            return Container(
              decoration: BoxDecoration(
                color: Theme.of(context).scaffoldBackgroundColor,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(16.0),
                ),
                boxShadow: <BoxShadow>[
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.2),
                    blurRadius: 8.0,
                    offset: const Offset(0, -2),
                  ),
                ],
              ),
              child: Column(
                children: <Widget>[
                  // 拖动手柄
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 8.0),
                    width: 40.0,
                    height: 4.0,
                    decoration: BoxDecoration(
                      color: Colors.grey[400],
                      borderRadius: BorderRadius.circular(2.0),
                    ),
                  ),

                  // 标签栏
                  _buildTabBar(context, provider),

                  const Divider(height: 1.0),

                  // 内容区域
                  Expanded(
                    child: _buildTabContent(
                      context,
                      provider,
                      scrollController,
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildTabBar(BuildContext context, BrowserProvider provider) {
    const List<Map<String, String>> tabs = <Map<String, String>>[
      <String, String>{'id': 'console', 'label': '控制台'},
      <String, String>{'id': 'network', 'label': '网络'},
      <String, String>{'id': 'html', 'label': 'HTML'},
      <String, String>{'id': 'cookies', 'label': 'Cookie'},
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8.0),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final tabChips = SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: tabs.map((Map<String, String> tab) {
                final bool isActive = provider.debugTab == tab['id'];
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4.0),
                  child: ChoiceChip(
                    label: Text(tab['label']!),
                    selected: isActive,
                    onSelected: (bool selected) {
                      if (selected) {
                        provider.setDebugTab(tab['id']!);
                      }
                    },
                  ),
                );
              }).toList(),
            ),
          );
          final closeButton = IconButton(
            icon: const Icon(Icons.close),
            iconSize: 20.0,
            onPressed: () => provider.toggleDebugPanel(),
            tooltip: '关闭调试面板',
          );

          if (constraints.maxWidth < 320) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                tabChips,
                Align(alignment: Alignment.centerRight, child: closeButton),
              ],
            );
          }

          return Row(
            children: <Widget>[
              Expanded(child: tabChips),
              closeButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildTabContent(
    BuildContext context,
    BrowserProvider provider,
    ScrollController scrollController,
  ) {
    switch (provider.debugTab) {
      case 'console':
        return ConsoleViewer(scrollController: scrollController);
      case 'network':
        return NetworkLogger(scrollController: scrollController);
      case 'html':
        return HtmlViewer(scrollController: scrollController);
      case 'cookies':
        return CookieManager(scrollController: scrollController);
      default:
        return const Center(child: Text('未知标签页'));
    }
  }
}
