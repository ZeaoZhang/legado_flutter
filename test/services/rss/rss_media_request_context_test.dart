import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/rss/rss_media_request_context.dart';

void main() {
  test('parses inline URL headers and strips option suffix', () async {
    final context = await resolveRssMediaRequestContext(
      rawUrl:
          'https://img.example.com/a.jpg,{"headers":{"Referer":"https://site.example/"}}',
      source: const RssSource(enabledCookieJar: false),
    );

    expect(context.url, 'https://img.example.com/a.jpg');
    expect(context.headers, {'Referer': 'https://site.example/'});
  });

  test('merges source headers and inline headers with inline override', () async {
    final context = await resolveRssMediaRequestContext(
      rawUrl:
          'https://img.example.com/a.jpg,{"headers":{"Referer":"https://inline.example/"}}',
      source: const RssSource(
        header: '{"Referer":"https://source.example/","User-Agent":"UA"}',
        enabledCookieJar: false,
      ),
    );

    expect(context.url, 'https://img.example.com/a.jpg');
    expect(context.headers, {
      'Referer': 'https://inline.example/',
      'User-Agent': 'UA',
    });
  });

  test('adds fallback referer when no referer exists', () async {
    final context = await resolveRssMediaRequestContext(
      rawUrl: 'https://img.example.com/a.jpg',
      fallbackReferer: 'https://article.example/post',
    );

    expect(context.url, 'https://img.example.com/a.jpg');
    expect(context.headers, {'Referer': 'https://article.example/post'});
  });

  test('returns empty url without headers for blank input', () async {
    final context = await resolveRssMediaRequestContext(rawUrl: '   ');

    expect(context.url, '');
    expect(context.headers, isNull);
  });
}
