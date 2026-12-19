import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/book/group/book_group_edit_page.dart';
import 'package:legado_ios/pages/import/online_import_page.dart';
import 'package:legado_ios/pages/reader/widgets/gesture_config_widget.dart';
import 'package:legado_ios/pages/statistics/statistics_analysis_screen.dart';
import 'package:legado_ios/pages/tts/http_tts_edit_screen.dart';
import 'package:legado_ios/services/reading/gesture_config_service.dart';
import 'package:legado_ios/services/reading/read_record_service.dart';
import 'package:provider/provider.dart';

class _Records extends Fake implements ReadRecordService {
  _Records(this.minutes);
  final int minutes;

  @override
  ReadingStats getReadingStats({DateTime? startDate, DateTime? endDate}) {
    final ms = Duration(minutes: minutes).inMilliseconds;
    return ReadingStats(
      totalBooks: minutes > 0 ? 1 : 0,
      totalDays: minutes > 0 ? 1 : 0,
      totalReadTime: ms,
      averageReadTime: minutes.toDouble(),
      dailyReadTime: minutes.toDouble(),
      bookReadTimes: {if (minutes > 0) '样书': ms},
      monthlyReadTimes: const {},
    );
  }

  @override
  Map<String, int> getDailyReadingStats({
    DateTime? startDate,
    DateTime? endDate,
  }) => {'2026-01-02': Duration(minutes: minutes).inMilliseconds};
}

Future<void> _open(WidgetTester tester, Widget page) async {
  await tester.binding.setSurfaceSize(const Size(320, 568));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData.dark(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: const TextScaler.linear(2)),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => page),
            ),
            child: const Text('打开'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('打开'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('分组排序语义热区不包含自动刷新开关', (tester) async {
    await _open(tester, const BookGroupEditPage());
    final order = find.text('书籍排序方式');
    await tester.scrollUntilVisible(
      order,
      180,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    final node = tester.getSemantics(order);
    expect(node.label, startsWith('书籍排序方式'));
    expect(
      node.rect.height,
      lessThanOrEqualTo(tester.getSize(find.byType(ListTile).last).height),
    );
    await tester.tap(order);
    await tester.pumpAndSettle();
    await tester.tap(find.text('按书名排序'));
    await tester.pumpAndSettle();
    expect(find.text('按书名排序'), findsOneWidget);
    expect(
      tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
      isTrue,
    );
  });
  testWidgets('无阅读记录不会出现虚构的排行或除零', (tester) async {
    await _open(
      tester,
      Provider<ReadRecordService>.value(
        value: _Records(0),
        child: const StatisticsAnalysisScreen(),
      ),
    );
    expect(find.text('暂无阅读记录'), findsOneWidget);
    await tester.tap(find.text('书籍分析'));
    await tester.pumpAndSettle();
    expect(find.text('暂无阅读记录'), findsOneWidget);
  });

  testWidgets('统计页将毫秒显示为小时与分钟，图表语义一致', (tester) async {
    await _open(
      tester,
      Provider<ReadRecordService>.value(
        value: _Records(90),
        child: const StatisticsAnalysisScreen(),
      ),
    );
    expect(find.text('1.5 小时'), findsOneWidget);
    await tester.ensureVisible(find.text('趋势图表'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('趋势图表'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(DailyReadingTimeChart));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('2026-01-02，阅读时间 90 分钟'), findsOneWidget);
  });

  testWidgets('无效链接留在导入表单并提示错误', (tester) async {
    await _open(tester, const OnlineImportPage());
    await tester.enterText(find.byType(TextFormField), 'https://[');
    await tester.ensureVisible(find.text('导入'));
    await tester.tap(find.text('导入'));
    await tester.pumpAndSettle();
    expect(find.text('请输入有效的URL'), findsOneWidget);
  });

  testWidgets('九宫格在大字下可滚动至右下，取消不写入', (tester) async {
    final service = GestureConfigService();
    addTearDown(service.dispose);
    await _open(
      tester,
      ChangeNotifierProvider.value(
        value: service,
        child: const GestureConfigPage(),
      ),
    );
    final original = service.tapConfig;
    await tester.scrollUntilVisible(
      find.text('右下'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('右下'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('右下'));
    await tester.pumpAndSettle();
    expect(find.byType(CupertinoActionSheet), findsOneWidget);
    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(service.tapConfig, same(original));
    expect(find.byType(CupertinoActionSheet), findsNothing);
  });

  testWidgets('朗读服务退出：继续编辑保留草稿，确认后才返回', (tester) async {
    await _open(tester, const HttpTTSEditScreen());
    await tester.enterText(find.byType(TextFormField).first, '朗读草稿');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('继续编辑'));
    await tester.pumpAndSettle();
    expect(find.text('朗读草稿'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('放弃修改'));
    await tester.pumpAndSettle();
    expect(find.text('打开'), findsOneWidget);
  });
}
