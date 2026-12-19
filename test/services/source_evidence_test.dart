import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/services/source_evidence.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const book = 'https://example.test/books/1?token=private-book-token';
  const other = 'https://example.test/books/2';
  const chapter = '$book/chapter/1';
  final source = BookSource(
    bookSourceUrl: 'https://example.test',
    bookSourceName: 'Test',
    ruleContent: ContentRule(content: '#body@text'),
  );
  late DateTime now;
  late SourceEvidence evidence;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 1, 1, 12);
    evidence = SourceEvidence(clock: () => now);
    await evidence.load();
  });

  tearDown(() => evidence.flush());

  test('keeps browsing stages and books separate and recovers by stage', () {
    evidence.recordSearch(source, const [book, other]);
    evidence.recordToc(source, book);
    evidence.recordContent(source, book, chapter);
    expect(evidence.summary(source).state, '最近读通');
    expect(evidence.summary(source, bookUrl: book).label, '曾读通某章');
    expect(evidence.summary(source, bookUrl: other).rank, 1);

    now = now.add(const Duration(hours: 1));
    evidence.recordContent(source, book, chapter, failure: '需登录');
    evidence.recordToc(source, book);
    final failed = evidence.summary(source, bookUrl: book);
    expect(failed.state, '需登录');
    expect(failed.rank, 0);
    expect(failed.details, contains('正文需登录 2026-01-01 13:00'));
    expect(failed.details, contains('正文上次成功 2026-01-01 12:00'));
    expect(evidence.summary(source, bookUrl: other).state, '搜到');

    evidence.recordContent(source, book, chapter);
    expect(evidence.summary(source, bookUrl: book).rank, 3);
  });

  test('an empty search has its own outcome and ages out old proof', () {
    evidence.recordSearch(source, const [book]);
    now = now.add(const Duration(days: 7));
    evidence.recordSearch(source, const []);
    expect(evidence.summary(source).rank, 1);
    expect(evidence.summary(source).details, contains('搜索无命中'));
    now = now.add(const Duration(milliseconds: 1));
    expect(evidence.summary(source).state, '未验证');
    expect(evidence.summary(source).details, contains('2026-01-01 12:00'));
  });

  test(
    'persists only local summaries and discards replaced or deleted evidence',
    () async {
      evidence.recordContent(source, book, chapter);
      evidence.recordToc(source, book, failure: 'private-exception-message');
      await evidence.flush();
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString('source_evidence_v1')!;
      expect(stored, isNot(contains('private-book-token')));
      expect(stored, isNot(contains('private-exception-message')));
      final restored = SourceEvidence(clock: () => now);
      await restored.load();
      expect(restored.summary(source, bookUrl: book).state, '待检查');
      expect(
        restored.summary(source, bookUrl: book).details,
        contains('目录请求失败'),
      );

      final replacement = source.copyWith(
        ruleContent: ContentRule(content: '#new@text'),
      );
      expect(restored.summary(replacement).state, '未验证');
      await restored.sourcesChanged([replacement]);
      restored.recordContent(source, book, chapter);
      expect(restored.summary(source).state, '未验证');
      restored.recordToc(replacement, book);
      expect(restored.summary(replacement).state, '目录可开');
      await restored.removeSources([replacement.bookSourceUrl]);
      final reopened = SourceEvidence(clock: () => now);
      await reopened.load();
      expect(reopened.summary(replacement).state, '未验证');
    },
  );

  test(
    'request configuration changes invalidate evidence without a timestamp change',
    () async {
      evidence.recordContent(source, book, chapter);
      final replacements = {
        'anti-crawler configuration': source.copyWith(antiCrawlerConfig: '{}'),
        'cookies': source.copyWith(cookies: 'session=new'),
        'source variables': source.copyWith(variableStore: '{"host":"other"}'),
        'request rate': source.copyWith(concurrentRate: '1/1000'),
        'discovery URL': source.copyWith(exploreUrl: '/new-discovery'),
        'discovery rule': source.copyWith(
          ruleExplore: ExploreRule(bookList: 'article'),
        ),
      };
      for (final entry in replacements.entries) {
        expect(evidence.summary(entry.value).state, '未验证', reason: entry.key);
        expect(
          evidence.summary(entry.value, bookUrl: book).rank,
          0,
          reason: entry.key,
        );
      }
      expect(evidence.summary(source.copyWith(bookSourceGroup: '新分组')).rank, 3);

      final replacement = replacements['anti-crawler configuration']!;
      await evidence.sourcesChanged([replacement]);
      evidence.recordContent(source, book, chapter);
      expect(evidence.summary(replacement, bookUrl: book).rank, 0);
    },
  );

  test(
    'request progress survives reload; credentials and destinations invalidate old events',
    () async {
      await evidence.sourcesChanged([source]);
      evidence.recordContent(source, book, chapter);
      final updated = source.copyWith(
        variableStore: '{"lastChapter":"1","cursor":42}',
      );
      await evidence.sourcesChanged([updated]);
      expect(evidence.summary(updated, bookUrl: book).rank, 3);
      await evidence.flush();
      final restored = SourceEvidence(clock: () => now);
      await restored.load();
      expect(restored.summary(updated, bookUrl: book).rank, 3);
      for (final key in [
        'accessToken',
        'cookie',
        'host',
        'baseUrl',
        'sessionId',
      ]) {
        final changed = updated.copyWith(variableStore: '{"$key":"changed"}');
        expect(restored.summary(changed, bookUrl: book).rank, 0, reason: key);
      }
      final authenticated = updated.copyWith(header: 'changed');
      await restored.sourcesChanged([authenticated]);
      restored.recordContent(updated, book, chapter);
      expect(restored.summary(authenticated, bookUrl: book).rank, 0);
    },
  );

  test('evicts old per-book evidence and preserves source-level history', () {
    evidence.recordContent(source, book, chapter);
    for (var i = 0; i < 20; i++) {
      evidence.recordSearch(source, ['$other/$i']);
    }
    expect(evidence.summary(source, bookUrl: book).state, '未验证');
    expect(evidence.summary(source, bookUrl: '$other/19').state, '搜到');
    expect(evidence.summary(source).state, '最近读通');
  });
}
