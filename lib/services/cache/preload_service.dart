import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:battery_plus/battery_plus.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/preload_config.dart';
import 'package:legado_ios/models/preload_task.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:legado_ios/utils/manga_image_parser.dart';

/// One reader can close while a second reader is opening the same book.
class _ReadingWindow {
  _ReadingWindow(this.bookUrl);
  final String bookUrl;
  final cancel = CancelToken();
  int dispatches = 0;
  Timer? idle;
  void Function()? onIdle;
}

class _ChapterJob {
  _ChapterJob(this.window, this.task, this.run);
  final _ReadingWindow window;
  PreloadTask task;
  final Future<void> Function(_ChapterJob) run;
  final finished = Completer<void>();
}

/// Online chapter prefetching. The queue only runs when work is available.
class PreloadService {
  PreloadService({
    required ChapterRepository chapterRepository,
    required BookSourceRepository bookSourceRepository,
    required ChapterCacheService chapterCacheService,
    required Battery battery,
    required Connectivity connectivity,
    required Future<PreloadConfig> Function() loadConfig,
  }) : _chapters = chapterRepository,
       _sources = bookSourceRepository,
       _cache = chapterCacheService,
       _battery = battery,
       _connectivity = connectivity,
       _loadConfig = loadConfig;

  final ChapterRepository _chapters;
  final BookSourceRepository _sources;
  final ChapterCacheService _cache;
  final Battery _battery;
  final Connectivity _connectivity;
  final Future<PreloadConfig> Function() _loadConfig;
  final _windows = <Object, _ReadingWindow>{};
  final _pending = <_ChapterJob>[];
  final _running = <_ChapterJob>{};
  final _imageClients = <CancelToken?, Set<HttpClient>>{};
  final _history = <PreloadTask>[];
  final _taskUpdates = StreamController<PreloadTask>.broadcast();
  final _statisticsUpdates = StreamController<PreloadStatistics>.broadcast();
  final _speedSamples = <double>[];
  Future<void>? _initializing;
  PreloadConfig _config = const PreloadConfig();
  bool _disposed = false;
  int _revision = 0;
  bool _checkingQueue = false;
  Timer? _conditionRetry;

  PreloadConfig get config => _config;
  Stream<PreloadTask> get taskUpdates => _taskUpdates.stream;
  Stream<PreloadStatistics> get statisticsUpdates => _statisticsUpdates.stream;
  List<PreloadTask> get tasks => [
    ..._history,
    for (final job in _running)
      if (!job.window.cancel.isCancelled) job.task,
    for (final job in _pending) job.task,
  ];

  Future<void> initialize() => _initializing ??= _loadConfig().then((saved) {
    if (!_disposed && _revision == 0) _config = saved;
  });

  void updateConfig(PreloadConfig config) {
    if (_config == config) return;
    _config = config;
    _revision++;
    _cancelAll();
  }

  Future<bool> _allowed() async {
    if (_disposed || !_config.enabled) return false;
    try {
      if (_config.wifiOnly) {
        final connections = await _connectivity.checkConnectivity();
        if (!connections.contains(ConnectivityResult.wifi)) return false;
      }
      if (_config.pauseOnLowBattery) {
        final level = await _battery.batteryLevel;
        if (level >= 0 && level < _config.lowBatteryThreshold) return false;
      }
      return !_disposed && _config.enabled;
    } catch (_) {
      // A failed platform check must never break foreground reading.
      return false;
    }
  }

  void updateReadingSpeed(int charsRead, int durationMs) {
    if (durationMs <= 0 || charsRead <= 0) return;
    _speedSamples.add(charsRead * 1000 / durationMs);
    if (_speedSamples.length > 10) _speedSamples.removeAt(0);
  }

