class WebViewControllerLifecycle {
  const WebViewControllerLifecycle._();

  static bool isDisposedControllerError(Object error) {
    final message = error.toString().toLowerCase();
    final mentionsController =
        message.contains('inappwebviewcontroller') ||
        message.contains('webviewcontroller');
    final mentionsDisposed =
        message.contains('used after being disposed') ||
        message.contains('has been disposed') ||
        (message.contains('once the') && message.contains('disposed'));
    return mentionsController && mentionsDisposed;
  }
}
