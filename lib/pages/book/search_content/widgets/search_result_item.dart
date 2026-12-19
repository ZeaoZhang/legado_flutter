import 'package:flutter/material.dart';
import 'package:legado_ios/models/search_content_result.dart';

/// 搜索结果列表项
class SearchResultItem extends StatelessWidget {
  final SearchContentResult result;
  final VoidCallback onTap;
  final bool isCurrentChapter;

  const SearchResultItem({
    super.key,
    required this.result,
    required this.onTap,
    this.isCurrentChapter = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      elevation: 1,
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // 内容区域
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // 章节标题
                      _buildChapterTitle(context),
                      const SizedBox(height: 8),
                      // 搜索结果上下文（高亮关键词）
                      _buildSearchContext(context),
                    ],
                  ),
                ),
                // 箭头图标
                Icon(Icons.arrow_forward_ios, size: 16, color: theme.hintColor),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChapterTitle(BuildContext context) {
    return Text(
      '${isCurrentChapter ? '当前章节 · ' : ''}${result.displayChapterTitle}',
      style: Theme.of(context).textTheme.titleSmall,
    );
  }

  /// 搜索上下文（高亮关键词）
  Widget _buildSearchContext(BuildContext context) {
    final theme = Theme.of(context);

    // 高亮颜色
    final scheme = theme.colorScheme;

    return Text.rich(
      TextSpan(
        style: theme.textTheme.bodyMedium?.copyWith(
          height: 1.4,
          color: scheme.onSurfaceVariant,
        ),
        children: [
          // 关键词前的文本
          TextSpan(text: result.beforeKeyword),
          // 关键词（高亮）
          TextSpan(
            text: result.keyword,
            style: TextStyle(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.bold,
              backgroundColor: scheme.primaryContainer,
            ),
          ),
          // 关键词后的文本
          TextSpan(text: result.afterKeyword),
        ],
      ),
    );
  }
}