  int get _forwardCount {
    final count = _config.chapterCount.clamp(1, 20);
    switch (_config.strategy) {
      case PreloadStrategy.sequential:
        return count;
      case PreloadStrategy.aggressive:
        return count * 2;
      case PreloadStrategy.smart:
        if (_speedSamples.isEmpty) return count;
        final speed =
            _speedSamples.reduce((a, b) => a + b) / _speedSamples.length;
        if (speed > 50) return count * 2;
        if (speed > 30) return (count * 1.5).round();
        return count;
    }
  }

  /// Use the live TOC, including reverse order, volume headers and source
  /// changes. A background caller without a reader can use the saved TOC.
  Future<void> triggerPreload(
    Book book,
    int currentChapterIndex, {
    Object? owner,
    List<BookChapter>? chapters,
    void Function(BookChapter)? onCached,
  }) async {
    if (_disposed || book.isLocalBook) return;
    final key = owner ?? book.bookUrl;
    cancelReader(key);
    final window = _ReadingWindow(book.bookUrl);
    _windows[key] = window;
    try {
      await initialize();
      if (!await _allowed() || window.cancel.isCancelled) return;
      final rows =
          chapters ?? await _chapters.getChaptersByBookUrl(book.bookUrl);
      if (window.cancel.isCancelled ||
          currentChapterIndex < 0 ||
          currentChapterIndex >= rows.length) {
        return;
      }

      final count = _forwardCount;
      final extra = _config.enableIdlePreload
          ? _config.chapterCount.clamp(1, 20)
          : 0;
      final forward = <int>[];
      for (
        var i = currentChapterIndex + 1;
        i < rows.length && forward.length < count + extra;
        i++
      ) {
        if (!rows[i].isSectionHeader) forward.add(i);
      }
      final behind = switch (_config.strategy) {
        PreloadStrategy.sequential => 0,
        PreloadStrategy.smart => 1,
        PreloadStrategy.aggressive => 2,
      };
      final immediate = forward.take(count).toList();
      var previous = currentChapterIndex;
      for (var n = 0; n < behind; n++) {
        final index = readableRow(rows, previous - 1, backwards: true);
        if (index == null) break;
        immediate.add(index);
        previous = index;
      }

      Future<void> enqueue(Iterable<int> indexes) async {
        window.dispatches++;
        final waits = <Future<void>>[];
        for (final index in indexes) {
          if (window.cancel.isCancelled) break;
          final chapter = rows[index];
          final next = readableRow(rows, index + 1);
          final task = PreloadTask(
            id: '${book.bookUrl}_${chapter.url}_$index',
            bookUrl: book.bookUrl,
            chapterIndex: index,
            chapterTitle: chapter.title,
            priority: (index - currentChapterIndex).abs() == 1
                ? PreloadPriority.urgent
                : PreloadPriority.normal,
            createdAt: DateTime.now(),
          );
          final job = _ChapterJob(
            window,
            task,
            (job) => _loadChapter(
              job,
              book,
              chapter,
              next == null ? null : rows[next].url,
              onCached,
            ),
          );
          _pending.add(job);
          waits.add(job.finished.future);
          _taskUpdates.add(task);
        }
        if (waits.isNotEmpty) {
          _statisticsUpdates.add(statistics);
          _drain();
          await Future.wait(waits);
        }
        window.dispatches--;
        _forgetWindowIfIdle(key, window);
      }

      if (forward.length > count) {
        window.onIdle = () {
          window.onIdle = null;
          unawaited(enqueue(forward.skip(count)));
        };
        recordActivity(key);
      }
      await enqueue(immediate);
    } finally {
      _forgetWindowIfIdle(key, window);
    }
  }

  void _forgetWindowIfIdle(Object owner, _ReadingWindow window) {
    if (window.dispatches == 0 &&
        window.onIdle == null &&
        _windows[owner] == window) {
      _windows.remove(owner);
    }
  }

