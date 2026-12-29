import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:legado_ios/apis/network/cookie_manager.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/providers/tts_config_provider.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../../test_utils/test_environment.dart';

class _Loopback extends HttpOverrides {}

Future<Socket> _openChunked(
  HttpRequest request,
  String contentType,
  Completer<void> disconnected,
) async {
  // Watch the socket itself: HttpResponse.done need not settle if an exposed
  // response is never closed and the peer disconnects while it is idle.
  final socket = await request.response.detachSocket(writeHeaders: false);
  addTearDown(socket.destroy);
  void disconnect() {
    if (!disconnected.isCompleted) disconnected.complete();
  }

  socket.listen(
    (_) {},
    onDone: disconnect,
    onError: (Object _) => disconnect(),
  );
  unawaited(
    socket.done.then<void>((_) {}, onError: (Object _) => disconnect()),
  );
  socket.write(
    'HTTP/1.1 200 OK\r\n'
    'Content-Type: $contentType\r\n'
    'Transfer-Encoding: chunked\r\n'
    'Connection: close\r\n\r\n',
  );
  return socket;
}

Future<void> _sendChunk(Socket socket, List<int> bytes) async {
  socket.write('${bytes.length.toRadixString(16)}\r\n');
  socket.add(bytes);
  socket.write('\r\n');
  await socket.flush();
}

class _Player extends Fake implements AudioPlayer {
  final played = <List<int>>[];
  final _errors = StreamController<PlayerException>.broadcast();
  final _states = StreamController<PlayerState>.broadcast();
  var onAudioChunk = (List<int> _) {};
  var onPlaybackEnded = () {};
  void Function() onStop = () {};
  var holdCompletion = false;
  var settlePlayOnStop = true;
  var _playing = false;
  var _processingState = ProcessingState.idle;
  Completer<void>? nativePlay;
  HttpClient? _client;
  var stopCount = 0;

  void emitDecoderError() =>
      _errors.add(PlayerException(1, 'native decoder error', 0));

  void finishPlayback() {
    _emitState(ProcessingState.completed);
    final operation = nativePlay;
    if (operation != null && !operation.isCompleted) operation.complete();
  }

  void _emitState(ProcessingState state) {
    _processingState = state;
    _states.add(PlayerState(_playing, state));
  }

  @override
  Stream<PlayerException> get errorStream => _errors.stream;
  @override
  Stream<PlayerState> get playerStateStream => _states.stream;
  @override
  bool get playing => _playing;
  Future<void> Function(HttpClient, Uri)? probe;
  String? playbackRange;
  late Uri _source;
  double? receivedVolume;
  double? rate;

  @override
  Future<Duration?> setAudioSource(
    AudioSource audioSource, {
    bool preload = true,
    int? initialIndex,
    Duration? initialPosition,
  }) async {
    _source = (audioSource as UriAudioSource).uri;
    _emitState(ProcessingState.loading);
    final inspect = probe;
    if (inspect != null) {
      final client = HttpClient();
      try {
        await inspect(client, _source);
      } finally {
        client.close(force: true);
      }
    }
    _emitState(ProcessingState.ready);
    if (playing) unawaited(_readAudio(_source, nativePlay!));
    return null;
  }

  @override
  ProcessingState get processingState => _processingState;
  @override
  Future<void> setVolume(double volume) async => receivedVolume = volume;
  @override
  Future<void> setSpeed(double speed) async => rate = speed;
  @override
  Future<void> setPitch(double pitch) async {}
  @override
  Future<void> play() {
    if (playing) return Future.value();
    _playing = true;
    _emitState(ProcessingState.ready);
    final operation = nativePlay = Completer<void>();
    unawaited(_readAudio(_source, operation));
    return operation.future;
  }

