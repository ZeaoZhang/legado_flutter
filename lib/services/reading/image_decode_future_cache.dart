import 'dart:async';

class ImageDecodeFutureCache<K, V> {
  ImageDecodeFutureCache({
    this.maxSuccessfulEntries = 64,
    this.maxBytes,
    this.sizeOf,
  }) : assert(maxSuccessfulEntries > 0),
       assert(maxBytes == null || (maxBytes > 0 && sizeOf != null));

  final int? maxBytes;
  final int Function(V value)? sizeOf;
  int _bytes = 0;

  final int maxSuccessfulEntries;
  final Map<K, Future<V>> _entries = <K, Future<V>>{};
  final Map<K, int> _sizes = <K, int>{};

  int get length => _entries.length;

  bool containsKey(K key) => _entries.containsKey(key);

  Future<V> getOrLoad(K key, Future<V> Function() loader) {
    final cached = _entries[key];
    if (cached != null) {
      _entries.remove(key);
      _entries[key] = cached;
      return cached;
    }

    final future = Future<V>.sync(loader);
    _entries[key] = future;
    unawaited(
      future.then<void>(
        (value) {
          if (!identical(_entries[key], future)) return;
          final size = sizeOf?.call(value) ?? 0;
          final budget = maxBytes;
          if (budget != null && size > budget) {
            remove(key);
            return;
          }
          _sizes[key] = size;
          _bytes += size;
          _evictSuccessfulEntries();
        },
        onError: (Object error, StackTrace stackTrace) {
          // Keep failed futures until an explicit retry removes the key.
        },
      ),
    );
    return future;
  }

  bool remove(K key) {
    _bytes -= _sizes.remove(key) ?? 0;
    return _entries.remove(key) != null;
  }

  void clear() {
    _entries.clear();
    _sizes.clear();
    _bytes = 0;
  }

  void _evictSuccessfulEntries() {
    while (_sizes.length > maxSuccessfulEntries ||
        (maxBytes != null && _bytes > maxBytes!)) {
      var found = false;
      late K oldestSuccessfulKey;
      for (final key in _entries.keys) {
        if (_sizes.containsKey(key)) {
          oldestSuccessfulKey = key;
          found = true;
          break;
        }
      }
      if (!found) return;
      remove(oldestSuccessfulKey);
    }
  }
}
