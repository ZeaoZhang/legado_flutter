import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:just_audio/just_audio.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/services/javascript/rule_hook_executor.dart';
import 'package:legado_ios/services/network/source_auth_header_resolver.dart';
import 'package:legado_ios/utils/url_option_parser.dart';
import 'package:uuid/uuid.dart';

/// Only the path, query or request body may contain speech text.
Uri? speechEndpoint(String url) {
  final uri = Uri.tryParse(UrlOptionParser.parseUrlWithHeaders(url).url);
  if (uri == null ||
      !{'http', 'https'}.contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.host.contains('%') ||
      uri.userInfo.isNotEmpty ||
      uri.port < 1 ||
      uri.port > 65535) {
    return null;
  }
  return uri;
}

/// Use the existing login form and credential store, keeping separate login
/// headers for different voices offered by the same server.
extension SpeechLogin on HttpTTS {
  bool get canPlay => enabled && speechEndpoint(url) != null;

  BookSource? get loginSource {
    final uri = speechEndpoint(url);
    if (uri == null) return null;
    return BookSource(
      bookSourceUrl: '${uri.origin}/#httpTts-$id',
      bookSourceName: name,
      loginUrl: loginUrl,
      loginUi: loginUi,
      header: header,
      jsLib: jsLib,
      enabledCookieJar: enabledCookieJar,
      loginCheckJs: loginCheckJs,
    );
  }
}

typedef _Synthesis = ({_SpeechAudio? audio, Object? error});

/// Retain each paragraph's chunks for native range probes and retries without
/// issuing another synthesis request, which may be a POST.
class _SpeechAudio {
  _SpeechAudio(
    this.contentType,
    this.length,
    Stream<Uint8List> stream,
    CancelToken token,
  ) : _token = token {
    unawaited(_receive(stream));
  }

  final String contentType;
  final int? length;
  late final path =
      '/${const Uuid().v4()}.${switch (contentType) {
        'audio/wav' || 'audio/x-wav' || 'audio/wave' => 'wav',
        'audio/mp4' || 'audio/x-m4a' || 'audio/m4a' => 'm4a',
        'audio/aac' || 'audio/aacp' => 'aac',
        'audio/ogg' || 'application/ogg' => 'ogg',
        'audio/opus' => 'opus',
        'audio/flac' => 'flac',
        _ => 'mp3',
      }}';
  CancelToken? _token;
  final _chunks = <Uint8List>[];
  final _ready = Completer<void>();
  final _terminated = Completer<Object?>();
  Completer<void>? _changed;
  Object? _error;
  var _done = false;
  var _closed = false;

  Future<void> _receive(Stream<Uint8List> stream) async {
    try {
      await for (final chunk in stream) {
        if (_closed) return;
        if (chunk.isEmpty) continue;
        _chunks.add(chunk);
        if (!_ready.isCompleted) _ready.complete();
        _notifyReaders();
      }
      if (_chunks.isEmpty) throw StateError('朗读服务未返回音频');
    } catch (error) {
      if (!_closed) {
        _error = _speechError(error);
        _terminated.complete(_error);
      }
    } finally {
      _done = true;
      if (!_ready.isCompleted) _ready.complete();
      _notifyReaders();
    }
  }

  void _notifyReaders() {
    _changed?.complete();
    _changed = null;
  }

  Future<void> ready() async {
    await _ready.future;
    if (_error case final error?) throw error;
  }

  Future<void> get terminated async {
    if (await _terminated.future case final error?) throw error;
  }

  CancelToken close() {
    final token = _token!;
    _token = null;
    _closed = true;
    _chunks.clear();
    if (!_terminated.isCompleted) _terminated.complete(null);
    _notifyReaders();
    return token;
  }

  Stream<List<int>> read(int start, int? end) async* {
    var position = 0;
    var index = 0;
    while (!_closed && (end == null || position < end)) {
      if (index == _chunks.length) {
        if (_done) return;
        await (_changed ??= Completer<void>()).future;
        continue;
      }
      final chunk = _chunks[index++];
      final next = position + chunk.length;
      if (next > start) {
        final from = start > position ? start - position : 0;
        final to = end != null && end < next ? end - position : chunk.length;
        yield from == 0 && to == chunk.length
            ? chunk
            : Uint8List.sublistView(chunk, from, to);
      }
      position = next;
    }
  }
}

