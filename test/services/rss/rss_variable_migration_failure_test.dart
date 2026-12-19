import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/rss/rss_template_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart'
    show databaseFactoryFfiNoIsolate;

import '../../test_utils/rss_test_db.dart';
import '../../test_utils/rss_test_fixtures.dart';

class _FailingVariableStore extends InMemorySharedPreferencesStore {
  _FailingVariableStore() : super.empty();

  final Set<String> failingKeys = {};

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (failingKeys.contains(key)) return false;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('迁移新键写入失败时保留旧键，订阅地址中止修改', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final store = _FailingVariableStore();
    SharedPreferencesStorePlatform.instance = store;
    final prefs = await SharedPreferences.getInstance();
    expect(prefs, isNotNull);

    const oldUrl = 'https://example.invalid/old';
    const newUrl = 'https://example.invalid/new';
    final engine = RssTemplateEngine.instance;
    await engine.initialize();
    await engine.clearAllVariables();
    await engine.setVariable(oldUrl, '旧规则变量');
    store.failingKeys.add(
      'flutter.rss_source_variable_${Uri.encodeComponent(newUrl)}',
    );

    expect(
      await engine.migrateVariable(oldUrl, newUrl),
      RssVariableMigration.failed,
    );
    expect(engine.getVariable(oldUrl), '旧规则变量');
    expect(engine.getVariable(newUrl), isNull);
    expect(
      prefs.getString(
        'rss_source_variable_${Uri.encodeComponent(oldUrl)}',
      ),
      '旧规则变量',
    );
    expect(
      prefs.getString(
        'rss_source_variable_${Uri.encodeComponent(newUrl)}',
      ),
      isNull,
    );

    // Provider aborts the URL change and surfaces the failure to the editor.
    final db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
    );
    addTearDown(() => db.close());
    await createRssTestTables(db);
    final service = DatabaseService.instance;
    await service.setTestDatabase(db);
    addTearDown(service.clearTestDatabase);
    final original = rssTestSource(url: oldUrl, name: '原源');
    await seedRssSource(db, original);
    final provider = RSSManagementProvider(databaseService: service);
    addTearDown(provider.dispose);

    await expectLater(
      provider.updateRssSource(
        original,
        original.copyWith(sourceUrl: newUrl, sourceName: '新名'),
      ),
      throwsA(isA<RssVariableMigrationException>()),
    );
    final repo = RssRepository(databaseService: service);
    expect((await repo.getSourceByUrl(oldUrl))!.sourceName, '原源');
    expect(await repo.getSourceByUrl(newUrl), isNull);
    expect(engine.getVariable(oldUrl), '旧规则变量');
    expect(engine.getVariable(newUrl), isNull);
  });
}
