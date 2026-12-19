import 'dart:async';
import 'dart:collection';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/book_import_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

import '../test_utils/test_path_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late TestEnvironment environment;

  setUp(() {
    environment = TestEnvironment();
  });

  tearDown(() async {
    await environment.dispose();
  });

  group('BookImportProvider.selectLocalFiles', () {
    test(
      'appends newly picked files without replacing the current selection',
      () async {
        final File existingFile = await environment.createBookFile(
          'existing.txt',
        );
        final File appendedFile = await environment.createBookFile(
          'appended.epub',
        );
        environment.importService.enqueuePickResult(<File>[existingFile]);
        await environment.provider.selectLocalFiles();

        environment.importService.enqueuePickResult(<File>[appendedFile]);
        await environment.provider.selectLocalFiles();

        expect(
          environment.provider.selectedFiles.map(
            (ImportFileInfo info) => info.file.path,
          ),
          <String>[existingFile.path, appendedFile.path],
        );
      },
    );

    test('deduplicates picked files by absolute path', () async {
      final File existingFile = await environment.createBookFile(
        'existing.txt',
      );
      final File duplicateFile = File(path.relative(existingFile.path));
      final File appendedFile = await environment.createBookFile(
        'appended.pdf',
      );
      environment.importService.enqueuePickResult(<File>[existingFile]);
      await environment.provider.selectLocalFiles();

      environment.importService.enqueuePickResult(<File>[
        duplicateFile,
        appendedFile,
        appendedFile,
      ]);
      await environment.provider.selectLocalFiles();

      expect(
        environment.provider.selectedFiles.map(
          (ImportFileInfo info) =>
              path.normalize(path.absolute(info.file.path)),
        ),
        <String>[
          path.normalize(path.absolute(existingFile.path)),
          path.normalize(path.absolute(appendedFile.path)),
        ],
      );
    });

    test(
      'preserves the current selection when the picker is canceled',
      () async {
        final File existingFile = await environment.createBookFile(
          'existing.txt',
        );
        environment.importService.enqueuePickResult(<File>[existingFile]);
        await environment.provider.selectLocalFiles();

        environment.importService.enqueuePickResult(null);
        await environment.provider.selectLocalFiles();

        expect(environment.provider.selectedFiles, hasLength(1));
        expect(
          environment.provider.selectedFiles.single.file.path,
          existingFile.path,
        );
      },
    );

    test(
      'does not import or duplicate while selected metadata is resolving',
      () async {
        final File existingFile = await environment.createBookFile(
          'existing.txt',
        );
        final File appendedFile = await environment.createBookFile(
          'appended.txt',
        );
        environment.importService.enqueuePickResult(<File>[existingFile]);
        await environment.provider.selectLocalFiles();

        environment.importService.enqueuePickResult(<File>[appendedFile]);
        environment.importService.holdNextGetFilesInfo();

        final Future<void> firstSelection = environment.provider
            .selectLocalFiles();
        await environment.importService.waitForHeldGetFilesInfo();

        final Future<void> blockedImport = environment.provider
            .importSelectedFiles();
        await Future<void>.delayed(Duration.zero);
        expect(environment.provider.isImporting, isFalse);
        expect(environment.provider.importResults, isEmpty);

        final Future<void> overlappingSelection = environment.provider
            .selectLocalFiles();
        await Future<void>.delayed(Duration.zero);
        expect(environment.importService.pickLocalFilesCallCount, 2);

        environment.importService.releaseHeldGetFilesInfo();
        await firstSelection;
        await overlappingSelection;
        await blockedImport;

        expect(
          environment.provider.selectedFiles.map(
            (ImportFileInfo info) =>
                path.normalize(path.absolute(info.file.path)),
          ),
          <String>[
            path.normalize(path.absolute(existingFile.path)),
            path.normalize(path.absolute(appendedFile.path)),
          ],
        );
        expect(environment.provider.importResults, isEmpty);
      },
    );
  });

  group('BookImportProvider import progress accessors', () {
    test('report idle semantics before an import starts', () {
      expect(environment.provider.completedImportCount, 0);
      expect(environment.provider.failedImportCount, 0);
      expect(environment.provider.allImportsSucceeded, isFalse);
      expect(
        environment.provider.resultFor(
          environment.fileInfoForPath('/missing.txt'),
        ),
        isNull,
      );
    });

    test(
      'exposes selected files and import results as read-only views',
      () async {
        final File selectedFile = await environment.createBookFile(
          'selected.txt',
        );
        environment.importService.enqueuePickResult(<File>[selectedFile]);
        await environment.provider.selectLocalFiles();

        expect(
          () => environment.provider.selectedFiles.clear(),
          throwsUnsupportedError,
        );
        expect(
          () => environment.provider.importResults.add(
            ImportResult(
              fileInfo: environment.fileInfoForPath('/books/manual.txt'),
              status: ImportStatus.success,
              startTime: environment.fixedTime,
            ),
          ),
          throwsUnsupportedError,
        );
      },
    );

    test(
      'reports completed, failed, and per-file results from public import behavior',
      () async {
        final File successfulFile = await environment.createBookFile(
          'success.txt',
        );
        final File failedFile = await environment.createBookFile('failure.txt');
        environment.txtParser.failForBasenames.add(
          path.basename(failedFile.path),
        );
        environment.importService.enqueuePickResult(<File>[
          successfulFile,
          failedFile,
        ]);
        await environment.provider.selectLocalFiles();
        final ImportFileInfo successfulInfo =
            environment.provider.selectedFiles[0];
        final ImportFileInfo failedInfo = environment.provider.selectedFiles[1];

        final List<
          ({
            List<ImportResult> listResults,
            Map<ImportFileInfo, ImportResult?> lookups,
          })
        >
        observations = [];
        environment.provider.addListener(() {
          final List<ImportResult> listCopy = environment.provider.importResults
              .toList();
          final Map<ImportFileInfo, ImportResult?> lookups =
              <ImportFileInfo, ImportResult?>{};
          for (final ImportResult r in listCopy) {
            lookups[r.fileInfo] = environment.provider.resultFor(r.fileInfo);
          }
          observations.add((listResults: listCopy, lookups: lookups));
        });

        await environment.provider.importSelectedFiles();

        expect(environment.provider.completedImportCount, 2);
        expect(environment.provider.failedImportCount, 1);
        expect(environment.provider.allImportsSucceeded, isFalse);
        expect(
          environment.provider.resultFor(successfulInfo)?.status,
          ImportStatus.success,
        );
        expect(
          environment.provider.resultFor(failedInfo)?.status,
          ImportStatus.failed,
        );

        for (final obs in observations) {
          for (final ImportResult listResult in obs.listResults) {
            final ImportResult? lookupResult = obs.lookups[listResult.fileInfo];
            expect(
              lookupResult,
              isNotNull,
              reason: 'resultFor must return a value for every list entry',
            );
            expect(
              identical(listResult, lookupResult),
              isTrue,
              reason: 'list entry and map lookup must be the same object',
            );
            expect(
              listResult.status,
              lookupResult!.status,
              reason: 'list entry status and map lookup status must agree',
            );
          }
        }

        final List<({String name, ImportStatus status})> transitions = [];
        for (final obs in observations) {
          for (final ImportResult r in obs.listResults) {
            transitions.add((name: r.fileInfo.name, status: r.status));
          }
        }
        expect(
          transitions.where((t) => t.status == ImportStatus.processing).length,
          greaterThanOrEqualTo(2),
        );
        expect(
          transitions.where((t) => t.status == ImportStatus.success).length,
          greaterThanOrEqualTo(1),
        );
        expect(
          transitions.where((t) => t.status == ImportStatus.failed).length,
          greaterThanOrEqualTo(1),
        );
      },
    );

    test(
      'reports all imports succeeded only when every recorded result succeeded',
      () async {
        final File firstFile = await environment.createBookFile('first.txt');
        final File secondFile = await environment.createBookFile('second.txt');
        environment.importService.enqueuePickResult(<File>[
          firstFile,
          secondFile,
        ]);
        await environment.provider.selectLocalFiles();

        await environment.provider.importSelectedFiles();

        expect(environment.provider.completedImportCount, 2);
        expect(environment.provider.failedImportCount, 0);
        expect(environment.provider.allImportsSucceeded, isTrue);
      },
    );

    test(
      'isSelectingFiles is true during selectLocalFiles and false after',
      () async {
        expect(environment.provider.isSelectingFiles, isFalse);

        final File file = await environment.createBookFile('test.txt');
        environment.importService.enqueuePickResult(<File>[file]);
        environment.importService.holdNextGetFilesInfo();
        final Future<void> selection = environment.provider.selectLocalFiles();
        await environment.importService.waitForHeldGetFilesInfo();

        expect(environment.provider.isSelectingFiles, isTrue);

        environment.importService.releaseHeldGetFilesInfo();
        await selection;

        expect(environment.provider.isSelectingFiles, isFalse);
      },
    );

    test(
      'importSelectedFiles is rejected while isSelectingFiles is true',
      () async {
        final File file = await environment.createBookFile('test.txt');
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();
        environment.importService.enqueuePickResult(<File>[file]);
        environment.importService.holdNextGetFilesInfo();

        final Future<void> selection = environment.provider.selectLocalFiles();
        await environment.importService.waitForHeldGetFilesInfo();

        final Future<void> blockedImport = environment.provider
            .importSelectedFiles();
        await Future<void>.delayed(Duration.zero);
        expect(environment.provider.isImporting, isFalse);
        expect(environment.provider.importResults, isEmpty);

        environment.importService.releaseHeldGetFilesInfo();
        await selection;
        await blockedImport;
      },
    );

    test(
      'resultFor returns null after clearImportResults clears synchronized map',
      () async {
        final File file = await environment.createBookFile('test.txt');
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();
        final ImportFileInfo info = environment.provider.selectedFiles[0];

        await environment.provider.importSelectedFiles();
        expect(
          environment.provider.resultFor(info)?.status,
          ImportStatus.success,
        );

        ({bool listEmpty, ImportResult? lookup})? clearObservation;
        environment.provider.addListener(() {
          clearObservation = (
            listEmpty: environment.provider.importResults.isEmpty,
            lookup: environment.provider.resultFor(info),
          );
        });

        environment.provider.clearImportResults();

        expect(environment.provider.resultFor(info), isNull);
        expect(
          clearObservation,
          isNotNull,
          reason: 'clearImportResults must fire a notification',
        );
        expect(
          clearObservation!.listEmpty,
          isTrue,
          reason: 'importResults list must be empty after clear',
        );
        expect(
          clearObservation!.lookup,
          isNull,
          reason: 'resultFor must return null after clear',
        );
      },
    );

    test(
      'retryFailedImports cannot start while isSelectingFiles is true',
      () async {
        final File file = await environment.createBookFile('retry.txt');
        environment.txtParser.failForBasenames.add(path.basename(file.path));
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();
        await environment.provider.importSelectedFiles();
        environment.txtParser.failForBasenames.remove(path.basename(file.path));

        environment.importService.enqueuePickResult(<File>[file]);
        environment.importService.holdNextGetFilesInfo();
        final Future<void> selection = environment.provider.selectLocalFiles();
        await environment.importService.waitForHeldGetFilesInfo();

        final Future<void> blockedRetry = environment.provider
            .retryFailedImports();
        await Future<void>.delayed(Duration.zero);
        expect(environment.provider.isImporting, isFalse);
        expect(environment.provider.failedImportCount, 1);

        environment.importService.releaseHeldGetFilesInfo();
        await selection;
        await blockedRetry;
      },
    );

    test('concurrent retry cannot overlap', () async {
      final File file = await environment.createBookFile('retry.txt');
      environment.txtParser.failForBasenames.add(path.basename(file.path));
      environment.importService.enqueuePickResult(<File>[file]);
      await environment.provider.selectLocalFiles();
      await environment.provider.importSelectedFiles();
      environment.txtParser.failForBasenames.remove(path.basename(file.path));

      final List<bool> importingSnapshots = <bool>[];
      environment.provider.addListener(() {
        importingSnapshots.add(environment.provider.isImporting);
      });

      environment.txtParser.holdNextParse();
      final Future<void> firstRetry = environment.provider.retryFailedImports();
      await environment.txtParser.waitForHeldParse();

      expect(
        importingSnapshots,
        contains(true),
        reason: 'isImporting must be set to true before parseBook is held',
      );

      final Future<void> secondRetry = environment.provider
          .retryFailedImports();

      environment.txtParser.releaseHeldParse();
      await Future.wait([firstRetry, secondRetry]);

      expect(
        importingSnapshots.last,
        false,
        reason: 'isImporting must return to false after retry completes',
      );
      expect(environment.provider.failedImportCount, 0);
      expect(
        environment.bookRepository.savedBooks.length,
        1,
        reason:
            'only one retry must execute; second call blocked by _isImporting guard',
      );
    });

    test(
      'retry transitions failed→processing→success with synchronized map',
      () async {
        final File file = await environment.createBookFile('retry_step.txt');
        environment.txtParser.failForBasenames.add(path.basename(file.path));
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();
        await environment.provider.importSelectedFiles();
        final ImportFileInfo info = environment.provider.selectedFiles[0];

        expect(
          environment.provider.resultFor(info)?.status,
          ImportStatus.failed,
          reason: 'map must reflect failed import',
        );
        expect(environment.provider.failedImportCount, 1);

        environment.txtParser.failForBasenames.remove(path.basename(file.path));

        final List<({ImportResult? listResult, ImportResult? lookupResult})>
        observations = [];
        environment.provider.addListener(() {
          final List<ImportResult> list = environment.provider.importResults;
          final ImportResult? listEntry = list.isNotEmpty ? list[0] : null;
          final ImportResult? lookupEntry = environment.provider.resultFor(
            info,
          );
          observations.add((listResult: listEntry, lookupResult: lookupEntry));
        });

        await environment.provider.retryFailedImports();

        expect(
          environment.provider.resultFor(info)?.status,
          ImportStatus.success,
          reason: 'map must reflect successful retry',
        );
        expect(environment.provider.failedImportCount, 0);

        for (final obs in observations) {
          expect(obs.lookupResult, isNotNull);
          expect(obs.listResult, isNotNull);
          expect(identical(obs.listResult, obs.lookupResult), isTrue);
          expect(obs.listResult!.status, obs.lookupResult!.status);
        }

        expect(
          observations
              .where((o) => o.listResult?.status == ImportStatus.processing)
              .length,
          1,
          reason: 'exactly one processing notification per retry',
        );
        expect(
          observations.last.listResult?.status,
          ImportStatus.success,
          reason: 'final notification must be success',
        );
        expect(
          observations.last.lookupResult?.status,
          ImportStatus.success,
          reason: 'final lookup must be success',
        );
      },
    );
  });

  group('BookImportProvider.completedImportCount', () {
    test('counts every non-processing result (success or failed)', () async {
      final File successFile = await environment.createBookFile(
        'cnt_success.txt',
      );
      final File failedFile = await environment.createBookFile('cnt_fail.txt');
      environment.txtParser.failForBasenames.add(
        path.basename(failedFile.path),
      );
      environment.importService.enqueuePickResult(<File>[
        successFile,
        failedFile,
      ]);
      await environment.provider.selectLocalFiles();
      await environment.provider.importSelectedFiles();

      expect(
        environment.provider.completedImportCount,
        2,
        reason: 'both success and failed are completed',
      );
      expect(environment.provider.failedImportCount, 1);
    });

    test(
      'returns zero when import is in-flight with only processing results',
      () async {
        final File file = await environment.createBookFile(
          'cnt_processing.txt',
        );
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();

        environment.txtParser.holdNextParse();
        final Future<void> importFuture = environment.provider
            .importSelectedFiles();
        await environment.txtParser.waitForHeldParse();

        expect(environment.provider.isImporting, isTrue);
        expect(
          environment.provider.completedImportCount,
          0,
          reason: 'processing is not completed',
        );

        environment.txtParser.releaseHeldParse();
        await importFuture;
      },
    );
  });

  group('BookImportProvider selection changes clear stale results', () {
    test('clearSelectedFiles clears import results and map', () async {
      final File file = await environment.createBookFile('clear_test.txt');
      environment.importService.enqueuePickResult(<File>[file]);
      await environment.provider.selectLocalFiles();
      await environment.provider.importSelectedFiles();

      expect(environment.provider.hasImportResults, isTrue);
      expect(environment.provider.allImportsSucceeded, isTrue);
      final ImportFileInfo info = environment.provider.selectedFiles[0];
      expect(environment.provider.resultFor(info), isNotNull);

      environment.provider.clearSelectedFiles();

      expect(environment.provider.hasSelectedFiles, isFalse);
      expect(environment.provider.hasImportResults, isFalse);
      expect(environment.provider.resultFor(info), isNull);
    });

    test('removeSelectedFile prunes only removed file outcome', () async {
      final File file1 = await environment.createBookFile('prune_a.txt');
      final File file2 = await environment.createBookFile('prune_b.txt');
      environment.importService.enqueuePickResult(<File>[file1, file2]);
      await environment.provider.selectLocalFiles();
      await environment.provider.importSelectedFiles();

      expect(environment.provider.hasImportResults, isTrue);
      expect(environment.provider.importResults.length, 2);

      final ImportFileInfo removedInfo = environment.provider.selectedFiles[0];
      final ImportFileInfo keptInfo = environment.provider.selectedFiles[1];

      environment.provider.removeSelectedFile(0);

      expect(environment.provider.selectedFiles.length, 1);
      expect(
        environment.provider.hasImportResults,
        isTrue,
        reason: 'other results must be kept when a single file is removed',
      );
      expect(environment.provider.importResults.length, 1);
      expect(
        environment.provider.resultFor(removedInfo),
        isNull,
        reason: 'removed file result must be pruned',
      );
      expect(
        environment.provider.resultFor(keptInfo),
        isNotNull,
        reason: 'kept file result must be retained',
      );
    });
  });

  group('BookImportProvider selection/outcome reconciliation', () {
    test(
      'append retains failure outcomes and leaves new files pending',
      () async {
        final File goodFile = await environment.createBookFile('good.txt');
        final File badFile = await environment.createBookFile('bad.txt');
        environment.txtParser.failForBasenames.add(path.basename(badFile.path));
        environment.importService.enqueuePickResult(<File>[goodFile, badFile]);
        await environment.provider.selectLocalFiles();
        await environment.provider.importSelectedFiles();

        expect(environment.provider.failedImportCount, 1);
        final ImportFileInfo badInfo = environment.provider.selectedFiles[1];
        expect(
          environment.provider.resultFor(badInfo)?.status,
          ImportStatus.failed,
        );

        final File newFile = await environment.createBookFile('new.txt');
        environment.importService.enqueuePickResult(<File>[newFile]);
        await environment.provider.selectLocalFiles();

        expect(environment.provider.selectedFiles.length, 3);
        expect(
          environment.provider.resultFor(badInfo)?.status,
          ImportStatus.failed,
          reason: 'failure outcome must survive append',
        );
        final ImportFileInfo newInfo = environment.provider.selectedFiles[2];
        expect(
          environment.provider.resultFor(newInfo),
          isNull,
          reason: 'new file must be pending (no result)',
        );
        expect(environment.provider.allImportsSucceeded, isFalse);
      },
    );

    test(
      'importPendingAndFailedFiles processes only non-success selected files',
      () async {
        final File failFile = await environment.createBookFile('imp_fail.txt');
        final File successFile = await environment.createBookFile(
          'imp_success.txt',
        );
        environment.txtParser.failForBasenames.add(
          path.basename(failFile.path),
        );
        environment.importService.enqueuePickResult(<File>[
          failFile,
          successFile,
        ]);
        await environment.provider.selectLocalFiles();
        await environment.provider.importSelectedFiles();

        expect(environment.provider.failedImportCount, 1);

        final File pendingFile = await environment.createBookFile(
          'imp_pending.txt',
        );
        environment.importService.enqueuePickResult(<File>[pendingFile]);
        await environment.provider.selectLocalFiles();

        final ImportFileInfo failInfo = environment.provider.selectedFiles[0];
        final ImportFileInfo successInfo =
            environment.provider.selectedFiles[1];
        final List<Book> savedBefore = List<Book>.of(
          environment.bookRepository.savedBooks,
        );

        environment.txtParser.failForBasenames.remove(
          path.basename(failFile.path),
        );

        await environment.provider.importPendingAndFailedFiles();

        expect(
          environment.provider.resultFor(failInfo)?.status,
          ImportStatus.success,
        );
        final ImportFileInfo pendingInfo =
            environment.provider.selectedFiles[2];
        expect(
          environment.provider.resultFor(pendingInfo)?.status,
          ImportStatus.success,
        );
        expect(
          environment.provider.resultFor(successInfo)?.status,
          ImportStatus.success,
        );

        final int newSavedCount =
            environment.bookRepository.savedBooks.length - savedBefore.length;
        expect(
          newSavedCount,
          2,
          reason:
              'only the previously failed and pending files should be re-imported',
        );
      },
    );

    test(
      'allImportsSucceeded requires success for every currently selected path',
      () async {
        final File file1 = await environment.createBookFile('sel_good1.txt');
        final File file2 = await environment.createBookFile('sel_good2.txt');
        environment.importService.enqueuePickResult(<File>[file1, file2]);
        await environment.provider.selectLocalFiles();
        await environment.provider.importSelectedFiles();

        expect(environment.provider.allImportsSucceeded, isTrue);

        environment.provider.removeSelectedFile(0);
        expect(environment.provider.selectedFiles.length, 1);
        expect(environment.provider.allImportsSucceeded, isTrue);

        final File newFile = await environment.createBookFile(
          'sel_pending.txt',
        );
        environment.importService.enqueuePickResult(<File>[newFile]);
        await environment.provider.selectLocalFiles();

        expect(
          environment.provider.allImportsSucceeded,
          isFalse,
          reason:
              'pending file without result must make allImportsSucceeded false',
        );

        await environment.provider.importPendingAndFailedFiles();
        expect(environment.provider.allImportsSucceeded, isTrue);
      },
    );

    test('clearSelectedFiles clears all outcomes', () async {
      final File file1 = await environment.createBookFile('clr1.txt');
      final File file2 = await environment.createBookFile('clr2.txt');
      environment.importService.enqueuePickResult(<File>[file1, file2]);
      await environment.provider.selectLocalFiles();
      await environment.provider.importSelectedFiles();

      expect(environment.provider.hasImportResults, isTrue);
      expect(environment.provider.importResults.length, 2);

      environment.provider.clearSelectedFiles();

      expect(environment.provider.hasSelectedFiles, isFalse);
      expect(environment.provider.hasImportResults, isFalse);
      expect(environment.provider.importResults, isEmpty);
    });

    test(
      'importPendingAndFailedFiles is guarded against concurrent import',
      () async {
        final File file = await environment.createBookFile('guard.txt');
        environment.importService.enqueuePickResult(<File>[file]);
        await environment.provider.selectLocalFiles();

        environment.txtParser.holdNextParse();
        final Future<void> firstImport = environment.provider
            .importPendingAndFailedFiles();
        await environment.txtParser.waitForHeldParse();

        expect(environment.provider.isImporting, isTrue);

        final Future<void> secondImport = environment.provider
            .importPendingAndFailedFiles();
        await Future<void>.delayed(Duration.zero);

        environment.txtParser.releaseHeldParse();
        await Future.wait([firstImport, secondImport]);

        expect(
          environment.bookRepository.savedBooks.length,
          1,
          reason: 'second concurrent call must be rejected',
        );
      },
    );
  });

  group('BookImportProvider.sanitizeImportError', () {
    test('maps SQLITE errors to safe message without raw details', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception(
          'SQLITE_ERROR: no such table: books at /private/var/containers/Bundle/Application/...',
        ),
      );
      expect(result, '书籍信息保存失败，请稍后重试');
      expect(result, isNot(contains('/private/')));
      expect(result, isNot(contains('SQLITE')));
    });

    test('maps file persistence errors to safe message without path', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception(
          '文件持久化失败: FileSystemException: Cannot copy file, path = "/private/var/mobile/Containers/Data/Application/xxx/test.txt"',
        ),
      );
      expect(result, '文件保存失败，请检查存储空间后重试');
      expect(result, isNot(contains('/private/')));
      expect(result, isNot(contains('FileSystemException')));
    });

    test('maps parse errors to safe message without raw details', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception('parse failed'),
      );
      expect(result, '无法解析此文件，请确认文件格式正确且未损坏');
    });

    test('maps unsupported format to safe message', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception('不支持的文件格式: .xyz'),
      );
      expect(result, '不支持的文件格式：.xyz');
    });

    test('maps FilePicker errors to safe message', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception('FilePicker exception: permission denied'),
      );
      expect(result, '无法选择文件，请检查存储权限后重试');
    });

    test('maps database save errors to safe message', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception('数据库保存失败: SqliteException(1)'),
      );
      expect(result, '书籍信息保存失败，请检查存储空间后重试');
    });

    test('generic fallback for unrecognized errors', () {
      final String result = BookImportProvider.sanitizeImportError(
        Exception('Unknown network issue'),
      );
      expect(result, '操作失败，请稍后重试');
    });
  });

  group('BookImportProvider metadata batch inspection', () {
    test(
      'partial failure sets sanitized error and appends successful infos',
      () async {
        final File good = await environment.createBookFile('good.txt');
        final File bad = await environment.createBookFile('bad_meta.txt');
        environment.importService.failMetadataForBasenames.add('bad_meta.txt');
        environment.importService.enqueuePickResult([good, bad]);

        await environment.provider.selectLocalFiles();

        expect(environment.provider.error, contains('部分文件信息读取失败'));
        expect(environment.provider.error, contains('bad_meta.txt'));
        expect(environment.provider.selectedFiles.length, 1);
        expect(environment.provider.selectedFiles.first.name, 'good.txt');
      },
    );

    test('all-failure throws without partial success state', () async {
      final File bad = await environment.createBookFile('only_bad.txt');
      environment.importService.failMetadataForBasenames.add('only_bad.txt');
      environment.importService.enqueuePickResult([bad]);

      await environment.provider.selectLocalFiles();

      // Provider catches and sanitizes the all-fail exception
      expect(environment.provider.error, isNotNull);
      expect(environment.provider.error, isNot(contains('only_bad.txt')));
      expect(environment.provider.selectedFiles, isEmpty);
    });
  });

  group('BookImportProvider.previewFileContent sanitizes failures', () {
    test('returns safe message and never exposes raw path', () async {
      final File file = await environment.createBookFile('corrupt.txt');
      environment.importService.previewThrows = true;

      final String preview = await environment.provider.previewFileContent(
        environment.fileInfoForPath(file.path),
      );

      expect(preview, '无法预览此文件，请确认文件可访问后重试');
      expect(preview, isNot(contains(file.path)));
      expect(preview, isNot(contains('Permission denied')));
    });
  });
}

