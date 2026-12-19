import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/apis/source/book_source_engine.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'placeholder searchUrl should be skipped without network request',
    () async {
      final BookSourceEngine engine = BookSourceEngine();
      final BookSource source = BookSource(
        bookSourceUrl: 'http://test.example.com',
        bookSourceName: '占位搜索源',
        searchUrl: '-',
      );

      final results = await engine.searchBooks(source, '真实历史默认游戏');

      expect(results, isEmpty);
    },
  );
}
