import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/dict_query_history.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/providers/book_group_provider.dart';
import 'package:legado_ios/providers/dict_provider.dart';
import 'package:legado_ios/providers/replace_rule_provider.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/repositories/dict_query_history_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

class _FakeTTSService extends TTSService {
  TTSEngine? lastEngine;
  HttpTTS? lastHttpTTS;
  double? lastSpeechRate;
  double? lastVolume;
  double? lastPitch;
  String? lastLanguage;
  String? lastVoice;

  @override
  Future<List<String>> getLanguages() async => ['zh-CN', 'en-US'];

  @override
  Future<List<String>> getVoices() async => ['release-voice'];

  @override
  Future<void> setEngine(TTSEngine engine, {HttpTTS? httpTts}) async {
    lastEngine = engine;
    lastHttpTTS = httpTts;
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    lastSpeechRate = rate;
  }

  @override
  Future<void> setVolume(double volume) async {
    lastVolume = volume;
  }

  @override
  Future<void> setPitch(double pitch) async {
    lastPitch = pitch;
  }

  @override
  Future<void> setLanguage(String? language) async {
    lastLanguage = language;
  }

  @override
  Future<void> setVoice(String? voice) async {
    lastVoice = voice;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  final dbService = DatabaseService.instance;

  Future<void> createReleaseTables(Database db) async {
    await db.execute('''
      CREATE TABLE books (
        book_url TEXT PRIMARY KEY,
        origin TEXT NOT NULL DEFAULT 'local',
        group_id INTEGER NOT NULL DEFAULT 0,
        type INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE book_groups (
        group_id INTEGER PRIMARY KEY,
        group_name TEXT NOT NULL DEFAULT '',
        cover TEXT,
        order_num INTEGER NOT NULL DEFAULT 0,
        enable_refresh INTEGER NOT NULL DEFAULT 1,
        show INTEGER NOT NULL DEFAULT 1,
        book_sort INTEGER NOT NULL DEFAULT -1
      )
    ''');
    await db.execute('''
      CREATE TABLE replace_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL DEFAULT '',
        "group" TEXT,
        pattern TEXT NOT NULL DEFAULT '',
        replacement TEXT NOT NULL DEFAULT '',
        scope_title INTEGER NOT NULL DEFAULT 0,
        scope_content INTEGER NOT NULL DEFAULT 1,
        exclude_scope TEXT,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        is_regex INTEGER NOT NULL DEFAULT 1,
        scope TEXT,
        timeout INTEGER NOT NULL DEFAULT 3000,
        sort_order INTEGER NOT NULL DEFAULT 0,
        time INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE http_tts (
        id INTEGER PRIMARY KEY,
        name TEXT NOT NULL DEFAULT '',
        url TEXT NOT NULL DEFAULT '',
        content_type TEXT,
        concurrent_rate TEXT,
        login_url TEXT,
        login_ui TEXT,
        header TEXT,
        js_lib TEXT,
        enabled_cookie_jar INTEGER NOT NULL DEFAULT 0,
        login_check_js TEXT,
        enabled INTEGER NOT NULL DEFAULT 1,
        enable_dic TEXT,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE dict_rules (
        name TEXT PRIMARY KEY,
        url_rule TEXT NOT NULL DEFAULT '',
        show_rule TEXT NOT NULL DEFAULT '',
        enabled INTEGER NOT NULL DEFAULT 1,
        sort_number INTEGER NOT NULL DEFAULT 0,
        last_update_time INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE dict_query_history (
        word TEXT PRIMARY KEY,
        query_time INTEGER NOT NULL,
        query_count INTEGER NOT NULL DEFAULT 1,
        dict_name TEXT NOT NULL DEFAULT ''
      )
    ''');
  }

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    testDb = await openDatabase(
      inMemoryDatabasePath,
      version: 1,
      onCreate: (db, version) async {
        await createReleaseTables(db);
      },
    );
    await dbService.setTestDatabase(testDb);
  });

  tearDown(() async {
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('分组管理新增、编辑、删除会更新书籍归属和 Provider 状态', () async {
    final provider = BookGroupProvider(databaseService: dbService);
    await testDb.insert('books', {
      'book_url': 'release-book',
      'origin': 'remote',
      'group_id': 1,
      'type': 0,
    });

    expect(await provider.addGroup(groupName: '发布测试分组'), isTrue);
    expect(provider.groups.single.groupName, '发布测试分组');

    final group = provider.groups.single;
    expect(
      await provider.updateGroup(group.copyWith(groupName: '发布测试分组-编辑')),
      isTrue,
    );
    expect(provider.groups.single.groupName, '发布测试分组-编辑');

    await testDb.update(
      'books',
      {'group_id': provider.groups.single.groupId},
      where: 'book_url = ?',
      whereArgs: ['release-book'],
    );
    expect(await provider.deleteGroup(provider.groups.single.groupId), isTrue);
    expect(provider.groups, isEmpty);
    expect(
      (await testDb.query(
        'books',
        where: 'book_url = ?',
        whereArgs: ['release-book'],
      )).single['group_id'],
      0,
    );
  });

  test('替换规则新增、编辑、筛选、批量禁用和删除路径有效', () async {
    final provider = ReplaceRuleProvider(databaseService: dbService);
    await provider.initialize();

    final rule = ReplaceRule(
      id: 101,
      name: '发布测试替换',
      group: '发布测试',
      pattern: '旧词',
      replacement: '新词',
      isRegex: false,
      sortOrder: 3,
    );
    await provider.addReplaceRule(rule);

    expect(provider.replaceRules, hasLength(1));
    expect(provider.replaceRules.single.name, '发布测试替换');
    expect(provider.testReplaceRule(rule, '旧词内容'), '新词内容');

    await provider.updateReplaceRule(rule.copyWith(replacement: '最终词'));
    expect(provider.replaceRules.single.replacement, '最终词');

    provider.setSearchQuery('最终');
    expect(provider.replaceRules.single.id, 101);
    provider.clearFilters();

    provider.toggleRuleSelection(101);
    await provider.enableSelectedRules(false);
    expect(provider.getReplaceRule(101)!.isEnabled, isFalse);

    await provider.deleteSelectedRules();
    expect(provider.replaceRules, isEmpty);
    expect(
      Sqflite.firstIntValue(
        await testDb.rawQuery('SELECT COUNT(*) FROM replace_rules'),
      ),
      0,
    );
  });

  test('HTTP TTS 配置新增、选择、编辑、导出和删除路径有效', () async {
    final fakeTTS = _FakeTTSService();
    final provider = TTSConfigProvider(
      databaseService: dbService,
      ttsService: fakeTTS,
    );
    await provider.initialize();

    final config = HttpTTS(
      id: 202,
      name: '发布测试 TTS',
      url: 'https://tts.example/speak?text={{content}}',
      contentType: 'audio/mpeg',
      concurrentRate: '2',
      loginUrl: 'https://tts.example/login',
      loginUi: 'username,password',
      header: '{"User-Agent":"ReleaseTest"}',
      jsLib: 'function sign(){}',
      enabledCookieJar: true,
      loginCheckJs: 'result',
      lastUpdateTime: 1,
    );

    await provider.addHttpTTS(config);
    expect(provider.httpTTSList.single.name, '发布测试 TTS');
    expect(provider.httpTTSList.single.enabledCookieJar, isTrue);
    expect(provider.selectedHttpTTS!.id, 202);

    await provider.setEngine(TTSEngine.http);
    expect(fakeTTS.lastEngine, TTSEngine.http);
    expect(fakeTTS.lastHttpTTS!.id, 202);

    await provider.updateHttpTTS(config.copyWith(name: '发布测试 TTS-编辑'));
    expect(provider.httpTTSList.single.name, '发布测试 TTS-编辑');
    expect(provider.exportHttpTTSList(), contains('发布测试 TTS-编辑'));

    await provider.deleteHttpTTS(202);
    expect(provider.httpTTSList, isEmpty);
    expect(provider.engine, TTSEngine.system);
  });

  test('词典规则新增、编辑、启停、历史记录搜索和删除路径有效', () async {
    final provider = DictProvider();
    await provider.loadDictRules();

    final rule = DictRule.create(
      name: '发布测试词典',
      urlRule: 'https://dict.example/search?q=\${key}',
      showRule: '.result@text',
      sortNumber: 2,
    );
    await provider.addDictRule(rule);
    expect(provider.dictRules.single.name, '发布测试词典');
    expect(provider.dictRules.single.enabled, isTrue);

    await provider.updateDictRule(
      rule.copyWith(showRule: '.edited@text', sortNumber: 1),
    );
    expect(provider.dictRules.single.showRule, '.edited@text');
    expect(provider.searchDictRules('发布测试'), hasLength(1));

    await provider.toggleDictRuleEnabled(rule.name);
    expect(provider.dictRules.single.enabled, isFalse);

    final historyRepo = DictQueryHistoryRepository(databaseService: dbService);
    await historyRepo.insertOrUpdateQueryHistory(
      DictQueryHistory.create(word: 'release-word', dictName: rule.name),
    );
    await historyRepo.insertOrUpdateQueryHistory(
      DictQueryHistory.create(word: 'release-word', dictName: rule.name),
    );
    await provider.loadQueryHistory();
    expect(provider.queryHistory.single.queryCount, 2);
    expect(await provider.searchQueryHistory('release'), hasLength(1));
    expect(await provider.deleteQueryHistoryItem('release-word'), isTrue);
    expect(provider.queryHistory, isEmpty);

    await provider.deleteDictRule(rule.name);
    expect(provider.dictRules, isEmpty);
  });
}