class TestEnvironment {
  TestEnvironment()
    : tempDirectory = Directory.systemTemp.createTempSync(
        'book_import_provider_test_',
      ),
      importService = FakeImportService(),
      txtParser = FakeTxtParser(),
      bookRepository = FakeBookRepository(),
      chapterRepository = FakeChapterRepository(),
      previousPathProvider = PathProviderPlatform.instance {
    final Directory documentsDirectory = Directory(
      path.join(tempDirectory.path, 'documents'),
    );
    final Directory supportDirectory = Directory(
      path.join(tempDirectory.path, 'support'),
    );
    documentsDirectory.createSync(recursive: true);
    supportDirectory.createSync(recursive: true);
    PathProviderPlatform.instance = TestPathProvider(
      temporaryDirectory: tempDirectory,
      applicationDocumentsDirectory: documentsDirectory,
      applicationSupportDirectory: supportDirectory,
    );

    provider = BookImportProvider(
      importService: importService,
      txtParser: txtParser,
      epubParser: EpubParser(),
      pdfParser: PdfParser(),
      bookRepository: bookRepository,
      chapterRepository: chapterRepository,
    );
  }

  final Directory tempDirectory;
  final FakeImportService importService;
  final FakeTxtParser txtParser;
  final FakeBookRepository bookRepository;
  final FakeChapterRepository chapterRepository;
  final PathProviderPlatform previousPathProvider;
  final DateTime fixedTime = DateTime.utc(2026, 7, 24, 12);
  late final BookImportProvider provider;

