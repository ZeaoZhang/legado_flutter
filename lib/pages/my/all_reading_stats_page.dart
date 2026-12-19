import 'package:flutter/cupertino.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/pages/reading_stats_page.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// 全部阅读统计页面
/// 显示所有书籍的阅读统计
class AllReadingStatsPage extends StatefulWidget {
  const AllReadingStatsPage({super.key});

  @override
  State<AllReadingStatsPage> createState() => _AllReadingStatsPageState();
}

class _AllReadingStatsPageState extends State<AllReadingStatsPage> {
  final ReadingStatsRepository _statsRepository = ReadingStatsRepository();
  final BookRepository _bookRepository = BookRepository();

  List<_BookWithStats> _booksWithStats = [];
  bool _isLoading = true;
  bool _loadFailed = false;
  int _totalReadTime = 0;

  @override
  void initState() {
    super.initState();
    _loadAllStats();
  }

  Future<void> _loadAllStats() async {
    setState(() => _isLoading = true);

    try {
      // 获取所有书籍
      final books = await _bookRepository.getAllBooks();

      // 获取总阅读时长
      final totalTime = await _statsRepository.getTotalReadTime();

      // 为每本书获取阅读统计
      final List<_BookWithStats> booksWithStats = [];
      for (final book in books) {
        final stats = await _statsRepository.getReadingStats(book.bookUrl);
        if (stats != null && stats.totalReadTime > 0) {
          booksWithStats.add(_BookWithStats(book: book, stats: stats));
        }
      }

      // 按总阅读时长降序排序
      booksWithStats.sort(
        (a, b) => b.stats.totalReadTime.compareTo(a.stats.totalReadTime),
      );

      if (!mounted) return;
      setState(() {
        _loadFailed = false;
        _booksWithStats = booksWithStats;
        _totalReadTime = totalTime;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      navigationBar: CupertinoNavigationBar(
        leading: iosNavigationBackButton(context),
        middle: const Text('阅读统计'),
      ),
      child: SafeArea(
        child: _isLoading
            ? const Center(child: CupertinoActivityIndicator())
            : _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    if (_loadFailed) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text('无法加载阅读统计'),
              CupertinoButton(
                onPressed: _loadAllStats,
                child: const Text('重试'),
              ),
            ],
          ),
        ),
      );
    }
    if (_booksWithStats.isEmpty) {
      return _buildEmptyState();
    }

    return CustomScrollView(
      slivers: [
        SliverToBoxAdapter(child: _buildTotalStats()),

        // 书籍列表标题
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
            child: Semantics(
              header: true,
              child: Text(
                '书籍阅读统计 (${_booksWithStats.length})',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
        ),

        // 书籍列表
        SliverList(
          delegate: SliverChildBuilderDelegate((context, index) {
            final bookWithStats = _booksWithStats[index];
            return _buildBookStatsItem(bookWithStats, index + 1);
          }, childCount: _booksWithStats.length),
        ),

        // 底部间距
        const SliverToBoxAdapter(child: SizedBox(height: 32)),
      ],
    );
  }

  Widget _buildEmptyState() {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              CupertinoIcons.chart_bar,
              size: 28,
              color: theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(height: 12),
            Text(
              '暂无阅读统计',
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              '开始阅读后将记录阅读数据',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTotalStats() {
    final hours = _totalReadTime ~/ 3600;
    final minutes = (_totalReadTime % 3600) ~/ 60;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '累计阅读时长',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            hours > 0 ? '$hours 小时 $minutes 分钟' : '$minutes 分钟',
            style: theme.textTheme.headlineMedium?.copyWith(
              color: scheme.onSurface,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 16),
          Divider(
            height: 1,
            thickness: 1,
            color: AppColorTokens.of(context).separator,
          ),
        ],
      ),
    );
  }

  Widget _buildBookStatsItem(_BookWithStats bookWithStats, int rank) {
    final book = bookWithStats.book;
    final stats = bookWithStats.stats;
    final hours = stats.totalReadTime ~/ 3600;
    final minutes = (stats.totalReadTime % 3600) ~/ 60;

    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tokens = AppColorTokens.of(context);
    final metadataStyle = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return CupertinoButton(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      minimumSize: const Size(48, 48),
      onPressed: () {
        Navigator.of(context).push(
          CupertinoPageRoute(
            builder: (context) => ReadingStatsPage(bookUrl: book.bookUrl),
          ),
        );
      },
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(
              '#$rank',
              style: metadataStyle?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            flex: 4,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.name,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  book.author.isNotEmpty ? book.author : '未知作者',
                  style: metadataStyle,
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    Text(
                      hours > 0 ? '$hours 小时 $minutes 分' : '$minutes 分钟',
                      style: metadataStyle,
                    ),
                    Text('${stats.readChapters} 章', style: metadataStyle),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(CupertinoIcons.chevron_right, size: 14, color: tokens.chevron),
        ],
      ),
    );
  }
}

/// 书籍与统计的组合数据类
class _BookWithStats {
  final Book book;
  final ReadingStats stats;

  _BookWithStats({required this.book, required this.stats});
}