  Future<void> _readAudio(Uri source, Completer<void> operation) async {
    final client = _client = HttpClient();
    try {
      final request = await client.getUrl(source);
      if (playbackRange case final range?) {
        request.headers.set(HttpHeaders.rangeHeader, range);
      }
      final response = await request.close();
      expect(response.statusCode, HttpStatus.ok);
      final audio = <int>[];
      await for (final chunk in response) {
        onAudioChunk(chunk);
        audio.addAll(chunk);
      }
      if (identical(nativePlay, operation) && !operation.isCompleted) {
        played.add(audio);
        if (!holdCompletion) finishPlayback();
      }
    } on IOException {
      // Stopping closes the relay before the player finishes reading.
    } catch (error, stackTrace) {
      if (!operation.isCompleted) operation.completeError(error, stackTrace);
    } finally {
      if (identical(_client, client)) _client = null;
      client.close(force: true);
      onPlaybackEnded();
    }
  }

  @override
  Future<void> pause() async {
    _playing = false;
    _emitState(_processingState);
  }

  @override
  Future<void> stop() async {
    stopCount++;
    _playing = false;
    _emitState(ProcessingState.idle);
    onStop();
    final operation = nativePlay;
    nativePlay = null;
    if (settlePlayOnStop && operation != null && !operation.isCompleted) {
      operation.complete();
    }
    _client?.close(force: true);
  }

  @override
  Future<void> dispose() async {
    await _states.close();
    await _errors.close();
  }
}

