import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/services/sync/book_source_sync_service.dart';
import 'package:legado_ios/services/sync/replace_rule_sync_service.dart';
import 'package:legado_ios/services/sync/rss_source_sync_service.dart';
import 'package:legado_ios/services/sync/source_sync_coordinator.dart';

import 'memory_webdav_service.dart';

void main() {
  group('source sync services', () {
    test(
      'book source WebDAV upload, download and backup listing are deterministic',
      () async {
        final webDav = MemoryWebDavService();
        final service = BookSourceSyncService(webDavService: webDav);
        final source = _bookSource('https://book.example', 'Book Source');

        await service.uploadToWebDav(
          sources: <BookSource>[source],
          deviceId: 'device-1',
          deviceName: 'Test Device',
          createBackup: false,
        );

        expect(webDav.uploadPaths, <String>['sources/book_sources.json']);

        final downloaded = await service.downloadFromWebDav();
        expect(downloaded, isNotNull);
        expect(downloaded!.deviceId, 'device-1');
        expect(
          downloaded.bookSources.single.bookSourceUrl,
          source.bookSourceUrl,
        );

        webDav
          ..writeText('backup/book_sources/book_sources_200.json', '{}')
          ..writeText('backup/book_sources/ignored.txt', '{}')
          ..writeText('backup/book_sources/book_sources_100.json', '{}');

        expect(await service.listBackups(), <String>[
          'book_sources_200.json',
          'book_sources_100.json',
        ]);
      },
    );

    test('book source WebDAV methods reject missing configuration', () async {
      final service = BookSourceSyncService(
        webDavService: MemoryWebDavService(configured: false),
      );

      expect(
        () => service.uploadToWebDav(
          sources: <BookSource>[_bookSource('https://book.example', 'Book')],
          createBackup: false,
        ),
        throwsA(isA<Exception>()),
      );
      expect(() => service.downloadFromWebDav(), throwsA(isA<Exception>()));
      expect(await service.listBackups(), isEmpty);
    });

    test(
      'replace rule WebDAV upload and download preserve rule data',
      () async {
        final webDav = MemoryWebDavService();
        final service = ReplaceRuleSyncService(webDavService: webDav);
        final rule = _replaceRule(1, 'rule', 'foo', 'bar');

        await service.uploadToWebDav(
          rules: <ReplaceRule>[rule],
          deviceId: 'device-2',
          createBackup: false,
        );

        expect(webDav.uploadPaths, <String>['sources/replace_rules.json']);

        final downloaded = await service.downloadFromWebDav();
        expect(downloaded, isNotNull);
        expect(downloaded!.deviceId, 'device-2');
        expect(downloaded.replaceRules.single.pattern, 'foo');
        expect(downloaded.replaceRules.single.replacement, 'bar');
      },
    );

    test('RSS WebDAV upload and download normalize source data', () async {
      final webDav = MemoryWebDavService();
      final service = RssSourceSyncService(webDavService: webDav);
      final source = _rssSource('https://rss.example/feed.xml', 'RSS Source');

      await service.uploadToWebDav(
        sources: <RssSource>[source],
        deviceName: 'RSS Device',
        createBackup: false,
      );

      expect(webDav.uploadPaths, <String>['sources/rss_sources.json']);

      final downloaded = await service.downloadFromWebDav();
      expect(downloaded, isNotNull);
      expect(downloaded!.deviceName, 'RSS Device');
      expect(downloaded.rssSources.single.sourceUrl, source.sourceUrl);
    });
  });

  group('SourceSyncCoordinator', () {
    test(
      'exports selected source package without reading repositories',
      () async {
        final coordinator = SourceSyncCoordinator(
          webDavService: MemoryWebDavService(),
        );

        final data = await coordinator.exportSourcePackage(
          includeBookSources: true,
          includeReplaceRules: false,
          includeRssSources: true,
          bookSources: <BookSource>[
            _bookSource('https://book.example', 'Book'),
          ],
          rssSources: <RssSource>[
            _rssSource('https://rss.example/feed.xml', 'RSS'),
          ],
          deviceId: 'device-3',
          appVersion: '1.0.0',
          notes: 'selective',
        );
        final package = await coordinator.importSourcePackage(data);

        expect(package.deviceId, 'device-3');
        expect(package.appVersion, '1.0.0');
        expect(package.notes, 'selective');
        expect(package.hasBookSources, isTrue);
        expect(package.hasReplaceRules, isFalse);
        expect(package.hasRssSources, isTrue);
        expect(package.totalItemCount, 2);
      },
    );

    test(
      'uploads, downloads, lists and deletes package backups through injected WebDAV',
      () async {
        final webDav = MemoryWebDavService();
        final coordinator = SourceSyncCoordinator(webDavService: webDav);

        await coordinator.uploadPackageToWebDav(
          bookSources: <BookSource>[
            _bookSource('https://book.example', 'Book'),
          ],
          replaceRules: <ReplaceRule>[_replaceRule(2, 'replace', 'a', 'b')],
          rssSources: <RssSource>[
            _rssSource('https://rss.example/feed.xml', 'RSS'),
          ],
          createBackup: false,
        );

        expect(webDav.uploadPaths, <String>['sources/source_package.json']);

        final downloaded = await coordinator.downloadPackageFromWebDav();
        expect(downloaded, isNotNull);
        expect(downloaded!.hasBookSources, isTrue);
        expect(downloaded.hasReplaceRules, isTrue);
        expect(downloaded.hasRssSources, isTrue);

        webDav
          ..writeText('backup/source_packages/source_package_200.json', '{}')
          ..writeText('backup/source_packages/source_package_100.json', '{}')
          ..writeText('backup/source_packages/ignored.json', '{}');
        expect(await coordinator.listPackageBackups(), <String>[
          'source_package_200.json',
          'source_package_100.json',
        ]);

        await coordinator.deletePackageBackup('source_package_100.json');
        expect(
          webDav.deletePaths,
          contains('backup/source_packages/source_package_100.json'),
        );
      },
    );

    test('returns null when no package exists remotely', () async {
      final coordinator = SourceSyncCoordinator(
        webDavService: MemoryWebDavService(),
      );

      expect(await coordinator.downloadPackageFromWebDav(), isNull);
    });

    test('rejects package upload when WebDAV is not configured', () async {
      final coordinator = SourceSyncCoordinator(
        webDavService: MemoryWebDavService(configured: false),
      );

      expect(
        () => coordinator.uploadPackageToWebDav(createBackup: false),
        throwsA(isA<Exception>()),
      );
      expect(await coordinator.listPackageBackups(), isEmpty);
    });
  });
}

BookSource _bookSource(String url, String name) {
  return BookSource(
    bookSourceUrl: url,
    bookSourceName: name,
    bookSourceGroup: 'test',
    enabled: true,
    lastUpdateTime: 100,
    searchUrl: '$url/search',
  );
}

ReplaceRule _replaceRule(
  int id,
  String name,
  String pattern,
  String replacement,
) {
  return ReplaceRule(
    id: id,
    name: name,
    pattern: pattern,
    replacement: replacement,
    isEnabled: true,
  );
}

RssSource _rssSource(String url, String name) {
  return RssSource(
    sourceUrl: url,
    sourceName: name,
    sourceGroup: 'test',
    enabled: true,
    lastUpdateTime: 100,
  );
}