Object _speechError(Object error) => switch (error) {
  DioException() => StateError('网络朗读请求失败（${error.type.name}）'),
  StateError() => error,
  _ => StateError('无法获取朗读音频，请检查服务配置'),
};

/// One cancelable session per playback, with ordered speculative synthesis.
class HttpSpeechSession {
  HttpSpeechSession(this.voice);

  final HttpTTS voice;
  final _pending = <int, Future<_Synthesis>>{};
  final _requests = <CancelToken>{};
  _SpeechAudio? _playing;
  var _closed = false;
  HttpServer? _relay;
  static final _byteRange = RegExp(r'^bytes=(\d+)-(\d*)$|^bytes=-(\d+)$');
  final _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 45),
      sendTimeout: const Duration(seconds: 15),
      responseType: ResponseType.stream,
      followRedirects: false,
      validateStatus: (status) => status != null,
    ),
  );

  Future<void> playParagraph(
    List<String> paragraphs,
    int index,
    Future<void> Function(AudioSource source) play,
  ) async {
    if (!voice.enabled) throw StateError('当前网络朗读服务已停用');
    if (_closed) return;
    final count = voice.concurrentRateValue.clamp(1, 8);
    for (var i = index; i < paragraphs.length && i < index + count; i++) {
      _pending.putIfAbsent(i, () => _load(paragraphs[i]));
    }
    final result = await _pending.remove(index)!;
    if (_closed) return;
    if (result.error case final error?) throw error;
    final audio = _playing = result.audio!;
    try {
      // Serve only the selected paragraph. Unlike just_audio's stream proxy,
      // this endpoint can answer AVPlayer's HEAD and abort partial responses.
      final relay =
          _relay ?? await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      if (_closed) {
        await relay.close(force: true);
        return;
      }
      if (_relay == null) {
        _relay = relay;
        relay.listen(_serveAudio);
      }
      final uri = Uri.http(
        '${relay.address.address}:${relay.port}',
        audio.path,
      );
      await Future.any([play(ProgressiveAudioSource(uri)), audio.terminated]);
    } finally {
      if (identical(_playing, audio)) {
        _playing = null;
        _release(audio.close());
      }
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    unawaited(_relay?.close(force: true));
    _relay = null;
    _playing?.close();
    _playing = null;
    _pending.clear();
    for (final token in _requests) {
      token.cancel('朗读已停止');
    }
    _requests.clear();
    _dio.close(force: true);
  }

  Future<void> _serveAudio(HttpRequest request) async {
    final response = request.response;
    // Both socket errors and content-length mismatches on cancellation can
    // complete `done` with an error, independently of addStream/close.
    unawaited(response.done.then<void>((_) {}, onError: (Object _) {}));
    try {
      final audio = _playing;
      if (audio == null || request.uri.path != audio.path) {
        response.statusCode = HttpStatus.notFound;
      } else if (request.method != 'GET' && request.method != 'HEAD') {
        response
          ..statusCode = HttpStatus.methodNotAllowed
          ..headers.set(HttpHeaders.allowHeader, 'GET, HEAD');
      } else {
        response
          ..bufferOutput = false
          ..headers.set(HttpHeaders.contentTypeHeader, audio.contentType);
        var start = 0;
        var end = audio.length;
        if (end != null) {
          final length = end;
          response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
          final range = _byteRange.firstMatch(
            request.headers[HttpHeaders.rangeHeader]?.firstOrNull ?? '',
          );
          if (request.method == 'GET' && range != null) {
            if (range[3] case final suffix?) {
              final count = int.tryParse(suffix) ?? length;
              start = count >= length ? 0 : length - count;
            } else {
              start = int.tryParse(range[1]!) ?? length;
              final last = int.tryParse(range[2]!);
              if (last != null && last < length - 1) end = last + 1;
            }
            if (start >= end) {
              response
                ..statusCode = HttpStatus.requestedRangeNotSatisfiable
                ..headers.set(
                  HttpHeaders.contentRangeHeader,
                  'bytes */$length',
                );
              await response.close();
              return;
            }
            response
              ..statusCode = HttpStatus.partialContent
              ..headers.set(
                HttpHeaders.contentRangeHeader,
                'bytes $start-${end - 1}/$length',
              );
          }
          response.contentLength = end - start;
        }
        if (request.method == 'GET') {
          await response.addStream(audio.read(start, end));
        }
      }
      await response.close();
    } on IOException {
      // The player can abandon a probe or close its connection while stopping.
    }
  }

  void _release(CancelToken token) {
    if (_requests.remove(token)) token.cancel();
  }

  // Resolve speculative failures as values until that paragraph is requested.
  Future<_Synthesis> _load(String text) async {
    try {
      return (audio: await _fetch(text), error: null);
    } catch (error) {
      return (audio: null, error: _speechError(error));
    }
  }

  static final _placeholder = RegExp(r'\{\{content\}\}|\{text\}');

  Object? _replace(Object? value, String text) => switch (value) {
    String s => s.replaceAll(_placeholder, text),
    Map map => map.map(
      (key, item) => MapEntry(key.toString(), _replace(item, text)),
    ),
    List list => list.map((item) => _replace(item, text)).toList(),
    _ => value,
  };

  Future<_SpeechAudio> _fetch(String text) async {
    final parsed = UrlOptionParser.parseUrlWithHeaders(voice.url);
    final source = voice.loginSource;
    if (source == null) throw StateError('朗读服务地址无效');
    final uri = Uri.parse(
      parsed.url.replaceAll(_placeholder, Uri.encodeComponent(text)),
    );
    final headers = <String, String>{...?voice.headerMap, ...?parsed.headers};
    if (voice.hasLoginConfig) {
      final merged = await SourceAuthHeaderResolver.mergeWithLoginHeader(
        sourceUrl: source.bookSourceUrl,
        baseHeaders: headers,
      );
      headers
        ..clear()
        ..addAll(merged);
    }
    final typeHeader = headers.keys
        .where((key) => key.toLowerCase() == 'content-type')
        .lastOrNull;
    final type = typeHeader == null
        ? voice.contentType?.trim() ?? ''
        : headers[typeHeader]!.trim();
    final mime = type.split(';').first.trim().toLowerCase();
    final body = parsed.options['body'];
    final post =
        body != null ||
        (!_placeholder.hasMatch(parsed.url) &&
            {
              'application/json',
              'application/x-www-form-urlencoded',
              'text/plain',
            }.contains(mime));
    var method =
        parsed.options['method']?.toString().toUpperCase() ??
        (post ? 'POST' : 'GET');
    if (method != 'GET' && method != 'POST') {
      throw StateError('网络朗读仅支持 GET 或 POST');
    }
    Object? data;
    if (method == 'POST') {
      final format = mime.isEmpty || mime.startsWith('audio/')
          ? (body is String
                ? 'application/x-www-form-urlencoded'
                : 'application/json')
          : type;
      final requestMime = format.split(';').first.trim().toLowerCase();
      headers.removeWhere((key, _) => key.toLowerCase() == 'content-type');
      headers['Content-Type'] = format;
      if (body is String && requestMime.contains('json')) {
        data = _replace(jsonDecode(body), text);
      } else if (body is String &&
          requestMime == 'application/x-www-form-urlencoded') {
        data = _replace(body, Uri.encodeQueryComponent(text));
      } else {
        data = _replace(
          body ?? (requestMime == 'text/plain' ? '{text}' : {'text': '{text}'}),
          text,
        );
      }
    }
    if (mime.startsWith('audio/')) headers.putIfAbsent('Accept', () => type);

    final jar = voice.enabledCookieJar ? CookieManager() : null;
    await jar?.initialize();
    var target = uri;
    for (var hop = 0; hop <= 5; hop++) {
      final sameOrigin = target.origin == uri.origin;
      final outgoing = <String, String>{if (sameOrigin) ...headers};
      if (jar != null) {
        final explicit = outgoing.keys
            .where((key) => key.toLowerCase() == 'cookie')
            .firstOrNull;
        final cookies = jar.mergeRequestCookies(
          jar.getCookie(target.toString()),
          explicit == null ? null : outgoing.remove(explicit),
        );
        if (cookies != null && cookies.isNotEmpty) outgoing['Cookie'] = cookies;
      }
      if (_closed) throw StateError('朗读已停止');
      final token = CancelToken();
      _requests.add(token);
      _SpeechAudio? audio;
      try {
        final response = await _dio.requestUri<ResponseBody>(
          target,
          data: data,
          options: Options(method: method, headers: outgoing),
          cancelToken: token,
        );
        await jar?.saveCookiesFromHeaders(
          response.headers.map,
          target.toString(),
        );
        final status = response.statusCode ?? 0;
        final location = response.headers.value('location');
        if (status >= 300 && status < 400 && location != null) {
          final destination = target.resolve(location);
          if (!{'https', 'http'}.contains(destination.scheme) ||
              destination.userInfo.isNotEmpty ||
              destination.host.isEmpty ||
              (target.scheme == 'https' && destination.scheme != 'https') ||
              (method == 'POST' &&
                  (status == 307 || status == 308) &&
                  destination.origin != uri.origin)) {
            throw StateError('朗读服务的重定向地址无效');
          }
          if (status != 307 && status != 308) {
            method = 'GET';
            data = null;
          }
          target = destination;
          continue;
        }
        if (status == 401 || status == 403) {
          throw StateError('请检查朗读服务的登录状态');
        }
        if (status < 200 || status >= 300) {
          throw StateError('网络朗读返回 HTTP $status');
        }
        audio = await _validateAudio(response, token, source, uri.origin, mime);
        return audio;
      } finally {
        if (audio == null) _release(token);
      }
    }
    throw StateError('朗读服务重定向次数过多');
  }

  Future<String> _readLoginResponse(ResponseBody body, CancelToken token) async {
    const maxBytes = 256 * 1024;
    const deadline = Duration(seconds: 5);
    final bytes = BytesBuilder(copy: false);
    final done = Completer<void>();

    void abort(String reason) {
      if (done.isCompleted) return;
      done.completeError(StateError(reason));
      token.cancel(reason);
    }

    // Dio's receive timeout is per chunk. This deadline covers the whole body.
    final timer = Timer(deadline, () => abort('朗读服务登录检测响应超时'));
    final subscription = body.stream.listen(
      (chunk) {
        if (done.isCompleted) return;
        if (chunk.length > maxBytes - bytes.length) {
          abort('朗读服务登录检测响应过大');
        } else {
          bytes.add(chunk);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!done.isCompleted) done.completeError(error, stackTrace);
      },
      onDone: () {
        if (!done.isCompleted) done.complete();
      },
    );
    try {
      await done.future;
      return utf8.decode(bytes.takeBytes(), allowMalformed: true);
    } finally {
      timer.cancel();
      await subscription.cancel();
    }
  }

  Future<_SpeechAudio> _validateAudio(
    Response<ResponseBody> response,
    CancelToken token,
    BookSource source,
    String origin,
    String requestedMime,
  ) async {
    final body = response.data;
    if (body == null) throw StateError('朗读服务未返回音频');
    final contentType =
        response.headers
            .value('content-type')
            ?.split(';')
            .first
            .trim()
            .toLowerCase() ??
        '';
    final textual =
        contentType.startsWith('text/') || contentType.contains('json');
    if (voice.loginCheckJs?.trim().isNotEmpty == true) {
      var result = 'true';
      if (textual) result = await _readLoginResponse(body, token);
      final valid = await RuleHookExecutor().executeLoginCheck(
        source: source,
        responseBody: result,
        baseUrl: origin,
      );
      if (!valid) throw StateError('朗读服务登录检测失败，请重新登录');
    }
    if (textual) throw StateError('朗读服务返回了文本，请检查地址或登录状态');
    final audioType = switch (contentType) {
      'application/ogg' => 'audio/ogg',
      'application/octet-stream' ||
      'binary/octet-stream' ||
      '' => requestedMime.startsWith('audio/') ? requestedMime : 'audio/mpeg',
      _ when contentType.startsWith('audio/') => contentType,
      _ => throw StateError('朗读服务未返回音频'),
    };
    final encoding = response.headers.value('content-encoding')?.toLowerCase();
    final length = body.contentLength;
    final audio = _SpeechAudio(
      audioType,
      length > 0 && (encoding == null || encoding == 'identity')
          ? length
          : null,
      body.stream,
      token,
    );
    try {
      await audio.ready();
      return audio;
    } catch (_) {
      audio.close();
      rethrow;
    }
  }
}
