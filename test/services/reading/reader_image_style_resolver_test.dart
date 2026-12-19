import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/services/reading/reader_image_style_resolver.dart';

void main() {
  test('per-book setting has highest priority', () {
    expect(
      ReaderImageStyleResolver.resolve(
        bookType: BookType.image,
        bookSetting: ' single ',
        userSetting: 'FULL',
        sourceRule: 'TEXT',
      ),
      ReaderImageStyleResolver.single,
    );
  });

  test('explicit reader setting overrides source rule', () {
    expect(
      ReaderImageStyleResolver.resolve(
        bookType: BookType.text,
        userSetting: 'FULL',
        sourceRule: 'TEXT',
      ),
      ReaderImageStyleResolver.full,
    );
  });

  test('source rule is used when user settings are empty', () {
    expect(
      ReaderImageStyleResolver.resolve(
        bookType: BookType.text,
        sourceRule: 'text',
      ),
      ReaderImageStyleResolver.text,
    );
  });

  test('image and file types default to FULL; other types to DEFAULT', () {
    expect(
      ReaderImageStyleResolver.resolve(bookType: BookType.image),
      ReaderImageStyleResolver.full,
    );
    expect(
      ReaderImageStyleResolver.resolve(bookType: BookType.file),
      ReaderImageStyleResolver.full,
    );
    expect(
      ReaderImageStyleResolver.resolve(bookType: BookType.text),
      ReaderImageStyleResolver.defaultStyle,
    );
  });

  test('unknown style values do not override the source/default', () {
    expect(
      ReaderImageStyleResolver.resolve(
        bookType: BookType.text,
        bookSetting: 'unsupported',
        sourceRule: 'SINGLE',
      ),
      ReaderImageStyleResolver.single,
    );
  });
}