void main() {
  final db = DatabaseService.instance;
  late HttpServer endpoint;
  late String base;
  late _Player player;
  late TTSService service;

  setUp(() async {
    final env = await TestEnvironment.setup();
    addTearDown(env.tearDown);
    final database = await openDatabase(
      inMemoryDatabasePath,
      singleInstance: false,
    );
    await db.recreateSchemaForTest(database);
    await db.setTestDatabase(database);
    addTearDown(() async {
      await CookieManager.resetInstance();
      db.clearTestDatabase();
      await database.close();
    });
    endpoint = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => endpoint.close(force: true));
    base = 'http://127.0.0.1:${endpoint.port}';
    player = _Player();
    service = TTSService(audioPlayer: player);
    addTearDown(service.dispose);
  });

  Future<void> run(List<String> text) async {
    await HttpOverrides.runWithHttpOverrides(() async {
      await service.setContent(text);
      await service.play();
      for (int i = 0; i < 200 && service.isPlaying; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(service.isPlaying, false);
    }, _Loopback());
  }

  test('设置中的网络朗读引擎向本机服务发送请求头、JSON 和 Cookie，按原顺序播放', () async {
    final requests = <(String, String?, String?, String)>[];
    player.probe = (client, source) async {
      final head = await (await client.headUrl(source)).close();
      expect(head.statusCode, HttpStatus.ok);
      expect(head.contentLength, 4);
      expect(head.headers.value(HttpHeaders.acceptRangesHeader), 'bytes');
      await head.drain<void>();
      final request = await client.getUrl(source);
      request.headers.set(HttpHeaders.rangeHeader, 'bytes=0-1');
      final range = await request.close();
      expect(range.statusCode, HttpStatus.partialContent);
      expect(
        range.headers.value(HttpHeaders.contentRangeHeader),
        'bytes 0-1/4',
      );
      expect(range.contentLength, 2);
      expect(await range.expand((bytes) => bytes).toList(), [73, 68]);
    };
    endpoint.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      requests.add((
        request.method,
        request.headers.value('x-voice'),
        request.headers.value('cookie'),
        body['text'] as String,
      ));
      request.response.headers
        ..set('content-type', 'audio/mpeg')
        ..set('set-cookie', 'session=one; Path=/')
        ..contentLength = 4;
      request.response.add([73, 68, 51, requests.length]);
      await request.response.close();
    });
    final tts = HttpTTS.create(
      name: '本机',
      url: '$base/tts',
      header: '{"X-Voice":"test"}',
      contentType: 'application/json',
      enabledCookieJar: true,
      concurrentRate: '1',
    );
    await db.insertHttpTTS(tts);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('tts_engine', TTSEngine.http.index);
    await prefs.setInt('tts_selected_http_tts', tts.id);
    await prefs.setDouble('tts_volume', .55);
    await prefs.setDouble('tts_speech_rate', 1.3);
    final config = TTSConfigProvider(databaseService: db, ttsService: service);
    addTearDown(config.dispose);
    await config.loadPlaybackSettings();
    await run(['他说"你好"。', '第二段']);
    expect(service.playbackError, isNull);
    expect(requests, [
      ('POST', 'test', null, '他说"你好"。'),
      ('POST', 'test', 'session=one', '第二段'),
    ]);
    expect(player.played, [
      [73, 68, 51, 1],
      [73, 68, 51, 2],
    ]);
    expect(player.rate, 1.3);
    expect(player.receivedVolume, .55);
  });

  test('网址替换会编码正文，关闭 Cookie 后不会发送已保存的 Cookie', () async {
    final requests = <(String, String?, String?, String?)>[];
    await CookieManager().initialize();
    await CookieManager().replaceCookie('$base/tts', 'session=old');
    endpoint.listen((request) async {
      requests.add((
        request.method,
        request.headers.value('x-voice'),
        request.headers.value('cookie'),
        request.uri.queryParameters['text'],
      ));
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.add([73, 68, 51, 0]);
      await request.response.close();
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(
        name: '本机',
        url: '$base/tts?text={text}',
        header: 'X-Voice: local',
      ),
    );
    await run(['书 & 章？']);
    expect(requests, [('GET', 'local', null, '书 & 章？')]);
    expect(player.played, hasLength(1));
  });

  test('表单和纯文本请求保留中文、引号和分隔符，使用各自的媒体类型', () async {
    final requests = <(String, String, String)>[];
    endpoint.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final mime = request.headers.contentType!.mimeType;
      requests.add((
        request.method,
        mime,
        mime == 'text/plain' ? body : Uri.splitQueryString(body)['text'] ?? '',
      ));
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.add([73, 68, 51, 0]);
      await request.response.close();
    });
    const text = '第四章 "甲 & 乙"？+%';
    for (final contentType in [
      'text/plain; charset=utf-8',
      'application/x-www-form-urlencoded',
    ]) {
      await service.setEngine(
        TTSEngine.http,
        httpTts: HttpTTS.create(
          name: '本机',
          url: '$base/tts',
          contentType: contentType,
        ),
      );
      await run([text]);
      expect(service.playbackError, isNull);
    }
    expect(requests, [
      ('POST', 'text/plain', text),
      ('POST', 'application/x-www-form-urlencoded', text),
    ]);
  });

  for (final (knownLength, stopEarly) in [
    (false, false),
    (false, true),
    (true, true),
  ]) {
    test(
      stopEarly
          ? '停止会关闭仍在接收的播放流（有长度：$knownLength）'
          : '无长度的音频在响应结束前开始播放，并能接着播放下一段',
      () async {
        const deadline = Duration(seconds: 2);
        final firstChunk = Completer<List<int>>();
        final release = Completer<void>();
        final playbackEnded = Completer<void>();
        final requests = <String>[];
        addTearDown(() {
          if (!release.isCompleted) release.complete();
        });
        player.onPlaybackEnded = () {
          if (stopEarly || player.played.length == 2) playbackEnded.complete();
        };
        if (!knownLength) player.playbackRange = 'bytes=0-1';
        endpoint.listen((request) async {
          final text = request.uri.queryParameters['text']!;
          requests.add(text);
          final response = request.response
            ..bufferOutput = false
            ..headers.set('content-type', 'audio/mpeg');
          if (text == 'a') {
            if (knownLength) response.contentLength = 8;
            response.add([73, 68, 51, 1]);
            await response.flush();
            await release.future;
          }
          try {
            response.add([73, 68, 51, text.codeUnits.single]);
            await response.close();
          } on IOException {
            if (!stopEarly) rethrow;
          }
        });
        final prefix = <int>[];
        player.onAudioChunk = (bytes) {
          if (!firstChunk.isCompleted) {
            prefix.addAll(bytes);
            if (prefix.length >= 4) firstChunk.complete(prefix);
          }
        };
        await service.setEngine(
          TTSEngine.http,
          httpTts: HttpTTS.create(name: '本机', url: '$base/tts?text={text}'),
        );
        await HttpOverrides.runWithHttpOverrides(() async {
          await service.setContent(['a', 'b']);
          await service.play();
          expect(await firstChunk.future.timeout(deadline), [73, 68, 51, 1]);
          expect(requests, ['a']);
          expect(player.played, isEmpty);
          if (stopEarly) {
            await service.stop().timeout(deadline);
            await playbackEnded.future.timeout(deadline);
            expect(requests, ['a']);
            final client = HttpClient();
            try {
              await expectLater(
                client.getUrl(player._source),
                throwsA(isA<SocketException>()),
              );
            } finally {
              client.close(force: true);
            }
          } else {
            release.complete();
            await playbackEnded.future.timeout(deadline);
            expect(player.played, [
              [73, 68, 51, 1, 73, 68, 51, 97],
              [73, 68, 51, 98],
            ]);
          }
        }, _Loopback());
        expect(service.playbackError, isNull);
      },
    );
  }

  test('第二段的原生播放完成前保留中继', () async {
    const deadline = Duration(seconds: 2);
    final firstRead = Completer<void>();
    final secondRead = Completer<void>();
    player.holdCompletion = true;
    player.onPlaybackEnded = () {
      if (player.played.length == 1) firstRead.complete();
      if (player.played.length == 2) secondRead.complete();
    };
    endpoint.listen((request) async {
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.write(request.uri.queryParameters['text']!);
      await request.response.close();
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(name: '本机', url: '$base/tts?text={text}'),
    );
    final queue = run(['a', 'b']);
    await firstRead.future.timeout(deadline);
    expect(service.currentParagraph, 0);
    player.finishPlayback();
    await secondRead.future.timeout(deadline);
    player.nativePlay!.complete();
    await Future<void>.delayed(Duration.zero);
    expect(service.isPlaying, isTrue);
    expect(service.currentParagraph, 1);
    await HttpOverrides.runWithHttpOverrides(() async {
      final client = HttpClient();
      try {
        final response = await (await client.getUrl(player._source)).close();
        expect(response.statusCode, HttpStatus.ok);
        expect(await utf8.decoder.bind(response).join(), 'b');
      } finally {
        client.close(force: true);
      }
    }, _Loopback());
    player.finishPlayback();
    await queue;
    expect(service.currentParagraph, 2);
    expect(service.playbackError, isNull);
    expect(player.played.map(utf8.decode), ['a', 'b']);
  });

  test('解码错误会中止未结束的原生播放和 HTTP 传输', () async {
    const deadline = Duration(seconds: 2);
    final reading = Completer<void>();
    final disconnected = Completer<void>();
    final requests = <String>[];
    player
      ..settlePlayOnStop = false
      ..onAudioChunk = (_) {
        if (!reading.isCompleted) reading.complete();
      };
    endpoint.listen((request) async {
      requests.add(request.uri.queryParameters['text']!);
      final socket = await _openChunked(request, 'audio/mpeg', disconnected);
      await _sendChunk(socket, [73, 68, 51]);
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(name: '本机', url: '$base/tts?text={text}'),
    );
    final queue = run(['a', 'b']);
    await reading.future.timeout(deadline);
    final relay = player._source;
    final nativePlay = player.nativePlay!;
    player.emitDecoderError();
    await queue;
    expect(service.playbackError, contains('native decoder error'));
    expect(service.isStopped, isTrue);
    expect(nativePlay.isCompleted, isFalse);
    nativePlay.complete();
    expect(player.stopCount, 1);
    expect(requests, ['a']);
    await disconnected.future.timeout(deadline);
    await HttpOverrides.runWithHttpOverrides(() async {
      final client = HttpClient();
      try {
        await expectLater(
          client.getUrl(relay),
          throwsA(isA<SocketException>()),
        );
      } finally {
        client.close(force: true);
      }
    }, _Loopback());
  });

  for (final action in ['stop', 'pause', 'skip']) {
    test('$action 忽略已取消播放的迟到错误', () async {
      const deadline = Duration(seconds: 2);
      final firstRead = Completer<void>();
      final replacementRead = Completer<void>();
      player
        ..holdCompletion = true
        ..settlePlayOnStop = false
        ..onPlaybackEnded = () {
          if (player.played.length == 1) firstRead.complete();
          if (player.played.length == 2) replacementRead.complete();
        };
      endpoint.listen((request) async {
        request.response.headers.set('content-type', 'audio/mpeg');
        request.response.write(request.uri.queryParameters['text']!);
        await request.response.close();
      });
      await service.setEngine(
        TTSEngine.http,
        httpTts: HttpTTS.create(name: '本机', url: '$base/tts?text={text}'),
      );
      await HttpOverrides.runWithHttpOverrides(() async {
        await service.setContent(['a', 'b']);
        await service.play();
        await firstRead.future.timeout(deadline);
        final oldOperation = player.nativePlay!;
        player.onStop = player.emitDecoderError;
        switch (action) {
          case 'stop':
            await service.stop();
            await service.setContent(['replacement']);
            await service.play();
          case 'pause':
            await service.pause();
            expect(service.isPaused, isTrue);
            expect(service.playbackError, isNull);
            await service.resume();
          case 'skip':
            await service.skipToNextParagraph();
        }
        player.onStop = () {};
        await replacementRead.future.timeout(deadline);
        oldOperation.completeError(PlayerException(1, 'late decoder error', 0));
        await Future<void>.delayed(Duration.zero);
        expect(service.isPlaying, isTrue);
        expect(service.playbackError, isNull);
        expect(utf8.decode(player.played.last), switch (action) {
          'stop' => 'replacement',
          'pause' => 'a',
          _ => 'b',
        });
        player.settlePlayOnStop = true;
        await service.stop();
      }, _Loopback());
      expect(service.playbackError, isNull);
    });
  }

  test('不把明确的非音频响应交给播放器', () async {
    endpoint.listen((request) async {
      request.response.headers.contentType = ContentType('application', 'pdf');
      request.response.write('%PDF-1.7');
      await request.response.close();
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(name: '本机', url: '$base/tts?text={text}'),
    );
    await run(['第一段']);
    expect(service.playbackError, contains('未返回音频'));
    expect(player.played, isEmpty);
  });

  test('已选服务不存在时不会向其他服务发送正文', () async {
    await db.insertHttpTTS(
      HttpTTS.create(name: '其他服务', url: '$base/tts?text={text}'),
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('tts_engine', TTSEngine.http.index);
    await prefs.setInt('tts_selected_http_tts', -1);
    final config = TTSConfigProvider(databaseService: db, ttsService: service);
    addTearDown(config.dispose);
    await config.loadPlaybackSettings();
    expect(config.engine, TTSEngine.system);
    expect(service.currentHttpTts, isNull);
  });
  test('并发合成同时请求两段，播放顺序跟随正文', () async {
    final both = Completer<void>();
    final release = Completer<void>();
    final requests = <String>[];
    endpoint.listen((request) async {
      final text = request.uri.queryParameters['text']!;
      requests.add(text);
      if (requests.length == 2) both.complete();
      if (text == 'a') await release.future;
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.add([73, 68, 51, text.codeUnits.first]);
      await request.response.close();
    });
    final voice = HttpTTS.create(
      name: '合成',
      url: '$base/tts?text={{content}}',
      concurrentRate: '2',
    );
    await service.setEngine(TTSEngine.http, httpTts: voice);
    final playing = run(['a', 'b', 'c']);
    await both.future.timeout(const Duration(seconds: 2));
    expect(requests, unorderedEquals(['a', 'b']));
    expect(player.played, isEmpty);
    release.complete();
    await playing;
    expect(player.played.map((audio) => audio.last), [97, 98, 99]);
  });

  test('朗读服务的登录检查可以调用配置的脚本库，拒绝后不播放', () async {
    endpoint.listen((request) async {
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.add([73, 68, 51, 1]);
      await request.response.close();
    });
    final voice = HttpTTS.create(
      name: '带校验的服务',
      url: '$base/tts?text={text}',
      jsLib: 'function allowAudio(value) { return String(value) === "true"; }',
      loginCheckJs: 'allowAudio(result)',
    );
    await service.setEngine(TTSEngine.http, httpTts: voice);
    await run(['第一段']);
    expect(service.playbackError, isNull);
    expect(player.played, hasLength(1));
    await service.setEngine(
      TTSEngine.http,
      httpTts: voice.copyWith(loginCheckJs: '!allowAudio(result)'),
    );
    await run(['第二段']);
    expect(service.playbackError, contains('登录检测失败'));
    expect(player.played, hasLength(1));
  }, tags: 'js');

  test('登录检查读取完整的分块文本', () async {
    endpoint.listen((request) async {
      final response = request.response
        ..bufferOutput = false
        ..headers.set('content-type', 'application/json');
      response.write('{"allow":');
      await response.flush();
      response.write('true}');
      await response.close();
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(
        name: '本机',
        url: '$base/tts?text={text}',
        loginCheckJs: 'JSON.parse(result).allow',
      ),
    );
    await run(['a']);
    expect(service.playbackError, contains('朗读服务返回了文本'));
    expect(player.played, isEmpty);
  }, tags: 'js');

  for (final slow in [false, true]) {
    test(slow ? '分块登录检查有总时限' : '分块登录检查有字节上限', () async {
      const deadline = Duration(seconds: 2);
      final timer = Completer<void Function()>();
      final disconnected = Completer<void>();
      endpoint.listen((request) async {
        final socket = await _openChunked(request, 'text/plain', disconnected);
        await _sendChunk(socket, 'first chunk'.codeUnits);
        if (!slow) {
          await _sendChunk(socket, List<int>.filled(256 * 1024, 65));
        }
        // Leave the response open: neither limit may depend on EOF.
      });
      await service.setEngine(
        TTSEngine.http,
        httpTts: HttpTTS.create(
          name: '本机',
          url: '$base/tts?text={text}',
          loginCheckJs: 'true',
        ),
      );
      final queue = runZoned(
        () => run(['a']),
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, duration, callback) {
            if (slow && duration == const Duration(seconds: 5)) {
              timer.complete(() => zone.run(callback));
            }
            return parent.createTimer(zone, duration, callback);
          },
        ),
      );
      if (slow) (await timer.future.timeout(deadline))();
      await queue;
      expect(service.playbackError, contains(slow ? '响应超时' : '响应过大'));
      expect(player.played, isEmpty);
      await disconnected.future.timeout(deadline);
    });
  }

  test('停止网络朗读后迟到的音频不再交给播放器', () async {
    final started = Completer<void>();
    final release = Completer<void>();
    final done = Completer<void>();
    var requests = 0;
    endpoint.listen((request) async {
      requests++;
      if (!started.isCompleted) started.complete();
      await release.future;
      request.response.headers.set('content-type', 'audio/mpeg');
      request.response.add([73, 68, 51, 0]);
      await request.response.close();
      if (!done.isCompleted) done.complete();
    });
    await service.setEngine(
      TTSEngine.http,
      httpTts: HttpTTS.create(name: '中断', url: '$base/tts?text={text}'),
    );
    final playing = run(['a', 'b']);
    await started.future.timeout(const Duration(seconds: 2));
    await service.stop();
    release.complete();
    await done.future.timeout(const Duration(seconds: 2));
    await playing;
    expect(player.played, isEmpty);
    expect(requests, 1);
    expect(service.playbackError, isNull);
  });
}
