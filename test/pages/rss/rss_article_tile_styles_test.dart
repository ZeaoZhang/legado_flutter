import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/pages/rss/widgets/rss_article_tile.dart';

const headers = {'Referer': 'https://site.example/'};
const article = RssArticle(
  origin: 'https://source.example/feed',
  title: '标题',
  link: 'https://source.example/article',
  pubDate: '2026-07-13T10:00:00+08:00',
  description: '<p>这是一段摘要</p>',
  image: 'https://img.example.com/a.jpg',
);

Future<void> pumpTile(WidgetTester tester, Widget child) async {
  await tester.pumpWidget(MaterialApp(home: Scaffold(body: child)));
}

void main() {
  testWidgets('balanced tile shows source summary and 88x64 thumbnail', (tester) async {
    await pumpTile(tester, RssArticleTile.balanced(article: article, sourceName: '来源名', imageHeaders: headers, onTap: () {}));

    expect(find.text('标题'), findsOneWidget);
    expect(find.textContaining('来源名'), findsOneWidget);
    expect(find.textContaining('这是一段摘要'), findsOneWidget);
    final image = tester.widget<CachedNetworkImage>(find.byType(CachedNetworkImage));
    expect(image.httpHeaders, headers);
    expect(image.width, 88);
    expect(image.height, 64);
  });

  testWidgets('compact tile hides summary and thumbnail', (tester) async {
    await pumpTile(tester, RssArticleTile.compact(article: article, sourceName: '来源名', onTap: () {}));

    expect(find.text('标题'), findsOneWidget);
    expect(find.textContaining('来源名'), findsOneWidget);
    expect(find.textContaining('这是一段摘要'), findsNothing);
    expect(find.byType(CachedNetworkImage), findsNothing);
  });

  testWidgets('tile exposes merged semantics for unread and starred state', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpTile(tester, RssArticleTile.balanced(article: article, sourceName: '来源名', isStarred: true, onTap: () {}));

    expect(find.bySemanticsLabel(RegExp('标题.*未读.*已收藏')), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('read article omits unread indicator', (tester) async {
    await pumpTile(tester, RssArticleTile.balanced(article: article.copyWith(read: true), onTap: () {}));

    expect(find.byKey(const ValueKey('rss-article-unread-indicator')), findsNothing);
  });

  testWidgets('large text scale keeps title and action tappable', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.0)),
          child: Scaffold(body: RssArticleTile.balanced(article: article, sourceName: '来源名', onTap: () {})),
        ),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('标题'), findsOneWidget);
  });

  testWidgets('balanced tile renders in dark mode without color-only state', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(),
        home: Scaffold(
          body: RssArticleTile.balanced(
            article: article,
            isStarred: true,
            onTap: () {},
          ),
        ),
      ),
    );

    expect(find.byKey(const ValueKey('rss-article-unread-indicator')), findsOneWidget);
    expect(find.byIcon(Icons.star_rounded), findsOneWidget);
  });

  testWidgets('tile does not autofocus on render', (tester) async {
    await pumpTile(tester, RssArticleTile.balanced(article: article, sourceName: '来源名', onTap: () {}));

    final detector = tester.widget<FocusableActionDetector>(find.byType(FocusableActionDetector));
    expect(detector.autofocus, false);
  });
}
