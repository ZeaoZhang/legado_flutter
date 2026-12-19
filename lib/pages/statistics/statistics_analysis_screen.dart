import 'package:flutter/material.dart';
import 'dart:math';
import 'package:provider/provider.dart';

import 'package:legado_ios/services/reading/read_record_service.dart'
    as read_record;

class StatisticsAnalysisScreen extends StatefulWidget {
  const StatisticsAnalysisScreen({super.key});

  @override
  State<StatisticsAnalysisScreen> createState() =>
      _StatisticsAnalysisScreenState();
}

class _StatisticsAnalysisScreenState extends State<StatisticsAnalysisScreen>
    with TickerProviderStateMixin {
  late TabController _tabController;
  String _selectedPeriod = '本月';

  late read_record.ReadRecordService _readRecordService;

  late read_record.ReadingStats _stats;
  late List<MapEntry<String, int>> _books;
  late Map<String, int> _dailyReadingTime;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
    _readRecordService = Provider.of<read_record.ReadRecordService>(
      context,
      listen: false,
    );
    _loadStatistics();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  void _loadStatistics() {
    DateTime now = DateTime.now();
    DateTime startDate;
    DateTime endDate = DateTime(now.year, now.month, now.day, 23, 59, 59);

    switch (_selectedPeriod) {
      case '今日':
        startDate = DateTime(now.year, now.month, now.day);
        break;
      case '本周':
        startDate = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(Duration(days: now.weekday - 1));
        break;
      case '本月':
        startDate = DateTime(now.year, now.month, 1);
        break;
      case '今年':
        startDate = DateTime(now.year, 1, 1);
        break;
      case '全部':
        final records = _readRecordService.getAllRecords();
        final first = records.fold(
          now,
          (date, record) =>
              record.lastReadTime.isBefore(date) ? record.lastReadTime : date,
        );
        startDate = DateTime(first.year, first.month, first.day);
        break;
      default:
        startDate = DateTime(now.year, now.month, now.day);
        break;
    }

    _stats = _readRecordService.getReadingStats(
      startDate: startDate,
      endDate: endDate,
    );
    _books = _stats.bookReadTimes.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    // The service aggregates milliseconds by the book's last reading date.
    _dailyReadingTime = _readRecordService.getDailyReadingStats(
      startDate: startDate,
      endDate: endDate,
    )..updateAll((_, ms) => (ms / Duration.millisecondsPerMinute).round());
  }

  @override
  Widget build(BuildContext context) {
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;
    return Scaffold(
      appBar: AppBar(
        title: const Text('统计分析'),
        actions: [
          PopupMenuButton<String>(
            tooltip: '统计周期：$_selectedPeriod',
            initialValue: _selectedPeriod,
            onSelected: (period) {
              setState(() {
                _selectedPeriod = period;
                _loadStatistics();
              });
            },
            itemBuilder: (context) => [
              const PopupMenuItem(value: '今日', child: Text('今日')),
              const PopupMenuItem(value: '本周', child: Text('本周')),
              const PopupMenuItem(value: '本月', child: Text('本月')),
              const PopupMenuItem(value: '今年', child: Text('今年')),
              const PopupMenuItem(value: '全部', child: Text('全部')),
            ],
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          isScrollable: true,
          tabs: const [
            Tab(text: '阅读统计'),
            Tab(text: '书籍分析'),
            Tab(text: '书源统计'),
            Tab(text: '趋势图表'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildReadingStatsTab(textScaleFactor),
          _buildBookStatsTab(),
          const Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(24),
              child: Text('阅读记录不包含书源响应时间和成功率，暂无书源统计。'),
            ),
          ),
          _buildTrendsTab(),
        ],
      ),
    );
  }

  Widget _buildReadingStatsTab(double textScaleFactor) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildPeriodHeader(textScaleFactor),
          const SizedBox(height: 16),
          const Text('按最后阅读日期筛选书籍，统计这些书的累计阅读时长。'),
          const SizedBox(height: 16),
          if (_books.isEmpty)
            const Text('暂无阅读记录')
          else ...[
            _metric(
              '累计阅读时间',
              '${(_stats.totalReadTime / Duration.millisecondsPerHour).toStringAsFixed(1)} 小时',
            ),
            _metric('已读书籍', '${_books.length} 本'),
            _metric(
              '平均每本阅读时间',
              '${(_stats.totalReadTime / _books.length / Duration.millisecondsPerMinute).round()} 分钟',
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildPeriodHeader(double textScaleFactor) {
    final primaryColor = Theme.of(context).colorScheme.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact =
                constraints.maxWidth < 320 || textScaleFactor > 1.15;
            final info = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.schedule, color: primaryColor),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '统计周期',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        _selectedPeriod,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),
              ],
            );
            final totalDays = Text(
              '${_stats.totalDays} 天',
              style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                color: primaryColor,
                fontWeight: FontWeight.bold,
              ),
            );

            if (compact) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [info, const SizedBox(height: 12), totalDays],
              );
            }

            return Row(children: [info, const Spacer(), totalDays]);
          },
        ),
      ),
    );
  }

  Widget _metric(String label, String value) {
    return Card(
      child: ListTile(title: Text(label), subtitle: Text(value)),
    );
  }

  Widget _buildBookStatsTab() {
    if (_books.isEmpty) return const Center(child: Text('暂无阅读记录'));
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: _books.length,
      itemBuilder: (context, index) {
        final book = _books[index];
        return _metric(
          book.key,
          '${(book.value / Duration.millisecondsPerMinute).round()} 分钟',
        );
      },
    );
  }

  Widget _buildTrendsTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '阅读趋势',
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '累计时长按最后阅读日期分组（分钟）',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 20),
                  DailyReadingTimeChart(dailyReadingTime: _dailyReadingTime),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Horizontally scrollable reading-time chart with one accessible node per day.
class DailyReadingTimeChart extends StatelessWidget {
  const DailyReadingTimeChart({super.key, required this.dailyReadingTime});

  final Map<String, int> dailyReadingTime;

  @override
  Widget build(BuildContext context) {
    if (dailyReadingTime.isEmpty) {
      return const SizedBox(height: 200, child: Center(child: Text('暂无数据')));
    }
    final maxTime = dailyReadingTime.values.reduce(max);
    if (maxTime == 0) {
      return const SizedBox(height: 200, child: Center(child: Text('暂无数据')));
    }

    final theme = Theme.of(context);
    final style = DefaultTextStyle.of(context).style.merge(
      theme.textTheme.labelSmall?.copyWith(color: theme.colorScheme.onSurface),
    );
    final scaler = MediaQuery.textScalerOf(context);
    // A full-height bar must leave room for both lines at the actual text scale.
    final painter = TextPainter(
      text: TextSpan(text: '0123456789-', style: style),
      textDirection: Directionality.of(context),
      textScaler: scaler,
    )..layout();
    final chartHeight = 150 + 12 + 2 * painter.height.ceilToDouble();
    painter.dispose();
    final entries = dailyReadingTime.entries.toList(growable: false);

    return SizedBox(
      height: chartHeight,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: entries.length,
        itemBuilder: (context, index) {
          final entry = entries[index];
          // The column is intrinsically as wide as its largest scaled label.
          return Semantics(
            container: true,
            excludeSemantics: true,
            label: '${entry.key}，阅读时间 ${entry.value} 分钟',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Text('${entry.value}', style: style, softWrap: false),
                  const SizedBox(height: 4),
                  Container(
                    width: 30,
                    height: entry.value / maxTime * 150,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primary,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(4),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(entry.key, style: style, softWrap: false),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
