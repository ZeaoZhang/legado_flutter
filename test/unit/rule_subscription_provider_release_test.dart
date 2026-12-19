import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/apis/source/book_source_request_context.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_source_compat.dart';
import 'package:legado_ios/models/rule_subscription.dart';
import 'package:legado_ios/providers/rule_subscription_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/subscription/rule_subscription_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Database testDb;
  late Dio dio;
  late RuleSubscriptionRepository subscriptions;
  late BookSourceRepository books;
  late RuleSubscriptionProvider provider;
  late RuleSubscriptionService service;
  final rss = RssSourceRepository.instance;
  final dbService = DatabaseService.instance;

  setUp(() async {
    testDb = await openDatabase(inMemoryDatabasePath);
    await dbService.recreateSchemaForTest(testDb);
    await dbService.setTestDatabase(testDb);

    dio = Dio();
    SharedPreferences.setMockInitialValues({});
    subscriptions = RuleSubscriptionRepository(databaseService: dbService);
    books = BookSourceRepository(databaseService: dbService);
    service = RuleSubscriptionService(
      dio: dio,
      subscriptionRepository: subscriptions,
      bookSourceRepository: books,
    );
    provider = RuleSubscriptionProvider(
      repository: subscriptions,
      dio: dio,
      bookSourceRepository: books,
    );
  });

  tearDown(() async {
    provider.dispose();
    await testDb.close();
    dbService.clearTestDatabase();
  });

  test('书源预览检查第四条并将同一版本写入，忽略之后变化的远端', () async {
    final subscription = RuleSubscription(
      id: 20001,
      name: '书源订阅',
      url: 'https://example.test/sources',
      lastUpdate: 0,
    );
    final sourceRules = [
      for (var i = 1; i <= 4; i++)
        {'bookSourceUrl': 'https://source$i.test', 'bookSourceName': '来源 $i'},
    ];
    await books.insertOrUpdateBookSources(
      sourceRules.map(BookSource.fromJson).toList(),
    );
    await provider.addSubscription(subscription);
    var requests = 0;
    sourceRules[3] = {
      ...sourceRules[3],
      'bookSourceName': '新版来源',
      'jsLib': 'function read() {}',
    };
    _respond(dio, () => {'version': '${++requests}', 'sources': sourceRules});

    final previews = await provider.previewUpdates(
      subscription: subscription,
      cancelToken: CancelToken(),
    );
    final preview = previews.single;
    expect(preview.sections['未变化'], hasLength(3));
    expect(preview.sections['修改'], [contains('新版来源')]);
    expect(preview.sections['冲突'], [contains('原名称：来源 4')]);
    expect(preview.sections['风险提示'], [contains('含脚本迹象')]);
    expect(
      (await books.getBookSourceByUrl('https://source4.test'))!.bookSourceName,
      '来源 4',
    );

    sourceRules[3] = {...sourceRules[3], 'bookSourceName': '未预览的远端版'};
    expect(await provider.applyUpdates(previews), isEmpty);
    expect(requests, 1);
    expect(
      (await books.getBookSourceByUrl('https://source4.test'))!.bookSourceName,
      '新版来源',
    );
    expect(
      (await subscriptions.getSubscriptionById(subscription.id))!.version,
      '1',
    );
  });

  for (final extras in <List<Object?>>[
    [null],
    [
      null,
      'not a source',
      [42],
    ],
  ]) {
    test('RSS 同步封包兼容驼峰字段，自动更新跳过 ${extras.length} 个非对象并记录摘要', () async {
      final subscription = RuleSubscription(
        id: 20002,
        name: 'RSS',
        url: 'https://example.test/rss',
        type: RuleSubscriptionType.rssSource.value,
        autoUpdate: true,
        lastUpdate: 0,
      );
      await subscriptions.insertOrUpdateSubscription(subscription);
      _respond(
        dio,
        () => {
          'version': 'rss1',
          'rss_sources': [
            {
              'sourceUrl': 'https://feed.test',
              'sourceName': '订阅源',
              'enabled': '0',
              'injectJs': 'function read() {}',
            },
            {'source_url': 'https://second.test', 'source_name': '第二个订阅源'},
            ...extras,
          ],
        },
      );
      final preview = (await service.previewUpdates([
        subscription,
      ], cancelToken: CancelToken())).single;
      expect(preview.sections['新增'], hasLength(2));
      expect(preview.sections['风险提示'], [contains('订阅源 · https://feed.test')]);
      expect(preview.sections['跳过'], [
        for (var i = 0; i < extras.length; i++) contains('第 ${i + 3} 条'),
      ]);
      expect(preview.ruleCount, 2);
      expect(await rss.getAllSources(), isEmpty);
      expect(
        await service.updateSubscriptions(
          await subscriptions.getSubscriptionsNeedingUpdate(),
        ),
        {subscription.id: 2},
      );
      expect((await rss.getSourceByUrl('https://feed.test'))!.enabled, isFalse);
      expect(
        (await rss.getSourceByUrl('https://second.test'))!.sourceName,
        '第二个订阅源',
      );
      final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
      expect((saved.version, saved.ruleCount), ('rss1', 2));
      await provider.loadSubscriptions();
      expect(
        provider.changeSummary(subscription.id),
        allOf(
          contains('自动更新'),
          contains('新增 2'),
          contains('跳过 ${extras.length}'),
          contains('风险提示 1'),
        ),
      );
    });
  }

  test('RSS 兼容解析跳过数组和同步封包中的非对象条目', () {
    final rows = [
      false,
      {'sourceUrl': 'https://feed.test', 'enabled': '0'},
      null,
    ];
    final expected = [
      {'source_url': 'https://feed.test', 'enabled': false},
    ];
    expect(RssSourceCompat.prepareSources(rows), expected);
    expect(RssSourceCompat.prepareSources({'rss_sources': rows}), expected);
  });

  Future<RuleSubscription> addRssSubscription() async {
    final subscription = RuleSubscription(
      id: 20006,
      name: 'RSS',
      url: 'https://example.test/rss',
      type: RuleSubscriptionType.rssSource.value,
      autoUpdate: true,
      lastUpdate: 1,
      version: 'before',
      ruleCount: 1,
    );
    await subscriptions.insertOrUpdateSubscription(subscription);
    return subscription;
  }

  Future<SubscriptionUpdatePreview> preview(
    RuleSubscription subscription,
  ) async => (await service.previewUpdates([
    subscription,
  ], cancelToken: CancelToken())).single;

  final original = BookSource(
    bookSourceUrl: 'https://source.test',
    bookSourceName: '原书源',
    searchUrl: 'https://source.test/search',
  );
  final book = Book(
    bookUrl: 'https://source.test/book',
    origin: original.bookSourceUrl,
  );
  final chapter = BookChapter(
    bookUrl: book.bookUrl,
    url: '/body',
    title: '正文',
    index: 0,
  );
  Future<BookSource> stored() async =>
      (await books.getBookSourceByUrl(original.bookSourceUrl))!;

  Future<RuleSubscription> subscribe(BookSource incoming) async {
    final subscription = RuleSubscription(
      id: 901,
      name: '订阅',
      url: 'https://example.test/subscription',
      type: RuleSubscriptionType.bookSource.value,
      autoUpdate: true,
      lastUpdate: 0,
    );
    await subscriptions.insertOrUpdateSubscription(subscription);
    _respond(dio, () => [incoming.toJson()]);
    return subscription;
  }

  Future<void> writeProgress() async {
    final requests = BookSourceService(
      books,
      bookSourceEngine: _RequestEngine()..finish.complete(),
    );
    expect(await requests.getChapterContent(original, book, chapter), '正文内容');
    await BookSourceService.pendingVariableSaves;
    expect((await stored()).variableStore, '{"lastChapter":"1"}');
  }

  for (final automatic in [false, true]) {
    test('${automatic ? '自动' : '手动'}刷新相同规则不写入、不清除正文请求的变量', () async {
      await books.insertOrUpdateBookSource(original);
      await writeProgress();
      final subscription = await subscribe(original);
      final snapshot = await preview(subscription);
      expect(snapshot.sections['未变化'], [contains(original.bookSourceName)]);
      expect(snapshot.sections['修改'], isEmpty);
      expect(snapshot.sections['冲突'], isEmpty);
      if (automatic) {
        expect(await service.updateSubscriptions([subscription]), {
          subscription.id: 0,
        });
      } else {
        expect(await service.applyPreview(snapshot), 0);
      }
      final preserved = await stored();
      expect(preserved.variableStore, '{"lastChapter":"1"}');
      expect(
        SourceEvidence.instance.summary(preserved, bookUrl: book.bookUrl).rank,
        3,
      );
    });

    for (final stage in ['搜索', '详情', '正文']) {
      test('${automatic ? '自动' : '手动'}订阅更新后，迟到的$stage变量不会撤销规则或写入新版', () async {
        await books.insertOrUpdateBookSource(original);
        final engine = _RequestEngine();
        final requests = BookSourceService(books, bookSourceEngine: engine);
        final pending = switch (stage) {
          '搜索' => requests.searchBook(original, '关键词'),
          '详情' => requests.getBookInfo(original, book.bookUrl),
          _ => requests.getChapterContent(original, book, chapter),
        };
        await engine.started.future;
        final subscription = RuleSubscription(
          id: 900,
          name: '订阅',
          url: 'https://example.test/subscription',
          type: RuleSubscriptionType.bookSource.value,
          autoUpdate: true,
          lastUpdate: 0,
        );
        await subscriptions.insertOrUpdateSubscription(subscription);
        final replacement = original.copyWith(
          searchUrl: 'https://changed.test/search',
        );
        _respond(dio, () => [replacement.toJson()]);
        if (automatic) {
          expect(await service.updateSubscriptions([subscription]), {
            subscription.id: 1,
          });
        } else {
          expect(await service.applyPreview(await preview(subscription)), 1);
        }
        expect((await stored()).searchUrl, replacement.searchUrl);
        engine.finish.complete();
        await pending;
        await BookSourceService.pendingVariableSaves;
        final saved = await stored();
        expect(saved.searchUrl, replacement.searchUrl);
        expect(saved.variableStore, isNull);
        expect(
          SourceEvidence.instance.summary(saved, bookUrl: book.bookUrl).rank,
          0,
        );
      });
    }
  }

  for (final (label, incoming, expectedWrites, keepState) in [
    ('未变化', original, 0, true),
    ('仅名称', original.copyWith(bookSourceName: '改名'), 1, true),
    (
      '搜索目的地',
      original.copyWith(searchUrl: 'https://changed.test/search'),
      1,
      false,
    ),
    ('认证', original.copyWith(loginUrl: '/login'), 1, false),
    (
      '正文规则',
      original.copyWith(ruleContent: ContentRule(content: 'article')),
      1,
      false,
    ),
  ]) {
    test('预览期间请求保存变量：$label', () async {
      await books.insertOrUpdateBookSource(original);
      final snapshot = await preview(await subscribe(incoming));
      await writeProgress();
      expect(await service.applyPreview(snapshot), expectedWrites);
      final saved = await stored();
      expect(saved.bookSourceName, incoming.bookSourceName);
      expect(saved.searchUrl, incoming.searchUrl);
      expect(saved.loginUrl, incoming.loginUrl);
      expect(saved.ruleContent?.content, incoming.ruleContent?.content);
      expect(saved.variableStore, keepState ? '{"lastChapter":"1"}' : null);
      expect(
        SourceEvidence.instance.summary(saved, bookUrl: book.bookUrl).rank,
        keepState ? 3 : 0,
      );
      if (!keepState) {
        expect(snapshot.sections['修改']!.single, contains('重置本机运行变量'));
      }
    });
  }

  test('延迟探测不能覆盖新变量、用户编辑、停用或删除', () async {
    final engine = _RequestEngine()..finish.complete();
    final requests = BookSourceService(books, bookSourceEngine: engine);
    Future<void Function()> deferred() async {
      final probe = await requests.probeChapterContent(
        original,
        book,
        chapter,
        timeout: const Duration(seconds: 2),
      );
      return probe.saveVariables!;
    }

    await books.insertOrUpdateBookSource(original);
    final late = await deferred();
    await books.updateBookSource(
      original.copyWith(variableStore: '{"cursor":"new"}'),
    );
    late();
    await BookSourceService.pendingVariableSaves;
    expect((await stored()).variableStore, '{"cursor":"new"}');
    await books.insertOrUpdateBookSource(original);
    final beforeEdit = await deferred();
    await books.updateBookSource(
      original.copyWith(bookSourceGroup: '新分组', header: 'changed'),
    );
    await books.setBookSourceEnabled(original.bookSourceUrl, false);
    beforeEdit();
    await BookSourceService.pendingVariableSaves;
    final edited = await stored();
    expect(edited.bookSourceGroup, '新分组');
    expect(edited.header, 'changed');
    expect(edited.enabled, isFalse);
    expect(edited.variableStore, isNull);
    final beforeDeletion = await deferred();
    await books.deleteBookSource(original.bookSourceUrl);
    beforeDeletion();
    await BookSourceService.pendingVariableSaves;
    expect(await books.getBookSourceByUrl(original.bookSourceUrl), isNull);
  });

  test('正文请求写入的状态可供后续规则使用，不外发也不抹掉本书的证据', () async {
    await books.insertOrUpdateBookSource(original);
    final engine = _RequestEngine()..finish.complete();
    final requests = BookSourceService(books, bookSourceEngine: engine);
    expect(await requests.getChapterContent(original, book, chapter), '正文内容');
    await BookSourceService.pendingVariableSaves;
    final saved = await stored();
    expect(jsonDecode(saved.variableStore!), {'lastChapter': '1'});
    expect(
      (await dbService.getAllBookSources()).single.variableStore,
      saved.variableStore,
    );
    expect(saved.toJson()['variable'], isNull);
    expect(saved.toRuleJson()['variable'], saved.variableStore);
    expect(saved.copyWith(enabled: false).toJson()['variable'], isNull);
    expect(
      SourceEvidence.instance.summary(saved, bookUrl: book.bookUrl).rank,
      3,
    );
    expect(SourceEvidence.instance.summary(saved, bookUrl: 'another').rank, 0);
    expect(
      SourceEvidence.instance
          .summary(
            saved.copyWith(bookSourceUrl: 'other'),
            bookUrl: book.bookUrl,
          )
          .rank,
      0,
    );
    await requests.getBookInfo(saved, book.bookUrl);
    await BookSourceService.pendingVariableSaves;
    expect(engine.priorValue, '1');
    final next = await stored();
    expect(jsonDecode(next.variableStore!), {
      'lastChapter': '1',
      'detailCursor': '2',
    });
    expect(
      SourceEvidence.instance.summary(next, bookUrl: book.bookUrl).rank,
      3,
    );
    await books.updateBookSource(next.copyWith(loginUrl: '/login2'));
    expect(
      SourceEvidence.instance
          .summary(await stored(), bookUrl: book.bookUrl)
          .rank,
      0,
    );
  });

  test('RSS 手动确认写入已预览的混合载荷，无需再次下载', () async {
    final subscription = await addRssSubscription();
    var requests = 0;
    _respond(dio, () => _rssPayload('v${++requests}'));
    final snapshot = await preview(subscription);
    expect(snapshot.sections['跳过'], [contains('2')]);
    expect(await service.applyPreview(snapshot), 1);
    expect(requests, 1);
    expect((await rss.getAllSources()).single.sourceName, 'v1');
    expect(
      (await subscriptions.getSubscriptionById(subscription.id))!.version,
      'v1',
    );
  });

  test('RSS 自动更新先提交时拒绝过期手动预览', () async {
    final subscription = await addRssSubscription();
    var version = 'manual';
    _respond(dio, () => _rssPayload(version));
    final snapshot = await preview(subscription);
    version = 'auto';
    expect(await service.updateSubscriptions([subscription]), {
      subscription.id: 1,
    });
    await expectLater(
      service.applyPreview(snapshot),
      throwsA(isA<StateError>()),
    );
    expect((await rss.getAllSources()).single.sourceName, 'auto');
    expect(
      (await subscriptions.getSubscriptionById(subscription.id))!.version,
      'auto',
    );
    expect(
      (await service.getSummaries([subscription]))[subscription.id],
      contains('自动更新'),
    );
  });

  test('RSS 同时确认同一订阅的手动和自动快照时只提交一份', () async {
    final subscription = await addRssSubscription();
    var version = 'manual';
    _respond(dio, () => _rssPayload(version));
    final manual = await preview(subscription);
    version = 'auto';
    final automatic = await preview(subscription);
    final competingService = RuleSubscriptionService(
      dio: dio,
      subscriptionRepository: subscriptions,
      bookSourceRepository: books,
    );

    final manualCommit = service.applyPreview(manual);
    final automaticCommit = expectLater(
      competingService.applyPreview(automatic, automatic: true),
      throwsA(isA<StateError>()),
    );
    expect(await manualCommit, 1);
    await automaticCommit;
    expect((await rss.getAllSources()).single.sourceName, 'manual');
    expect(
      (await subscriptions.getSubscriptionById(subscription.id))!.version,
      'manual',
    );
  });

  for (final autoFails in [false, true]) {
    test('RSS 手动先提交，丢弃迟到的自动${autoFails ? '下载失败' : '更新'}', () async {
      final subscription = await addRssSubscription();
      final downloading = Completer<void>();
      final finishDownload = Completer<void>();
      var calls = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) async {
            final automatic = ++calls == 2;
            if (automatic) {
              downloading.complete();
              await finishDownload.future;
              if (autoFails) {
                handler.reject(DioException(requestOptions: options));
                return;
              }
            }
            handler.resolve(
              Response<String>(
                requestOptions: options,
                statusCode: 200,
                data: jsonEncode(_rssPayload(automatic ? 'auto' : 'manual')),
              ),
            );
          },
        ),
      );
      final snapshot = await preview(subscription);
      final autoService = RuleSubscriptionService(
        dio: dio,
        subscriptionRepository: subscriptions,
        bookSourceRepository: books,
      );
      final automatic = autoService.updateSubscriptions([subscription]);
      await downloading.future;
      try {
        expect(await service.applyPreview(snapshot), 1);
      } finally {
        finishDownload.complete();
        expect(await automatic, {subscription.id: -1});
      }
      expect((await rss.getAllSources()).single.sourceName, 'manual');
      final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
      expect(
        (saved.version, saved.ruleCount, saved.status, saved.lastError),
        ('manual', 1, 0, null),
      );
      expect(
        (await service.getSummaries([subscription]))[subscription.id],
        contains('手动更新'),
      );
    });
  }

  test('RSS 当前自动下载失败时记录失败并保留上次成功的版本', () async {
    final subscription = await addRssSubscription();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          handler.reject(DioException(requestOptions: options));
        },
      ),
    );
    expect(await service.updateSubscriptions([subscription]), {
      subscription.id: -1,
    });
    final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
    expect(
      (saved.lastUpdate, saved.version, saved.ruleCount, saved.status),
      (1, 'before', 1, 2),
    );
    expect(saved.lastError, contains('下载失败'));
    expect(
      (await service.getSummaries([subscription]))[subscription.id],
      contains('更新失败'),
    );
  });

  test('RSS 自动下载期间关闭自动更新时保留订阅设置和规则', () async {
    final subscription = await addRssSubscription();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          await subscriptions.setAutoUpdate(subscription.id, false);
          handler.resolve(
            Response<String>(
              requestOptions: options,
              statusCode: 200,
              data: jsonEncode(_rssPayload('auto')),
            ),
          );
        },
      ),
    );
    expect(await service.updateSubscriptions([subscription]), {
      subscription.id: -1,
    });
    final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
    expect(
      (saved.autoUpdate, saved.lastUpdate, saved.version),
      (false, 1, 'before'),
    );
    expect(await rss.getAllSources(), isEmpty);
    expect(await service.getSummaries([subscription]), isEmpty);
  });

  test('RSS 确认时保留预览后本机新增的同地址规则', () async {
    final subscription = await addRssSubscription();
    _respond(dio, () => _rssPayload('remote'));
    final snapshot = await preview(subscription);
    await testDb.insert('rss_sources', {
      'source_url': 'https://feed.test',
      'source_name': 'local',
    });
    await expectLater(
      service.applyPreview(snapshot),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('本机规则已变更'),
        ),
      ),
    );
    expect((await rss.getAllSources()).single.sourceName, 'local');
    final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
    expect((saved.lastUpdate, saved.version), (1, 'before'));
  });

  for (final automatic in [false, true]) {
    test('RSS ${automatic ? '自动' : '手动'}写入第二条规则失败时回滚全部规则和订阅状态', () async {
      final subscription = await addRssSubscription();
      await testDb.insert('rss_sources', {
        'source_url': 'https://feed.test',
        'source_name': 'local',
      });
      await testDb.execute('''
        CREATE TRIGGER reject_rss_insert BEFORE INSERT ON rss_sources
        WHEN NEW.source_url = 'https://rejected.test'
        BEGIN SELECT RAISE(ABORT, 'rejected source'); END;
      ''');
      _respond(
        dio,
        () => {
          'version': 'remote',
          'rss_sources': [
            {'sourceUrl': 'https://feed.test', 'sourceName': 'remote'},
            {'sourceUrl': 'https://rejected.test', 'sourceName': 'rejected'},
          ],
        },
      );
      if (automatic) {
        expect(await service.updateSubscriptions([subscription]), {
          subscription.id: -1,
        });
      } else {
        await expectLater(
          service.applyPreview(await preview(subscription)),
          throwsA(isA<DatabaseException>()),
        );
      }
      expect((await rss.getAllSources()).single.sourceName, 'local');
      expect(
        (await subscriptions.getSubscriptionById(subscription.id))!.toJson(),
        subscription.toJson(),
      );
      expect(await service.getSummaries([subscription]), isEmpty);
    });
  }

  test('批量取消中断在途下载且不会请求下一个订阅', () async {
    final first = RuleSubscription(
      id: 20003,
      name: '慢订阅',
      url: 'https://slow.test',
      lastUpdate: 0,
    );
    final second = RuleSubscription(
      id: 20004,
      name: '后续订阅',
      url: 'https://next.test',
      lastUpdate: 0,
      customOrder: 1,
    );
    await subscriptions.insertOrUpdateSubscriptions([first, second]);
    final requests = <String>[];
    final started = Completer<void>();
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          requests.add(options.uri.host);
          started.complete();
          options.cancelToken!.whenCancel.then(handler.reject);
        },
      ),
    );
    final token = CancelToken();
    final pending = expectLater(
      provider.previewUpdates(cancelToken: token),
      throwsA(isA<DioException>()),
    );
    await started.future;
    token.cancel();
    await pending;
    expect(requests, ['slow.test']);
    expect(await books.getAllBookSources(), isEmpty);
    expect((await subscriptions.getSubscriptionById(first.id))!.lastUpdate, 0);
  });

  test('本机规则在确认前变更时拒绝应用过期预览', () async {
    final subscription = RuleSubscription(
      id: 20006,
      name: '已有订阅',
      url: 'https://example.test/stale',
      lastUpdate: 0,
    );
    const url = 'https://existing.test';
    await subscriptions.insertOrUpdateSubscription(subscription);
    await books.insertOrUpdateBookSources([
      BookSource(bookSourceUrl: url, bookSourceName: '旧规则'),
    ]);
    _respond(dio, () => {'bookSourceUrl': url, 'bookSourceName': '远端新规则'});
    final previews = await provider.previewUpdates(cancelToken: CancelToken());
    await books.insertOrUpdateBookSources([
      BookSource(bookSourceUrl: url, bookSourceName: '手动修改后的规则'),
    ]);
    final failures = await provider.applyUpdates(previews);
    expect(failures[subscription.id], contains('本机规则已变更'));
    expect((await books.getBookSourceByUrl(url))!.bookSourceName, '手动修改后的规则');
  });

  test('拉取失败保留本机规则和此前同步状态', () async {
    final subscription = RuleSubscription(
      id: 20005,
      name: '已有订阅',
      url: 'https://example.test/bad',
      lastUpdate: 123,
      version: '旧版',
      ruleCount: 1,
    );
    await subscriptions.insertOrUpdateSubscription(subscription);
    await books.insertOrUpdateBookSources([
      BookSource(
        bookSourceUrl: 'https://existing.test',
        bookSourceName: '本机规则',
      ),
    ]);
    _respond(dio, () => ['不是规则']);
    final previews = await provider.previewUpdates(cancelToken: CancelToken());
    expect(previews.single.error, contains('订阅格式无效'));
    await provider.applyUpdates(previews);
    expect((await books.getAllBookSources()).single.bookSourceName, '本机规则');
    final saved = (await subscriptions.getSubscriptionById(subscription.id))!;
    expect((saved.lastUpdate, saved.version, saved.ruleCount), (123, '旧版', 1));
  });
}

