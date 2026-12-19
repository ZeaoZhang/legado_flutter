import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';

void main() {
  group('BookSource 类型归一化', () {
    test('bookSourceType=4 时应归一化为漫画类型 2', () {
      final source = BookSource.fromJson({
        'bookSourceUrl': 'https://example.com',
        'bookSourceName': '测试源',
        'bookSourceType': 4,
      });

      expect(source.bookSourceType, 2);
    });

    test('非法类型应回退到文本类型 0', () {
      final source = BookSource.fromJson({
        'bookSourceUrl': 'https://example.com',
        'bookSourceName': '测试源',
        'bookSourceType': 99,
      });

      expect(source.bookSourceType, 0);
    });

    test('copyWith 传入 4 时也应归一化为 2', () {
      final source = BookSource(
        bookSourceUrl: 'https://example.com',
        bookSourceName: '测试源',
      );

      final updated = source.copyWith(bookSourceType: 4);

      expect(updated.bookSourceType, 2);
    });
  });
}
