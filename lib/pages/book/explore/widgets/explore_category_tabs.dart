import 'package:flutter/material.dart';
import 'package:legado_ios/models/explore_kind.dart';

/// 发现分类标签栏组件
class ExploreCategoryTabs extends StatelessWidget {
  final List<ExploreKind> rules;
  final int selectedIndex;
  final Function(int) onTap;

  const ExploreCategoryTabs({
    super.key,
    required this.rules,
    required this.selectedIndex,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    if (rules.isEmpty) {
      return const SizedBox.shrink();
    }

    return TabBar(
      isScrollable: true,
      tabs: rules
          .map(
            (rule) => Tab(
              text: rule.title,
              icon: rule.isGridStyle
                  ? const Icon(Icons.grid_view, size: 16)
                  : const Icon(Icons.list, size: 16),
            ),
          )
          .toList(),
      onTap: onTap,
    );
  }
}

/// 构建 TabController 辅助方法
TabController buildTabController({
  required int length,
  required TickerProvider vsync,
  int initialIndex = 0,
}) {
  return TabController(
    length: length,
    vsync: vsync,
    initialIndex: initialIndex,
  );
}
