import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

class RssHomeSmartEntries extends StatelessWidget {
  const RssHomeSmartEntries({
    super.key,
    required this.allCount,
    required this.unreadCount,
    required this.starredCount,
    required this.onAllTap,
    required this.onUnreadTap,
    required this.onStarredTap,
  });

  final int? allCount;
  final int? unreadCount;
  final int? starredCount;
  final VoidCallback onAllTap;
  final VoidCallback onUnreadTap;
  final VoidCallback onStarredTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Wrap(
        spacing: 8,
        children: [
          _SmartEntryRow(
            key: const ValueKey('rss-smart-entry-all'),
            icon: CupertinoIcons.tray_full,
            title: '全部文章',
            count: allCount,
            countKey: const ValueKey('rss-smart-count-all'),
            onTap: onAllTap,
          ),
          _SmartEntryRow(
            key: const ValueKey('rss-smart-entry-unread'),
            icon: (unreadCount ?? 0) > 0
                ? CupertinoIcons.circle_fill
                : CupertinoIcons.circle,
            title: '未读',
            count: unreadCount,
            countKey: const ValueKey('rss-smart-count-unread'),
            onTap: onUnreadTap,
          ),
          _SmartEntryRow(
            key: const ValueKey('rss-smart-entry-starred'),
            icon: CupertinoIcons.star,
            title: '收藏',
            count: starredCount,
            countKey: const ValueKey('rss-smart-count-starred'),
            onTap: onStarredTap,
          ),
        ],
      ),
    );
  }
}

class _SmartEntryRow extends StatelessWidget {
  const _SmartEntryRow({
    super.key,
    required this.icon,
    required this.title,
    required this.count,
    required this.countKey,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final int? count;
  final Key countKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final countLabel = count == null ? '' : '，$count 篇';
    return Semantics(
      button: true,
      label: '$title$countLabel',
      excludeSemantics: true,
      onTap: onTap,
      child: TextButton.icon(
        style: TextButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: onTap,
        icon: Icon(icon, size: 16),
        label: Wrap(
          spacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title),
            if (count != null)
              Text(
                '$count',
                key: countKey,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
          ],
        ),
      ),
    );
  }
}
