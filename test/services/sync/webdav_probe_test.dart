import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/sync/sync_strategy.dart';
import 'package:legado_ios/models/webdav_config.dart';
import 'package:legado_ios/services/backup/backup_service.dart';
import 'package:legado_ios/services/sync/config_sync_service.dart';
import 'package:legado_ios/services/sync/database_snapshot_sync.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Snapshot extends Fake implements BackupService {
  @override
  Future<String> backupDatabase(String path) async {
    await File(path).writeAsString('snapshot');
    return path;
  }
}

void main() {
  late WebDavService dav;
  late int probeStatus;
  late List<String> writes;
  late List<String?> conditions;
  late List<String> reads;
  String? remote;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final previous = HttpOverrides.current;
    HttpOverrides.global = null;
    addTearDown(() => HttpOverrides.global = previous);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    writes = [];
    conditions = [];
    reads = [];
    remote = null;
    probeStatus = 404;
    server.listen((request) async {
      final body = await utf8.decoder.bind(request).join();
      final response = request.response;
      switch (request.method) {
        case 'OPTIONS':
          response.statusCode = 200;
        case 'PROPFIND':
          reads.add('PROPFIND');
          response.statusCode = probeStatus;
          if (request.uri.path.endsWith('.db') ||
              request.uri.path.endsWith('.json')) {
            expect(request.headers.value('depth'), '0');
          }
          if (probeStatus == 207) {
            response.write(
              '<d:multistatus xmlns:d="DAV:"><d:response>'
              '<d:href>${request.uri.path}</d:href><d:propstat><d:prop>'
              '<d:resourcetype/></d:prop><d:status>HTTP/1.1 200 OK</d:status>'
              '</d:propstat></d:response></d:multistatus>',
            );
          }
        case 'GET':
          reads.add('GET');
          response.statusCode = remote == null ? 404 : 200;
          if (remote != null) response.write(remote);
        case 'PUT':
          final condition = request.headers.value(
            HttpHeaders.ifNoneMatchHeader,
          );
          conditions.add(condition);
          if (condition == '*' && remote != null) {
            response.statusCode = 412;
            break;
          }
          remote = body;
          writes.add('PUT ${request.uri.path}');
          response.statusCode = 201;
        case 'MKCOL':
          writes.add('${request.method} ${request.uri.path}');
          response.statusCode = 201;
        default:
          response.statusCode = 405;
      }
      await response.close();
    });
    dav = WebDavService.testing();
    await dav.configure(
      WebDavConfig(
        url: 'http://127.0.0.1:${server.port}',
        username: 'reader',
        password: 'test',
      ),
      save: false,
    );
  });

  test(
    'two stale 404s create one configuration, loser reads the winner',
    () async {
      final other = WebDavService.testing();
      await other.configure(dav.config!, save: false);
      final first = ConfigSyncService(webDavService: dav);
      final second = ConfigSyncService(webDavService: other);
      await first.init();
      await second.init();
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('text_size', 23);
      expect((await first.syncConfig()).success, isTrue);
      await prefs.setInt('text_size', 17);
      expect((await second.syncConfig()).success, isTrue);
      expect(conditions, ['*', '*']);
      expect(writes.where((op) => op.startsWith('PUT')), [
        'PUT /config/app_config.json',
      ]);
      expect(reads, ['PROPFIND', 'PROPFIND', 'GET']);
      expect(prefs.getInt('text_size'), 23);
    },
  );

  test(
    'existing resource gets a single probe; GET failure never creates it',
    () async {
      probeStatus = 207;
      final config = ConfigSyncService(webDavService: dav);
      await config.init();
      expect((await config.syncConfig()).success, isFalse);
      expect(reads, ['PROPFIND', 'GET']);
      expect(writes, isEmpty);
    },
  );

  test(
    'a snapshot that appeared during creation goes through conflict resolution',
    () async {
      remote = 'concurrent snapshot';
      var conflicts = 0;
      await expectLater(
        DatabaseSnapshotSync(dav, _Snapshot()).transfer(
          remotePath: 'backup/library.db',
          direction: SyncDirection.bidirectional,
          checkCancelled: () {},
          resolve: (_) async {
            conflicts++;
            return ConflictResolution.askUser;
          },
        ),
        throwsStateError,
      );
      expect(conditions, ['*']);
      expect(conflicts, 1);
      expect(remote, 'concurrent snapshot');
      expect(reads, ['PROPFIND', 'GET']);
    },
  );

  test(
    'an inconclusive probe must not create or replace remote configuration',
    () async {
      final config = ConfigSyncService(webDavService: dav);
      await config.init();
      for (final status in [403, 503]) {
        probeStatus = status;
        expect((await config.syncConfig()).success, isFalse);
        expect(writes, isEmpty);
      }
      probeStatus = 207;
      expect(await dav.exists('config/app_config.json'), isTrue);
      probeStatus = 404;
      expect((await config.syncConfig()).success, isTrue);
      expect(writes.where((item) => item.startsWith('PUT')), [
        'PUT /config/app_config.json',
      ]);
    },
  );

  test(
    'bidirectional snapshot initializes an absent directory but fails closed on outages',
    () async {
      final snapshot = DatabaseSnapshotSync(dav, _Snapshot());
      Future<bool> sync() => snapshot.transfer(
        remotePath: 'backup/library.db',
        direction: SyncDirection.bidirectional,
        checkCancelled: () {},
        resolve: (_) async => throw StateError('unexpected conflict'),
      );
      probeStatus = 503;
      await expectLater(sync(), throwsException);
      expect(writes, isEmpty);
      probeStatus = 404;
      expect(await sync(), isTrue);
      expect(writes, ['MKCOL /backup/', 'PUT /backup/library.db']);
    },
  );
}