  Future<File> createBookFile(String name) async {
    final File file = File(path.join(tempDirectory.path, name));
    await file.writeAsString('contents for $name');
    return file;
  }

  ImportFileInfo fileInfoForPath(String filePath) {
    return ImportFileInfo(
      file: File(filePath),
      name: path.basename(filePath),
      size: 123,
      sizeString: '123 B',
      extension: path.extension(filePath).toLowerCase(),
      encoding: 'utf-8',
      modifiedTime: fixedTime,
    );
  }

  Future<void> dispose() async {
    PathProviderPlatform.instance = previousPathProvider;
    if (await tempDirectory.exists()) {
      await tempDirectory.delete(recursive: true);
    }
  }
}

class FakeImportService extends ImportService {
  final Queue<List<File>?> _pickResults = Queue<List<File>?>();
  final DateTime fixedTime = DateTime.utc(2026, 7, 24, 12);
  var pickLocalFilesCallCount = 0;
  var _holdNextMetadata = false;
  Completer<void>? _metadataStarted;
  Completer<void>? _metadataRelease;

  void enqueuePickResult(List<File>? files) {
    _pickResults.add(files);
  }

  void holdNextGetFilesInfo() {
    _holdNextMetadata = true;
    _metadataStarted = Completer<void>();
    _metadataRelease = Completer<void>();
  }

