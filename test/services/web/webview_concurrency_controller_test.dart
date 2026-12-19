import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/web/webview_concurrency_controller.dart';

void main() {
  test(
    'never starts more than the configured number of WebView tasks',
    () async {
      final controller = WebViewConcurrencyController.instance;
      controller.reset();
      addTearDown(controller.reset);

      final releases = List<Completer<void>>.generate(
        4,
        (_) => Completer<void>(),
      );
      var activeTasks = 0;
      var peakActiveTasks = 0;

      Future<void> runTask(int index) {
        return controller.execute(() async {
          activeTasks++;
          peakActiveTasks = peakActiveTasks > activeTasks
              ? peakActiveTasks
              : activeTasks;
          try {
            await releases[index].future;
          } finally {
            activeTasks--;
          }
        });
      }

      final first = runTask(0);
      final second = runTask(1);
      await Future<void>.delayed(Duration.zero);

      final queued = runTask(2);
      await Future<void>.delayed(Duration.zero);
      expect(
        controller.activeCount,
        WebViewConcurrencyController.maxConcurrent,
      );
      expect(controller.queueLength, 1);

      releases[0].complete();
      final fourth = runTask(3);
      await Future<void>.delayed(Duration.zero);

      expect(
        peakActiveTasks,
        lessThanOrEqualTo(WebViewConcurrencyController.maxConcurrent),
      );

      for (final release in releases.skip(1)) {
        if (!release.isCompleted) release.complete();
      }
      await Future.wait([first, second, queued, fourth]);
    },
  );
}
