import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/services/reading/image_decode_future_cache.dart';

void main() {
  test(
    'byte pressure respects recent hits and ignores late cleared loads',
    () async {
      final cache = ImageDecodeFutureCache<String, int>(
        maxBytes: 8,
        sizeOf: (n) => n,
      );
      final old = Completer<int>();
      final stale = cache.getOrLoad('a', () => old.future);
      cache.clear();
      await cache.getOrLoad('a', () async => 3);
      await cache.getOrLoad('b', () async => 3);
      await cache.getOrLoad('a', () async => 0);
      old.complete(100);
      await stale;
      await cache.getOrLoad('c', () async => 5);
      expect(cache.containsKey('a'), isTrue);
      expect(cache.containsKey('b'), isFalse);
      expect(cache.containsKey('c'), isTrue);
      await cache.getOrLoad('large', () async => 20);
      expect(cache.containsKey('large'), isFalse);
      expect(cache.containsKey('a'), isTrue);
      expect(cache.containsKey('c'), isTrue);
    },
  );
  test('failed image futures remain cached until explicit retry', () async {
    final cache = ImageDecodeFutureCache<String, int>();
    final failure = Completer<int>();
    var loadCount = 0;

    final first = cache.getOrLoad('image', () {
      loadCount++;
      return failure.future;
    });
    final firstExpectation = expectLater(first, throwsA(isA<StateError>()));
    failure.completeError(
      StateError('network unavailable'),
      StackTrace.current,
    );
    await firstExpectation;

    final rebuilt = cache.getOrLoad('image', () async {
      loadCount++;
      return 2;
    });
    expect(identical(rebuilt, first), isTrue);
    expect(loadCount, 1);

    cache.remove('image');
    final retried = cache.getOrLoad('image', () async {
      loadCount++;
      return 3;
    });
    expect(await retried, 3);
    expect(loadCount, 2);
  });

  test(
    'successful image bytes can be explicitly retried after decode failure',
    () async {
      final cache = ImageDecodeFutureCache<String, int>();
      var loadCount = 0;

      expect(
        await cache.getOrLoad('corrupt-image', () async {
          loadCount++;
          return 1;
        }),
        1,
      );
      expect(
        await cache.getOrLoad('corrupt-image', () async {
          loadCount++;
          return 2;
        }),
        1,
      );
      expect(loadCount, 1);

      cache.remove('corrupt-image');
      expect(
        await cache.getOrLoad('corrupt-image', () async {
          loadCount++;
          return 2;
        }),
        2,
      );
      expect(loadCount, 2);
    },
  );

  test(
    'successful LRU eviction never removes an in-flight image future',
    () async {
      final cache = ImageDecodeFutureCache<String, int>(
        maxSuccessfulEntries: 1,
      );
      final pending = Completer<int>();
      var pendingLoadCount = 0;
      final pendingFuture = cache.getOrLoad('pending', () {
        pendingLoadCount++;
        return pending.future;
      });

      expect(await cache.getOrLoad('success-1', () async => 1), 1);
      await Future<void>.delayed(Duration.zero);
      expect(await cache.getOrLoad('success-2', () async => 2), 2);
      await Future<void>.delayed(Duration.zero);

      expect(cache.containsKey('pending'), isTrue);
      expect(cache.containsKey('success-1'), isFalse);
      final reusedPending = cache.getOrLoad('pending', () async {
        pendingLoadCount++;
        return 4;
      });
      expect(identical(reusedPending, pendingFuture), isTrue);
      expect(pendingLoadCount, 1);

      pending.complete(5);
      expect(await reusedPending, 5);
    },
  );
}
