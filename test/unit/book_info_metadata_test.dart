import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_metadata.dart';

void main() {
  test('displayKindOrNull hides numeric-only source ids', () {
    expect(BookInfoMetadata.displayKindOrNull('1156170266'), isNull);
    expect(BookInfoMetadata.displayKindOrNull('  1156170266  '), isNull);
  });

  test('displayKindOrNull keeps readable kind labels', () {
    expect(BookInfoMetadata.displayKindOrNull('玄幻\n奇幻'), '玄幻 奇幻');
  });
}