  void recordActivity(Object owner) {
    final window = _windows[owner];
    final callback = window?.onIdle;
    if (window == null || callback == null) return;
    window.idle?.cancel();
    window.idle = Timer(
      Duration(seconds: _config.idleDelaySeconds.clamp(1, 60)),
      () {
        window.idle = null;
        callback();
      },
    );
  }

  bool get _canDispatch =>
      !_disposed &&
      _config.enabled &&
      _pending.isNotEmpty &&
      _running.length < _config.maxConcurrentDownloads.clamp(1, 5);

  void _drain() {
    if (!_canDispatch || _checkingQueue || _conditionRetry != null) return;
    _checkingQueue = true;
    unawaited(_dispatch());
  }

  Future<void> _dispatch() async {
    try {
      while (_canDispatch) {
        final revision = _revision;
        final allowed = await _allowed();
        if (!_canDispatch) break;
        if (revision != _revision) continue;
        if (!allowed) {
          // Battery level does not have a change stream. Check both conditions
          // again only while there is work waiting for them.
          _conditionRetry = Timer(const Duration(seconds: 1), () {
            _conditionRetry = null;
            _drain();
          });
          break;
        }
        final job = _pending.removeAt(0);
        _running.add(job);
        job.task = job.task.copyWith(
          status: PreloadTaskStatus.inProgress,
          startedAt: DateTime.now(),
        );
        _taskUpdates.add(job.task);
        _statisticsUpdates.add(statistics);
        unawaited(_execute(job));
      }
    } finally {
      _checkingQueue = false;
    }
  }

  Future<void> _execute(_ChapterJob job) async {
    try {
      await job.run(job);
    } catch (error) {
      job.task = job.task.copyWith(
        status: PreloadTaskStatus.failed,
        errorMessage: error.toString(),
      );
    } finally {
      if (_running.remove(job)) {
        final result = job.task.copyWith(
          status: job.task.isFinished
              ? job.task.status
              : PreloadTaskStatus.canceled,
          completedAt: DateTime.now(),
        );
        _taskUpdates.add(result);
        if (result.status != PreloadTaskStatus.canceled) {
          _history.add(result);
          if (_history.length > 100) _history.removeAt(0);
        }
        job.finished.complete();
        _statisticsUpdates.add(statistics);
        _drain();
      }
    }
  }

  Future<void> _loadChapter(
    _ChapterJob job,
    Book book,
    BookChapter chapter,
    String? nextUrl,
    void Function(BookChapter)? onCached,
  ) async {
    final token = job.window.cancel;
    final cached = await _cache.isOnlineChapterCached(book, chapter);
    if (token.isCancelled) return;
    if (cached) {
      onCached?.call(chapter);
      return;
    }
    // ChapterCacheService already retries failed downloads and validates writes.
    final body = await _cache.getChapterContent(
      book,
      chapter,
      nextChapterUrl: nextUrl,
      cancelToken: token,
    );
    if (token.isCancelled) return;
    if (body == null) throw StateError('章节正文不可用');
    onCached?.call(chapter);
    final images = _config.preloadImages
        ? _uniqueImages(MangaImageParser.parse(body))
        : const <MangaImageRequest>[];
    var saved = 0;
    if (images.isNotEmpty) {
      final source = await _sources.getBookSourceByUrl(book.origin);
      // Decoded images use the reader's own request and decoding pipeline.
      if (source?.ruleContent?.imageDecode?.trim().isNotEmpty != true) {
        saved = await _saveImages(images, token: token);
      }
    }
    if (token.isCancelled) return;
    job.task = job.task.copyWith(
      status: PreloadTaskStatus.completed,
      progress: 1,
      contentSize: utf8.encode(body).length,
      imageCount: images.length,
      downloadedImages: saved,
    );
  }

  List<MangaImageRequest> _uniqueImages(Iterable<MangaImageRequest> requests) {
    final seen = <String>{};
    return requests
        .where((request) {
          final uri = Uri.tryParse(request.imageUrl);
          return uri != null &&
              (uri.scheme == 'http' || uri.scheme == 'https') &&
              uri.host.isNotEmpty &&
              seen.add(request.imageUrl);
        })
        .take(_config.imageCount.clamp(0, 50))
        .toList();
  }