class _RequestEngine extends BookSourceEngine {
  final started = Completer<void>();
  final finish = Completer<void>();
  Object? priorValue;

  Future<void> _request(
    BookSourceRequestContext context,
    String key,
    String value,
  ) async {
    priorValue = context.getStoreVariable('lastChapter');
    context.ruleContext.setVariable(key, value);
    if (!started.isCompleted) started.complete();
    await finish.future;
  }

  @override
  Future<List<SearchBook>> searchBooks(
    BookSource source,
    String keyword, {
    int page = 1,
    CancelToken? cancelToken,
    Duration timeout = const Duration(seconds: 30),
    int maxResults = 0,
    BookSourceRequestContext? requestContext,
  }) async {
    await _request(requestContext!, 'searchCursor', '3');
    return [SearchBook(bookUrl: '/book', name: keyword)];
  }

  @override
  Future<Book> getBookInfo(
    BookSource source,
    String bookUrl, {
    BookSourceRequestContext? requestContext,
  }) async {
    await _request(requestContext!, 'detailCursor', '2');
    return Book(bookUrl: bookUrl, origin: source.bookSourceUrl);
  }

  @override
  Future<String> getChapterContent(
    BookSource source,
    BookChapter chapter, {
    Book? book,
    String? nextChapterUrl,
    BookSourceRequestContext? requestContext,
  }) async {
    await _request(requestContext!, 'lastChapter', '1');
    SourceEvidence.instance.recordContent(source, book!.bookUrl, chapter.url);
    return '正文内容';
  }
}

void _respond(Dio dio, Object Function() payload) {
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, handler) {
        handler.resolve(
          Response<String>(
            requestOptions: options,
            statusCode: 200,
            data: jsonEncode(payload()),
          ),
        );
      },
    ),
  );
}

Map<String, Object> _rssPayload(String version) => {
  'version': version,
  'rss_sources': [
    {'sourceUrl': 'https://feed.test', 'sourceName': version},
    null,
  ],
};