  Future<void> waitForHeldGetFilesInfo() async {
    await _metadataStarted!.future;
  }

  void releaseHeldGetFilesInfo() {
    _metadataRelease!.complete();
  }

  @override
  Future<List<File>?> pickLocalFiles() async {
    pickLocalFilesCallCount++;
    return _pickResults.isEmpty ? null : _pickResults.removeFirst();
  }

  final Set<String> failMetadataForBasenames = <String>{};

  @override
  Future<BatchFileInfoResult> getFilesInfo(List<File> files) async {
    if (_holdNextMetadata) {
      _holdNextMetadata = false;
      _metadataStarted!.complete();
      await _metadataRelease!.future;
    }
    final infos = <ImportFileInfo>[];
    final failedNames = <String>[];
    for (final file in files) {
      try {
        if (failMetadataForBasenames.contains(path.basename(file.path))) {
          throw Exception('metadata failure');
        }
        infos.add(await getFileInfo(file));
      } catch (_) {
        failedNames.add(path.basename(file.path));
      }
    }
    if (infos.isEmpty && files.isNotEmpty) {
      throw Exception('无法读取所选文件信息，请检查文件是否可访问');
    }
    return BatchFileInfoResult(infos: infos, failedNames: failedNames);
  }

  var previewThrows = false;

