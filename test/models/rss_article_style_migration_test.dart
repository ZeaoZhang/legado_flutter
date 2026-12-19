import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/providers/rss_articles_provider.dart';

void main() {
  test('legacy articleStyle values map to two density values', () {
    expect(RssArticleDensity.fromLegacyStyle(0), RssArticleDensity.balanced);
    expect(RssArticleDensity.fromLegacyStyle(1), RssArticleDensity.balanced);
    expect(RssArticleDensity.fromLegacyStyle(2), RssArticleDensity.balanced);
    expect(RssArticleDensity.fromLegacyStyle(3), RssArticleDensity.compact);
    expect(RssArticleDensity.fromLegacyStyle(99), RssArticleDensity.balanced);
  });

  test('density persists using compatible legacy integers', () {
    expect(RssArticleDensity.balanced.legacyStyle, 0);
    expect(RssArticleDensity.compact.legacyStyle, 3);
    expect(RssArticleDensity.balanced.label, '平衡');
    expect(RssArticleDensity.compact.label, '紧凑');
  });
}