  static const _imageTransferTimeout = Duration(seconds: 15);
  static const _maxImageBytes = 16 * 1024 * 1024;
  static const _maxImagePixels = 16 * 1024 * 1024;

  static Future<bool> _canDecodeImage(Uint8List bytes) async {
    // Use the reader's codecs regardless of MIME type. Inspect dimensions
    // before allocating a decoded frame.
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    try {
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      try {
        if (descriptor.width * descriptor.height > _maxImagePixels) {
          return false;
        }
        final codec = await descriptor.instantiateCodec(
          targetWidth: 1,
          targetHeight: 1,
        );
        try {
          final frame = await codec.getNextFrame();
          frame.image.dispose();
          return true;
        } finally {
          codec.dispose();
        }
      } finally {
        descriptor.dispose();
      }
    } finally {
      buffer.dispose();
    }
  }

  Future<({Uint8List bytes, HttpHeaders headers})?> _fetchImage(
    MangaImageRequest image,
    CancelToken? token,
  ) async {
    // A private connection can be force-closed even before headers arrive
    // without affecting the reader's shared downloads.
    final client = HttpClient();
    (_imageClients[token] ??= <HttpClient>{}).add(client);
    void abort() {
      final clients = _imageClients[token];
      if (clients != null && clients.remove(client)) {
        if (clients.isEmpty) _imageClients.remove(token);
        client.close(force: true);
      }
    }

    try {
      return await _readImageResponse(
        client,
        image,
        abort,
      ).timeout(_imageTransferTimeout, onTimeout: () => null);
    } finally {
      abort();
    }
  }

  static Future<({Uint8List bytes, HttpHeaders headers})?> _readImageResponse(
    HttpClient client,
    MangaImageRequest image,
    void Function() abort,
  ) async {
    final request = await client.getUrl(Uri.parse(image.imageUrl));
    image.httpHeaders?.forEach(request.headers.set);
    final response = await request.close();
    if ((response.statusCode != HttpStatus.ok &&
            response.statusCode != HttpStatus.accepted) ||
        response.contentLength > _maxImageBytes) {
      return null;
    }

    final bytes = BytesBuilder(copy: false);
    await for (final chunk in response) {
      // Check delivered bytes as well: the response can be chunked or
      // automatically decompressed by HttpClient.
      if (chunk.length > _maxImageBytes - bytes.length) {
        abort();
        return null;
      }
      bytes.add(chunk);
    }
    return bytes.isEmpty
        ? null
        : (bytes: bytes.takeBytes(), headers: response.headers);
  }

  Future<bool> _writeImage(
    MangaImageRequest image,
    CancelToken? token,
    bool Function() canceled,
  ) async {
    final manager = CachedNetworkImageProvider.defaultCacheManager;
    Future<bool> hasFreshFile() async {
      final info = await manager.getFileFromCache(image.imageUrl);
      return info != null &&
          info.validTill.isAfter(DateTime.now()) &&
          await info.file.length() > 0;
    }

    // The settings page reports cached images, including valid cache hits.
    if (await hasFreshFile()) return true;
    if (canceled()) return false;
    final fetched = await _fetchImage(image, token);
    if (fetched == null || canceled()) return false;
    final cacheControl = fetched.headers[HttpHeaders.cacheControlHeader];
    var maxAge = const Duration(days: 7);
    for (final directive in cacheControl ?? const <String>[]) {
      for (final setting in directive.toLowerCase().split(',')) {
        final value = setting.trim();
        if (value == 'no-store') return false;
        if (value == 'no-cache') {
          maxAge = Duration.zero;
        } else if (value.startsWith('max-age=') && maxAge != Duration.zero) {
          final seconds = int.tryParse(value.substring('max-age='.length));
          if (seconds != null && seconds >= 0) {
            maxAge = Duration(seconds: seconds);
          }
        }
      }
    }
    if (!await _canDecodeImage(fetched.bytes) || canceled()) return false;
    // Leave a file published by the reader during download or decode alone.
    if (await hasFreshFile()) return true;
    if (canceled()) return false;
    await manager.putFile(
      image.imageUrl,
      fetched.bytes,
      eTag: fetched.headers.value(HttpHeaders.etagHeader),
      maxAge: maxAge,
    );
    return true;
  }