  @override
  Future<String> previewFileContent(File file, {int lines = 10}) async {
    if (previewThrows) {
      throw FileSystemException('Permission denied', file.path);
    }
    return super.previewFileContent(file, lines: lines);
  }

  @override
  Future<ImportFileInfo> getFileInfo(File file) async {
    final int size = await file.exists() ? await file.length() : 0;
    return ImportFileInfo(
      file: file,
      name: path.basename(file.path),
      size: size,
      sizeString: '$size B',
      extension: path.extension(file.path).toLowerCase(),
      encoding: 'utf-8',
      modifiedTime: fixedTime,
    );
  }
}

class FakeTxtParser extends TxtParser {
  final Set<String> failForBasenames = <String>{};
  bool _holdNextParse = false;
  Completer<void>? _parseStarted;
  Completer<void>? _parseRelease;

  void holdNextParse() {
    _holdNextParse = true;
    _parseStarted = Completer<void>();
    _parseRelease = Completer<void>();
  }

  Future<void> waitForHeldParse() async {
    await _parseStarted!.future;
  }

  void releaseHeldParse() {
    _parseRelease!.complete();
  }

  @override
  Future<Book> parseBook(File file) async {
    if (_holdNextParse) {
      _holdNextParse = false;
      _parseStarted!.complete();
      await _parseRelease!.future;
    }
    if (failForBasenames.contains(path.basename(file.path))) {
      throw Exception('parse failed');
    }
    return Book(
      bookUrl: file.path,
      name: path.basenameWithoutExtension(file.path),
      author: 'Test Author',
    );
  }

  @override
  Future<List<BookChapter>> parseChapters(File file, {String? tocRule}) async {
    if (failForBasenames.contains(path.basename(file.path))) {
      throw Exception('parse failed');
    }
    return <BookChapter>[
      BookChapter(
        bookUrl: file.path,
        url: '${file.path}#0',
        title: 'Chapter 1',
        index: 0,
      ),
    ];
  }
}

class FakeBookRepository extends BookRepository {
  final List<Book> savedBooks = <Book>[];

  @override
  Future<List<Book>> getLocalBooksByDigest(String digest) async => [];

  @override
  Future<Book?> getBookByUrl(String bookUrl) async => null;

  @override
  Future<Book> insertLocalBook(
    Book book,
    List<BookChapter> chapters,
    ChapterRepository chapterRepository,
  ) async {
    savedBooks.add(book);
    await chapterRepository.insertOrUpdateChapters(chapters);
    return book;
  }
}

class FakeChapterRepository extends ChapterRepository {
  final List<List<BookChapter>> savedChapterBatches = <List<BookChapter>>[];

  @override
  Future<void> insertOrUpdateChapters(List<BookChapter> chapters) async {
    savedChapterBatches.add(chapters);
  }
}
