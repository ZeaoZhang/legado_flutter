import 'package:flutter/cupertino.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/reading_stats.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/repositories/book_repository.dart';

/// 单本书籍的阅读统计页面
/// 使用 iOS 原生风格设计
class ReadingStatsPage extends StatefulWidget {
  final String bookUrl;

  const ReadingStatsPage({super.key, required this.bookUrl});

  @override
  State<ReadingStatsPage> createState() => _ReadingStatsPageState();
}

class _ReadingStatsPageState extends State<ReadingStatsPage> {
  late Future<Map<String, dynamic>> _dataFuture;
  final ReadingStatsRepository _statsRepository = ReadingStatsRepository();
  final BookRepository _bookRepository = BookRepository();

  @override
  void initState() {
    super.initState();
    _dataFuture = _loadData();
  }

  Future<Map<String, dynamic>> _loadData() async {
    final stats = await _statsRepository.getReadingStats(widget.bookUrl);
    final book = await _bookRepository.getBookByUrl(widget.bookUrl);
    return {'stats': stats, 'book': book};
  }

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        leading: iosNavigationBackButton(context),
        middle: const Text('阅读统计'),
      ),
      child: SafeArea(
        child: FutureBuilder<Map<String, dynamic>>(
          future: _dataFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(child: CupertinoActivityIndicator());
            } else if (snapshot.hasError) {
              return _buildErrorState(snapshot.error.toString());
            }

            final data = snapshot.data!;
            final stats = data['stats'] as ReadingStats?;
            final book = data['book'] as Book?;

            if (stats == null || stats.totalReadTime == 0) {
              return _buildEmptyState();
            }

            return _buildContent(stats, book);
          },
        ),
      ),
    );
  }

  Widget _buildContent(ReadingStats stats, Book? book) {
    final totalHours = stats.totalReadTime ~/ 3600;
    final totalMinutes = (stats.totalReadTime % 3600) ~/ 60;
    final todayHours = stats.todayReadTime ~/ 3600;
    final todayMinutes = (stats.todayReadTime % 3600) ~/ 60;

    return CustomScrollView(
      slivers: [
        // 书籍信息卡片（如果有）
        if (book != null) SliverToBoxAdapter(child: _buildBookInfoCard(book)),

        // 总阅读时长卡片
        SliverToBoxAdapter(
          child: _buildMainStatCard(
            totalHours: totalHours,
            totalMinutes: totalMinutes,
          ),
        ),

        // 统计详情
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 12),
            child: Text(
              '阅读数据',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
          ),
        ),

        // 统计列表
        SliverList(
          delegate: SliverChildListDelegate([
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 16),
              decoration: BoxDecoration(
                color: CupertinoColors.systemBackground.resolveFrom(context),
                borderRadius: BorderRadius.circular(12),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: Column(
                children: [
                  _buildStatRow(
                    icon: CupertinoIcons.today,
                    iconColor: CupertinoColors.systemOrange,
                    label: '今日阅读',
                    value: todayHours > 0
                        ? '$todayHours小时$todayMinutes分'
                        : '$todayMinutes分钟',
                  ),
                  _buildDivider(),
                  _buildStatRow(
                    icon: CupertinoIcons.book,
                    iconColor: CupertinoColors.systemPurple,
                    label: '已读章节',
                    value: '${stats.readChapters}章',
                  ),
                  _buildDivider(),
                  _buildStatRow(
                    icon: CupertinoIcons.speedometer,
                    iconColor: CupertinoColors.systemGreen,
                    label: '阅读速度',
                    value: '${stats.readSpeed}字/分',
                  ),
                  _buildDivider(),
                  _buildStatRow(
                    icon: CupertinoIcons.clock,
                    iconColor: CupertinoColors.systemBlue,
                    label: '上次阅读',
                    value: stats.lastReadDate != null
                        ? _formatLastReadDate(stats.lastReadDate!)
                        : '暂无记录',
                    isLast: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 32),
          ]),
        ),
      ],
    );
  }

  Widget _buildBookInfoCard(Book book) {
    return Container(
      margin: const EdgeInsets.all(16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: CupertinoColors.systemBackground.resolveFrom(context),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 10,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 50,
            height: 70,
            decoration: BoxDecoration(
              color: CupertinoColors.systemGrey5.resolveFrom(context),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(
              CupertinoIcons.book_fill,
              color: CupertinoColors.systemGrey.resolveFrom(context),
              size: 30,
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  book.name,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  book.author.isNotEmpty ? book.author : '未知作者',
                  style: TextStyle(
                    fontSize: 14,
                    color: CupertinoColors.secondaryLabel.resolveFrom(context),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMainStatCard({
    required int totalHours,
    required int totalMinutes,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            children: [
              Icon(CupertinoIcons.timer, color: scheme.onPrimaryContainer),
              Text(
                '累计阅读时长',
                style: TextStyle(
                  fontSize: 15,
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 12,
            runSpacing: 8,
            children: [
              if (totalHours > 0) ...[
                _buildDurationMetric('$totalHours', '小时'),
              ],
              _buildDurationMetric('$totalMinutes', '分钟'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDurationMetric(String value, String unit) {
    return Text.rich(
      TextSpan(
        style: TextStyle(
          color: Theme.of(context).colorScheme.onPrimaryContainer,
        ),
        children: [
          TextSpan(
            text: value,
            style: const TextStyle(
              fontSize: 56,
              fontWeight: FontWeight.bold,
              height: 1.0,
            ),
          ),
          TextSpan(text: ' $unit', style: const TextStyle(fontSize: 20)),
        ],
      ),
    );
  }

  Widget _buildStatRow({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    bool isLast = false,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 16, 16, isLast ? 16 : 12),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: iconColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: iconColor, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            fit: FlexFit.loose,
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDivider() {
    return Padding(
      padding: const EdgeInsets.only(left: 68),
      child: Container(
        height: 0.5,
        color: CupertinoColors.separator.resolveFrom(context),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                color: CupertinoColors.systemGrey5.resolveFrom(context),
                shape: BoxShape.circle,
              ),
              child: Icon(
                CupertinoIcons.chart_bar,
                size: 50,
                color: CupertinoColors.systemGrey.resolveFrom(context),
              ),
            ),
            const SizedBox(height: 24),
            Text(
              '暂无阅读统计',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: CupertinoColors.label.resolveFrom(context),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              '开始阅读后将记录阅读数据',
              style: TextStyle(
                fontSize: 15,
                color: CupertinoColors.secondaryLabel.resolveFrom(context),
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorState(String error) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              CupertinoIcons.exclamationmark_triangle,
              size: 60,
              color: CupertinoColors.systemRed.resolveFrom(context),
            ),
            const SizedBox(height: 24),
            const Text(
              '加载失败',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text(
              error,
              style: const TextStyle(fontSize: 15),
              textAlign: TextAlign.center,
            ),
            CupertinoButton(
              onPressed: () => setState(() => _dataFuture = _loadData()),
              child: const Text('重试'),
            ),
          ],
        ),
      ),
    );
  }

  String _formatLastReadDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);

    if (difference.inDays == 0) {
      if (difference.inHours == 0) {
        return '${difference.inMinutes}分钟前';
      }
      return '${difference.inHours}小时前';
    } else if (difference.inDays == 1) {
      return '昨天';
    } else if (difference.inDays < 7) {
      return '${difference.inDays}天前';
    } else {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
  }
}
