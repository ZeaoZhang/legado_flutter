import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/web/webview_controller_lifecycle.dart';

void main() {
  group('WebViewControllerLifecycle', () {
    test('detects disposed InAppWebViewController errors', () {
      final error = StateError(
        'A MacOSInAppWebViewController was used after being disposed.\n'
        'Once the MacOSInAppWebViewController has been disposed, it can no longer be used.',
      );

      expect(WebViewControllerLifecycle.isDisposedControllerError(error), isTrue);
    });

    test('does not classify unrelated StateError values', () {
      expect(
        WebViewControllerLifecycle.isDisposedControllerError(
          StateError('WebView is already in use. Call releaseWebView first.'),
        ),
        isFalse,
      );
      expect(
        WebViewControllerLifecycle.isDisposedControllerError(
          Exception('random disposed resource'),
        ),
        isFalse,
      );
    });
  });
}
