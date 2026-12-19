import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/utils/book_source_initializer.dart';

void main() {
  test(
    'startup inspects metadata and loads rules only for a source being repaired',
    () async {
      final repository = _StartupSources();
      await BookSourceInitializer(repository: repository).initialize();

      expect(repository.deleted, ['bad-demo']);
      expect(repository.fullReads, ['bad-source']);
      expect(repository.countObservedRepair, isTrue);
      final repaired = repository.saved.single;
      expect(repaired.bookSourceUrl, 'bad-source');
      expect(repaired.enabled, isFalse);
      expect(repaired.enabledExplore, isFalse);
      expect(repaired.searchUrl, '/find?q={{key}}');
      expect(repaired.bookSourceComment, contains('现有备注'));
    },
  );
}

class _StartupSources extends BookSourceRepository {
  final deleted = <String>[];
  final fullReads = <String>[];
  final saved = <BookSource>[];
  bool countObservedRepair = false;

  @override
  Future<List<({String url, String name, String? comment})>>
  getBookSourceValidationEntries() async => [
    (url: 'https://valid.example/', name: 'Valid', comment: null),
    (url: 'bad-demo', name: '示例条目', comment: null),
    (url: 'bad-source', name: 'Existing source', comment: '现有备注'),
  ];

  @override
  Future<List<BookSource>> getAllBookSources({String? orderBy}) async =>
      throw StateError('Startup must not decode the full rule catalog');

  @override
  Future<int> deleteBookSource(String sourceUrl) async {
    deleted.add(sourceUrl);
    return 1;
  }

  @override
  Future<BookSource?> getBookSourceByUrl(String sourceUrl) async {
    fullReads.add(sourceUrl);
    return BookSource(
      bookSourceUrl: sourceUrl,
      bookSourceName: 'Existing source',
      bookSourceComment: '现有备注',
      searchUrl: '/find?q={{key}}',
    );
  }

  @override
  Future<void> insertOrUpdateBookSource(BookSource source) async {
    saved.add(source);
  }

  @override
  Future<int> getEnabledBookSourceCount() async {
    countObservedRepair = saved.isNotEmpty && deleted.isNotEmpty;
    return 1;
  }
}
