import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/pages/rss/rss_source_edit_screen.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate;

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

class _RecoveryStore extends InMemorySharedPreferencesStore {
  _RecoveryStore() : super.empty();

  final Set<String> failingSets = {};
  final Set<String> failingRemoves = {};
  bool failCommitPublication = false;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failingSets.contains(key)) return false;
    if (failCommitPublication && key.startsWith(_journalPlatformPrefix) &&
        jsonDecode(value as String)['committed'] == true) return false;
    return super.setValue(valueType, key, value);
  }

  @override
  Future<bool> remove(String key) async {
    if (failingRemoves.contains(key)) return false;
    return super.remove(key);
  }
}

const oldUrl = 'https://example.invalid/old';
const newUrl = 'https://example.invalid/new';
const targetUrl = 'https://example.invalid/target';
const _journalPlatformPrefix = 'flutter.rss_source_variable_journal_';

String _prefKey(String key) => 'flutter.$key';
String _variableKey(String url) =>
    'rss_source_variable_${Uri.encodeComponent(url)}';
String _variablePlatformKey(String url) => _prefKey(_variableKey(url));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final service = DatabaseService.instance;
  late _RecoveryStore store;
  late SharedPreferences prefs;
  late Database db;
  late RSSManagementProvider provider;
  late RssRepository repo;
  late RssSource original;
  late RssTemplateEngine engine;

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    store = _RecoveryStore();
    SharedPreferencesStorePlatform.instance = store;
    prefs = await SharedPreferences.getInstance();
    engine = RssTemplateEngine.instance..resetForTesting();
    await engine.initialize();
    await engine.clearAllVariables();

    db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    await createRssTestTables(db);
    await service.setTestDatabase(db);
    provider = RSSManagementProvider(databaseService: service);
    repo = RssRepository(databaseService: service);
    original = rssTestSource(url: oldUrl, name: '旧源');
    await seedRssSource(db, original);
  });

  tearDown(() async {
    await engine.clearAllVariables();
    provider.dispose();
    service.clearTestDatabase();
    await db.close();
  });

  test('中止回滚删除新键失败时目标源读值不变，重启仍隔离并在恢复后清理', () async {
    final target = rssTestSource(url: targetUrl, name: '目标源');
    await seedRssSource(db, target);
    await engine.setVariable(oldUrl, '旧规则值');
    expect(engine.getVariable(targetUrl), isNull);

    // The SQL update fails because the target URL already has a subscription;
    // then deleting the prewritten target variable also fails.
    store.failingRemoves.add(_variablePlatformKey(targetUrl));
    await expectLater(
      provider.updateRssSource(
        original,
        original.copyWith(sourceUrl: targetUrl, sourceName: '改址'),
      ),
      throwsA(isA<RssVariableMigrationException>()),
    );

    expect((await repo.getSourceByUrl(oldUrl))!.sourceName, '旧源');
    expect((await repo.getSourceByUrl(targetUrl))!.sourceName, '目标源');
    expect(engine.getVariable(oldUrl), '旧规则值');
    expect(engine.getVariable(targetUrl), isNull);
    expect(
      prefs.getString(
        'rss_source_variable_${Uri.encodeComponent(targetUrl)}',
      ),
      '旧规则值',
      reason: 'the failed physical delete leaves a residual key that must stay hidden',
    );

    // Simulated process restart while the delete still fails.
    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(oldUrl), '旧规则值');
    expect(restarted.getVariable(targetUrl), isNull);

    // Restart after storage recovers cleans the residual key and journal.
    store.failingRemoves.clear();
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(oldUrl), '旧规则值');
    expect(recovered.getVariable(targetUrl), isNull);
    expect(
      prefs.getString(
        'rss_source_variable_${Uri.encodeComponent(targetUrl)}',
      ),
      isNull,
    );
  });

  test('回滚残留屏蔽不覆盖目标源之后明确设置的变量', () async {
    await seedRssSource(db, rssTestSource(url: targetUrl));
    await engine.setVariable(oldUrl, '旧源值');
    store.failingRemoves.add(_variablePlatformKey(targetUrl));
    await expectLater(
      provider.updateRssSource(original, original.copyWith(sourceUrl: targetUrl)),
      throwsA(isA<RssVariableMigrationException>()),
    );
    final oldJournal = _prefKey(prefs.getKeys().singleWhere(
        (key) => _prefKey(key).startsWith(_journalPlatformPrefix)));
    store.failingRemoves.add(oldJournal);
    await engine.setVariable(targetUrl, '目标源自己的值');
    expect(engine.getVariable(targetUrl), '目标源自己的值');
    expect(engine.getVariable(oldUrl), '旧源值');

    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(targetUrl), '目标源自己的值');
    store.failingRemoves.clear();
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(targetUrl), '目标源自己的值');
    expect(recovered.getVariable(oldUrl), '旧源值');
  });

  test('SQLite 已提交但尚未发布日志时重启恢复新地址变量', () async {
    await engine.setVariable(oldUrl, '规则值');
    const token = 'crash-after-sql-commit';
    expect(await engine.prepareVariableMigration(oldUrl, newUrl,
        databaseToken: token), RssVariableMigration.migrated);
    await service.updateRssSource(oldUrl, {'source_url': newUrl},
        variableMigrationToken: token);
    // No completeVariableMigration call: the process died after SQLite commit.
    expect(engine.getVariable(newUrl), isNull);
    expect(await repo.getSourceByUrl(oldUrl), isNull);
    expect(await repo.getSourceByUrl(newUrl), isNotNull);

    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(newUrl), '规则值');
    expect(restarted.getVariable(oldUrl), isNull);
    expect(prefs.getString(_variableKey(oldUrl)), isNull);
    expect(await service.hasRssVariableMigrationReceipt(token), isFalse);
  });

  test('提交状态持久化失败仍立即启用新值，重启保留用户修改及清除', () async {
    await engine.setVariable(oldUrl, '规则值');
    store.failCommitPublication = true;
    final outcome = await provider.updateRssSource(
        original, original.copyWith(sourceUrl: newUrl));
    expect(outcome, RssSourceUpdateOutcome.updatedWithVariableCleanupPending);
    expect(engine.getVariable(oldUrl), isNull);
    expect(engine.getVariable(newUrl), '规则值');
    expect(prefs.getString(_variableKey(newUrl)), '规则值');

    await engine.setVariable(newUrl, '新规则值');
    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(newUrl), '新规则值');
    expect(restarted.getVariable(oldUrl), isNull);
    await restarted.clearVariable(newUrl);

    store.failCommitPublication = false;
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(newUrl), isNull);
    expect(recovered.getVariable(oldUrl), isNull);
    expect(prefs.getString(_variableKey(oldUrl)), isNull);
    expect(prefs.getString(_variableKey(newUrl)), isNull);
  });

  test('连续改址时各旧地址独立屏蔽，重启也不会恢复旧变量', () async {
    await engine.setVariable(oldUrl, '规则值');
    store.failingRemoves.addAll([
      _variablePlatformKey(oldUrl), _variablePlatformKey(newUrl),
    ]);
    await provider.updateRssSource(original, original.copyWith(sourceUrl: newUrl));
    final moved = (await repo.getSourceByUrl(newUrl))!;
    await provider.updateRssSource(moved, moved.copyWith(sourceUrl: targetUrl));
    expect(engine.getVariable(oldUrl), isNull);
    expect(engine.getVariable(newUrl), isNull);
    expect(engine.getVariable(targetUrl), '规则值');
    expect(prefs.getString(_variableKey(oldUrl)), '规则值');
    expect(prefs.getString(_variableKey(newUrl)), '规则值');

    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(oldUrl), isNull);
    expect(restarted.getVariable(newUrl), isNull);
    expect(restarted.getVariable(targetUrl), '规则值');

    // The intermediate address can clean up independently of the first.
    store.failingRemoves.remove(_variablePlatformKey(newUrl));
    final partiallyRecovered = RssTemplateEngine.forTesting();
    await partiallyRecovered.initialize();
    expect(partiallyRecovered.getVariable(oldUrl), isNull);
    expect(partiallyRecovered.getVariable(newUrl), isNull);
    expect(partiallyRecovered.getVariable(targetUrl), '规则值');
    expect(prefs.getString(_variableKey(newUrl)), isNull);
    expect(prefs.getString(_variableKey(oldUrl)), '规则值');
    store.failingRemoves.clear();
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(oldUrl), isNull);
    expect(recovered.getVariable(newUrl), isNull);
    expect(recovered.getVariable(targetUrl), '规则值');
    expect(prefs.getString(_variableKey(oldUrl)), isNull);
  });

  test('改回旧地址时旧日志和物理清理均失败仍保留最新激活状态', () async {
    await engine.setVariable(oldUrl, '规则值');
    store.failingRemoves.add(_variablePlatformKey(oldUrl));
    await provider.updateRssSource(original, original.copyWith(sourceUrl: newUrl));
    final oldJournal = _prefKey(prefs.getKeys().singleWhere(
        (key) => _prefKey(key).startsWith(_journalPlatformPrefix)));
    store.failingRemoves.add(oldJournal);
    final moved = (await repo.getSourceByUrl(newUrl))!;
    await engine.setVariable(newUrl, '最新值');
    store.failingRemoves.add(_variablePlatformKey(newUrl));
    await provider.updateRssSource(moved, moved.copyWith(sourceUrl: oldUrl));
    expect(engine.getVariable(oldUrl), '最新值');
    expect(engine.getVariable(newUrl), isNull);

    // Even if both physical deletes become possible while journal deletion
    // still fails, the newer activation must not be erased by the old mask.
    store.failingRemoves.removeAll([
      _variablePlatformKey(oldUrl), _variablePlatformKey(newUrl),
    ]);
    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(oldUrl), '最新值');
    expect(restarted.getVariable(newUrl), isNull);
    await restarted.setVariable(oldUrl, '用户更新');
    final stillBlocked = RssTemplateEngine.forTesting();
    await stillBlocked.initialize();
    expect(stillBlocked.getVariable(oldUrl), '用户更新');
    expect(stillBlocked.getVariable(newUrl), isNull);
    store.failingRemoves.clear();
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(oldUrl), '用户更新');
    expect(recovered.getVariable(newUrl), isNull);
    expect(prefs.getString(_variableKey(oldUrl)), '用户更新');
  });

  testWidgets('旧键清理未完成时编辑页提示可恢复状态而非更新成功', (tester) async {
    await engine.setVariable(oldUrl, '规则值');
    store.failingRemoves.add(_variablePlatformKey(oldUrl));
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: provider,
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => RssSourceEditScreen(rssSource: original),
                  ),
                ),
                child: const Text('编辑'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), newUrl);
    final save = find.text('保存');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.textContaining('旧地址模板变量未能完全清理'), findsOneWidget);
    expect(find.text('更新成功'), findsNothing);
  });

  test('旧键清理失败保留旧地址屏蔽，重启/改回后读值与清理恢复', () async {
    await engine.setVariable(oldUrl, '规则值');
    final oldKey = _variableKey(oldUrl);
    final newKey = _variableKey(newUrl);
    store.failingRemoves.add(_variablePlatformKey(oldUrl));

    final outcome = await provider.updateRssSource(
      original,
      original.copyWith(sourceUrl: newUrl),
    );
    expect(outcome, RssSourceUpdateOutcome.updatedWithVariableCleanupPending);
    expect(provider.lastUpdateWarning, isNotNull);
    expect(engine.getVariable(newUrl), '规则值');
    expect(engine.getVariable(oldUrl), isNull);
    expect(
      prefs.getString(_variableKey(oldUrl)),
      '规则值',
      reason: 'old physical key remains when its delete fails',
    );
    final moved = (await repo.getSourceByUrl(newUrl))!;
    expect(moved.sourceUrl, newUrl);

    // Restart while cleanup still fails keeps old hidden and new readable.
    final restarted = RssTemplateEngine.forTesting();
    await restarted.initialize();
    expect(restarted.getVariable(newUrl), '规则值');
    expect(restarted.getVariable(oldUrl), isNull);

    // Recovered restart cleans the old residual without deleting the new key.
    store.failingRemoves.clear();
    final recovered = RssTemplateEngine.forTesting();
    await recovered.initialize();
    expect(recovered.getVariable(newUrl), '规则值');
    expect(recovered.getVariable(oldUrl), isNull);
    expect(prefs.getString(newKey), '规则值');
    expect(prefs.getString(oldKey), isNull);

    // Changing back no longer conflicts with the residual old key.
    final back = await provider.updateRssSource(
      moved,
      moved.copyWith(sourceUrl: oldUrl),
    );
    expect(back, RssSourceUpdateOutcome.updated);
    expect(provider.lastUpdateWarning, isNull);
    expect(engine.getVariable(oldUrl), '规则值');
    expect(engine.getVariable(newUrl), isNull);

    final finalEngine = RssTemplateEngine.forTesting();
    await finalEngine.initialize();
    expect(finalEngine.getVariable(oldUrl), '规则值');
    expect(finalEngine.getVariable(newUrl), isNull);
    expect(prefs.getString(oldKey), '规则值');
    expect(prefs.getString(newKey), isNull);
    expect(prefs.getString(_variableKey(oldUrl)), '规则值');
    expect(prefs.getString(_variableKey(newUrl)), isNull);
  });
}
