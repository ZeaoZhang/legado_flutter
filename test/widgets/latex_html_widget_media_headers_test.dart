import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/widgets/latex_html_widget.dart';

void main() {
  testWidgets('passes HTTP headers to native HTML images', (tester) async {
    const headers = {'Referer': 'https://site.example/'};

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LatexHtmlWidget(
            data: '<img src="https://img.example.com/a.jpg">',
            httpHeaders: headers,
          ),
        ),
      ),
    );

    final image = tester.widget<Image>(find.byType(Image));
    final provider = image.image as NetworkImage;
    expect(provider.headers, headers);
  });

  testWidgets('does not request native HTML images while headers load', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: LatexHtmlWidget(
            data: '<img src="https://img.example.com/a.jpg">',
            deferImageLoading: true,
          ),
        ),
      ),
    );

    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.photo), findsOneWidget);
  });
}
