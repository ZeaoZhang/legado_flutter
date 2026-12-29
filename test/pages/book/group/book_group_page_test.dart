import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_group.dart';
import 'package:legado_ios/pages/book/group/book_group_page.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:provider/provider.dart';

class _Groups extends BookGroupProvider {
  _Groups() : super(databaseService: DatabaseService.instance);

  @override
  final List<BookGroup> groups = [];

  @override
  Future<void> loadGroups() async {}

  @override
  Future<bool> deleteGroup(int groupId) async {
    groups.removeWhere((item) => item.groupId == groupId);
    notifyListeners();
    return true;
  }

  @override
  List<BookGroup> getVisibleGroups() => groups;
}

void main() {
  testWidgets('空列表只有一个创建入口，有分组时只在导航栏添加，删除可取消', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final groups = _Groups();
    addTearDown(groups.dispose);

    Future<void> open() async {
      await tester.pumpWidget(
        ChangeNotifierProvider<BookGroupProvider>.value(
          value: groups,
          child: const MaterialApp(home: BookGroupPage()),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open();
    expect(find.byIcon(Icons.add), findsOneWidget);
    expect(find.byTooltip('添加分组'), findsNothing);
    await tester.ensureVisible(find.text('创建分组'));
    await tester.tap(find.text('创建分组'));
    await tester.pumpAndSettle();
    expect(find.text('新建分组'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox.shrink());
    const name = '特别长的分组名称用于小屏排版检查';
    groups.groups.add(const BookGroup(groupId: 1, groupName: name));
    await open();
    expect(find.byTooltip('添加分组'), findsOneWidget);
    expect(find.text('创建分组'), findsNothing);
    final more = find.byTooltip('分组操作 $name');
    for (final button in ['取消', '删除']) {
      await tester.ensureVisible(more);
      await tester.tap(more);
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除分组'));
      await tester.pumpAndSettle();
      expect(groups.groups, hasLength(1));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }
    expect(groups.groups, isEmpty);
    expect(find.text('创建分组'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
