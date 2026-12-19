import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Keep both actions reachable when a scaled text button would crowd the count.
class SelectionSliverBar extends StatelessWidget {
  const SelectionSliverBar({
    super.key,
    required this.count,
    required this.allSelected,
    required this.onCancel,
    required this.onToggleAll,
  });

  final int count;
  final bool allSelected;
  final VoidCallback onCancel;
  final VoidCallback onToggleAll;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.textScalerOf(context).scale(17) > 21;
    final toggle = allSelected ? '取消全选' : '全选';
    final summary = '已选择 $count 项';
    return SliverAppBar(
      pinned: true,
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      leadingWidth: compact ? 52 : 72,
      leading: compact
          ? IconButton(
              tooltip: '取消',
              onPressed: onCancel,
              icon: const Icon(CupertinoIcons.xmark),
            )
          : TextButton(onPressed: onCancel, child: const Text('取消')),
      centerTitle: true,
      titleSpacing: 0,
      title: Semantics(
        liveRegion: true,
        child: Text(
          compact ? '$count' : summary,
          semanticsLabel: summary,
          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
      actions: [
        if (compact)
          IconButton(
            tooltip: toggle,
            onPressed: onToggleAll,
            icon: Icon(
              allSelected
                  ? CupertinoIcons.circle
                  : CupertinoIcons.checkmark_circle,
            ),
          )
        else
          TextButton(onPressed: onToggleAll, child: Text(toggle)),
      ],
    );
  }
}
