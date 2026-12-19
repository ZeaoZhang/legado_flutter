import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/settings/source_settings.dart';

void main() {
  group('SourceSettings search timeout defaults', () {
    test(
      'new settings default to 30 seconds, unlimited per-source results, and 20 per batch',
      () {
        const settings = SourceSettings();

        expect(settings.searchTimeout, 30);
        expect(settings.maxBooksPerSource, 0);
        expect(settings.searchResultBatchSize, 20);
      },
    );

    test('missing persisted timeout uses 30 seconds', () {
      final settings = SourceSettings.fromJson(const <String, dynamic>{});

      expect(settings.searchTimeout, 30);
    });

    test('explicit persisted timeout remains unchanged', () {
      final settings = SourceSettings.fromJson(const <String, dynamic>{
        'searchTimeout': 5,
      });

      expect(settings.searchTimeout, 5);
    });

    test('missing persisted per-source cap remains unlimited', () {
      final settings = SourceSettings.fromJson(const <String, dynamic>{});

      expect(settings.maxBooksPerSource, 0);
    });

    test('explicit persisted per-source cap remains unchanged', () {
      final settings = SourceSettings.fromJson(const <String, dynamic>{
        'maxBooksPerSource': 12,
      });

      expect(settings.maxBooksPerSource, 12);
    });
  });
}
