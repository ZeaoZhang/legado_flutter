import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';

/// Compatibility entry point using the shared source login implementation.
class WebViewLoginPage extends StatelessWidget {
  final String url;
  final BookSource bookSource;
  const WebViewLoginPage({
    super.key,
    required this.url,
    required this.bookSource,
  });

  @override
  Widget build(BuildContext context) => SourceLoginPage(
    loginUrl: url,
    baseUrl: bookSource.bookSourceUrl,
    source: bookSource,
  );
}