  Future<void> preloadImages(List<String> imageUrls) async {
    await initialize();
    if (!_config.preloadImages || imageUrls.isEmpty || !await _allowed()) {
      return;
    }
    await _saveImages(
      _uniqueImages(
        imageUrls.map((url) => MangaImageRequest(rawSrc: url, imageUrl: url)),
      ),
    );
  }

  Future<int> _saveImages(
    List<MangaImageRequest> images, {
    CancelToken? token,
  }) async {
    final revision = _revision;
    bool canceled() =>
        _disposed || token?.isCancelled == true || revision != _revision;
    var saved = 0;
    for (final image in images) {
      if (canceled() || !await _allowed() || canceled()) break;
      try {
        if (await _writeImage(image, token, canceled)) saved++;
      } catch (_) {
        // A broken image does not invalidate the saved chapter.
      }
    }
    return saved;
  }

  void cancelReader(Object owner) {
    final window = _windows.remove(owner);
    if (window == null) return;
    window.idle?.cancel();
    window.onIdle = null;
    window.cancel.cancel('Preload window changed');
    for (final job in [..._pending, ..._running]) {
      if (job.window != window) continue;
      _pending.remove(job);
      _running.remove(job);
      job.finished.complete();
      _taskUpdates.add(
        job.task.copyWith(
          status: PreloadTaskStatus.canceled,
          completedAt: DateTime.now(),
        ),
      );
    }
    _closeImageClients(window.cancel);
    _statisticsUpdates.add(statistics);
    if (_pending.isEmpty) _stopConditionRetry();
    _drain();
  }

  void _stopConditionRetry() {
    _conditionRetry?.cancel();
    _conditionRetry = null;
  }

  void _closeImageClients(CancelToken? token) {
    // Closing a socket can synchronously resume the transfer's finally block.
    final clients = _imageClients.remove(token);
    if (clients == null) return;
    for (final client in clients) {
      client.close(force: true);
    }
  }

  void _cancelAll() {
    _stopConditionRetry();
    for (final owner in _windows.keys.toList()) {
      cancelReader(owner);
    }
    _closeImageClients(null);
  }

  void cancelBookTasks(String bookUrl) {
    for (final entry in _windows.entries.toList()) {
      if (entry.value.bookUrl == bookUrl) cancelReader(entry.key);
    }
  }

  PreloadStatistics get statistics {
    var bytes = 0, images = 0, saved = 0, duration = 0, completed = 0;
    for (final task in _history) {
      if (task.status == PreloadTaskStatus.completed) completed++;
      bytes += task.contentSize;
      images += task.imageCount;
      saved += task.downloadedImages;
      duration += task.durationMs ?? 0;
    }
    final running = _running
        .where((job) => !job.window.cancel.isCancelled)
        .length;
    return PreloadStatistics(
      totalTasks: _history.length + _pending.length + running,
      completedTasks: completed,
      failedTasks: _history.length - completed,
      pendingTasks: _pending.length,
      inProgressTasks: running,
      totalBytes: bytes,
      downloadedBytes: bytes,
      totalImages: images,
      downloadedImages: saved,
      averageDurationMs: _history.isEmpty ? 0 : duration ~/ _history.length,
    );
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _revision++;
    _cancelAll();
    _taskUpdates.close();
    _statisticsUpdates.close();
  }
}
