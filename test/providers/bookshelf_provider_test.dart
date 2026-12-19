import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final (olderFails, newerFails, newerFirst) in [
    (false, false, true),
    (true, false, true),
    (false, true, true),
    (true, false, false),
    (false, false, false),
  ]) {
    final scenario =
        'old fails=$olderFails, new fails=$newerFails, '
        'new finishes first=$newerFirst';
    test('group refresh race: $scenario', () async {
      SharedPreferences.setMockInitialValues({});
      final repository = _ControlledShelf();
      final shelf = BookshelfProvider(
        databaseService: DatabaseService.instance,
        repository: repository,
      );
      addTearDown(shelf.dispose);

      final older = shelf.switchGroup(1);
      await repository.started[1]!.future;
      final newer = shelf.switchGroup(2);
      await repository.started[2]!.future;
      expect(shelf.isLoading, isTrue);

      void finish(int group, bool fail) {
        final response = repository.responses[group]!;
        if (fail) {
          response.completeError(StateError('group $group failed'));
        } else {
          response.complete([Book(bookUrl: 'book://$group', origin: 'remote')]);
        }
      }

      void expectLatestResult() {
        expect(shelf.currentGroupId, 2);
        expect(shelf.isLoading, isFalse);
        expect(shelf.error, newerFails ? contains('group 2 failed') : isNull);
        expect(
          shelf.books.map((book) => book.bookUrl),
          newerFails ? [] : ['book://2'],
        );
      }

      if (newerFirst) {
        finish(2, newerFails);
        await newer;
        expectLatestResult();
        finish(1, olderFails);
        await older;
      } else {
        finish(1, olderFails);
        await older;
        expect(shelf.isLoading, isTrue);
        expect(shelf.error, isNull);
        expect(shelf.books, isEmpty);
        finish(2, newerFails);
        await newer;
      }
      expectLatestResult();
    });
  }
}

class _ControlledShelf extends BookRepository {
  _ControlledShelf() : super(databaseService: DatabaseService.instance);

  final started = {1: Completer<void>(), 2: Completer<void>()};
  final responses = {1: Completer<List<Book>>(), 2: Completer<List<Book>>()};

  @override
  Future<List<Book>> getBooksWithFilter({
    int? groupId,
    String? origin,
    int? type,
    String? keyword,
    String? orderBy,
  }) {
    started[groupId]!.complete();
    return responses[groupId]!.future;
  }
}
