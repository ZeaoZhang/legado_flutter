import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:legado_ios/constants/app_constants.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/file/file_service.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

/// Single-file offline transport: magic, uint32 BE manifest length, UTF-8 JSON,
/// then uncompressed payloads in manifest order. No archive-supplied filesystem
/// paths are used: even the payload names come from a restricted namespace.
class TransferArchive {
  TransferArchive({
    Future<Directory> Function()? appData,
    Future<Directory> Function()? documents,
    Future<Directory> Function()? temporary,
  }) : _appData = appData ?? FileService().getAppDataDirectory,
       _documents = documents ?? getApplicationDocumentsDirectory,
       _temporary = temporary ?? getTemporaryDirectory,
       _resolve = appData == null ? FileService().resolveBookFile : null;

  static const extension = 'legado';
  static const _magic = 'LEGADO\u0000\u0001';
  static const _database = 'library.db';
  static const _maxManifest = 2 * 1024 * 1024;
  static const _maxFile = 1024 * 1024 * 1024;
  static const _maxTotal = 16 * _maxFile;
  static const _maxEntries = 10000;
  static final _bookName = RegExp(r'^book-[1-9][0-9]*\.[a-z0-9]{1,10}$');
  static final _coverName = RegExp(
    r'^cover-[1-9][0-9]*\.(jpg|jpeg|png|webp|gif|bmp|avif|heic|heif)$',
  );
  static final _hash = RegExp(r'^[0-9a-f]{64}$');
  static const _libraryTables = {
    'books',
    'book_groups',
    'book_chapters',
    'reading_progress',
    'bookmarks',
    'text_annotations',
    'reading_stats',
    'read_records',
  };
  static const _linked = {
    'book_chapters',
    'reading_progress',
    'bookmarks',
    'text_annotations',
    'reading_stats',
  };
  static const _coverFields = ['cover_url', 'custom_cover_url', 'cover'];
  final Future<Directory> Function() _appData;
  final Future<Directory> Function() _documents;
  final Future<Directory> Function() _temporary;
  final Future<File> Function(String)? _resolve;
  final _service = DatabaseService.instance;

  static Never _invalid() => throw const FormatException('换机归档损坏或包含不支持的文件');
  static String _id(String value) => '"${value.replaceAll('"', '""')}"';

  Future<String> create(String destination) async {
    final target = File(destination);
    await target.parent.create(recursive: true);
    // Keep the unsanitized snapshot out of user-visible Documents.
    final stage = await (await _temporary()).createTemp('.legado-transfer-');
    Directory? publish;
    try {
      final raw = p.join(stage.path, 'raw.db');
      await _service.writeSnapshot(raw);
      final roots = [await _appData(), await _documents(), await _temporary()];
      final db = await openDatabase(raw, singleInstance: false);
      final entries = <_Payload>[];
      final knownCovers = <String, String>{};
      var total = 0;
      Future<String> add(File file, String name) async {
        if (entries.length >= _maxEntries - 1) _invalid();
        final copy = File(p.join(stage.path, name));
        final payload = await _copy(file, copy, name, limit: _maxTotal - total);
        total += payload.size;
        entries.add(payload);
        return name;
      }

      Future<String?> cover(String? value) async {
        if (value == null || value.isEmpty || _remote(value)) return value;
        if (value.startsWith('data:')) {
          return _inlineCover(value) ? value : null;
        }
        final file = await _find(value, roots, original: false);
        if (file == null) return null;
        final previous = knownCovers[file.path];
        if (previous != null) return previous;
        final name =
            'cover-${entries.length + 1}${p.extension(file.path).toLowerCase()}';
        if (!_coverName.hasMatch(name)) _invalid();
        return knownCovers[file.path] = await add(file, name);
      }

      final snapshot = File(p.join(stage.path, _database));
      try {
        final tables = await _tables(db);
        await db.transaction((tx) async {
          for (final table
              in tables.difference(_libraryTables).toList().reversed) {
            await tx.delete(_id(table));
          }
          await _rewrite(tx, (book, local) async {
            if (!local) {
              if (!_remote(book)) _invalid();
              return book;
            }
            final file = await _find(book, roots, original: true);
            if (file == null) {
              throw const FormatException('有本地原书缺失，无法创建完整归档');
            }
            final name =
                'book-${entries.length + 1}${p.extension(file.path).toLowerCase()}';
            if (!_validBookName(name)) _invalid();
            return add(file, name);
          }, cover);
        });
        // Repack instead of shipping deleted pages containing private rows.
        await db.execute('VACUUM INTO ?', [snapshot.path]);
      } finally {
        await db.close();
      }
      final dbEntry = await _inspect(
        snapshot,
        _database,
        limit: _maxTotal - total,
      );
      final ordered = [dbEntry, ...entries];
      final manifest = utf8.encode(
        jsonEncode({
          'version': 1,
          'files': ordered.map((entry) => entry.toJson()).toList(),
        }),
      );
      if (manifest.length > _maxManifest) _invalid();
      publish = await target.parent.createTemp('.legado-publish-');
      final partial = File(p.join(publish.path, 'archive.partial'));
      final output = await partial.open(mode: FileMode.write);
      try {
        await output.writeFrom(ascii.encode(_magic));
        await output.writeFrom(
          (ByteData(4)..setUint32(0, manifest.length)).buffer.asUint8List(),
        );
        await output.writeFrom(manifest);
        for (final entry in ordered) {
          await for (final chunk in File(
            p.join(stage.path, entry.name),
          ).openRead()) {
            await output.writeFrom(chunk);
          }
        }
        await output.flush();
      } finally {
        await output.close();
      }
      if (await FileSystemEntity.type(destination, followLinks: false) !=
          FileSystemEntityType.notFound) {
        throw const FileSystemException('归档目标已存在');
      }
      await partial.rename(destination);
      return destination;
    } finally {
      await stage.delete(recursive: true);
      await publish?.delete(recursive: true);
    }
  }

  Future<PreparedTransferArchive> prepare(String source) async {
    final file = File(source);
    final length = await _regularSize(file);
    if (length > _maxTotal + _maxManifest + 12) _invalid();
    final stage = await Directory.systemTemp.createTemp(
      'legado-transfer-preview-',
    );
    try {
      final input = await file.open();
      late final List<_Payload> files;
      try {
        if (ascii.decode(await input.read(_magic.length), allowInvalid: true) !=
            _magic) {
          _invalid();
        }
        final header = await input.read(4);
        if (header.length != 4) _invalid();
        final size = ByteData.sublistView(header).getUint32(0);
        if (size == 0 || size > _maxManifest) _invalid();
        final bytes = await input.read(size);
        if (bytes.length != size) _invalid();
        files = _manifest(
          jsonDecode(utf8.decode(bytes)),
          length - _magic.length - 4 - size,
        );
        for (final payload in files) {
          final output = await File(
            p.join(stage.path, payload.name),
          ).open(mode: FileMode.write);
          final result = _DigestSink();
          final hasher = sha256.startChunkedConversion(result);
          try {
            var remaining = payload.size;
            while (remaining > 0) {
              final chunk = await input.read(
                remaining > 65536 ? 65536 : remaining,
              );
              if (chunk.isEmpty) _invalid();
              remaining -= chunk.length;
              hasher.add(chunk);
              await output.writeFrom(chunk);
            }
            hasher.close();
            if (result.digest.toString() != payload.sha256sum) _invalid();
          } finally {
            await output.close();
          }
        }
        if ((await input.read(1)).isNotEmpty) _invalid();
      } finally {
        await input.close();
      }
      final snapshot = p.join(stage.path, _database);
      final db = await openReadOnlyDatabase(snapshot, singleInstance: false);
      final names = files.skip(1).map((file) => file.name).toSet();
      final used = <String>{};
      int books;
      final booksBySource = <String, int>{};
      try {
        final schema = await db.rawQuery('SELECT type, sql FROM sqlite_master');
        if (schema.any(
          (row) =>
              !{'table', 'index'}.contains(row['type']) ||
              RegExp(
                r'^\s*CREATE\s+VIRTUAL\b',
                caseSensitive: false,
              ).hasMatch(row['sql'] as String? ?? ''),
        )) {
          _invalid();
        }
        for (final table in (await _tables(db)).difference(_libraryTables)) {
          if ((await db.rawQuery(
            'SELECT 1 FROM ${_id(table)} LIMIT 1',
          )).isNotEmpty) {
            _invalid();
          }
        }
        books = Sqflite.firstIntValue(
          await db.rawQuery('SELECT count(*) FROM books'),
        )!;
        await _libraries(db, (row, table) async {
          if (table == 'books') {
            final book = row['book_url'];
            if (book is! String) _invalid();
            if (_local(row)) {
              if (!_validBookName(book) ||
                  !names.contains(book) ||
                  !used.add(book)) {
                _invalid();
              }
            } else {
              if (!_remote(book)) _invalid();
              final origin = row['origin'];
              if (origin is! String) _invalid();
              booksBySource.update(
                origin,
                (count) => count + 1,
                ifAbsent: () => 1,
              );
            }
          }
          for (final field in _coverFields) {
            final value = row[field];
            if (value == null || value == '') continue;
            if (value is! String) _invalid();
            if (_remote(value) || _inlineCover(value)) continue;
            if (!_coverName.hasMatch(value) || !names.contains(value)) {
              _invalid();
            }
            used.add(value);
          }
        });
        if (used.length != names.length) _invalid();
      } finally {
        await db.close();
      }
      if (!await _service.isCompatibleSnapshot(snapshot)) _invalid();
      if (booksBySource.isNotEmpty) {
        // Compare source identities only; never read source rules or credentials.
        final receiver = await _service.database;
        for (final row in await receiver.query(
          'book_sources',
          columns: ['book_source_url'],
        )) {
          booksBySource.remove(row['book_source_url']);
        }
      }
      return PreparedTransferArchive._(
        this,
        stage,
        books,
        files,
        length,
        booksBySource.length,
        booksBySource.values.fold(0, (total, count) => total + count),
      );
    } catch (_) {
      await stage.delete(recursive: true);
      rethrow;
    }
  }

  Future<void> _restore(Directory stage, List<_Payload> files) async {
    final root = await _appData();
    final books = Directory(p.join(root.path, AppConstants.booksPath));
    await root.create(recursive: true);
    final booksType = await FileSystemEntity.type(
      books.path,
      followLinks: false,
    );
    if (booksType == FileSystemEntityType.notFound) await books.create();
    if (await FileSystemEntity.type(books.path, followLinks: false) !=
        FileSystemEntityType.directory) {
      _invalid();
    }
    // An atomically allocated private directory also avoids case-folding and
    // concurrent restores colliding with any existing original or cover.
    final assets = files.length > 1
        ? await books.createTemp('transfer-')
        : null;
    final snapshot = p.join(stage.path, _database);
    var committed = false;
    try {
      if (assets != null) {
        for (final file in files.skip(1)) {
          final copy = await _copy(
            File(p.join(stage.path, file.name)),
            File(p.join(assets.path, file.name)),
            file.name,
          );
          if (copy.size != file.size || copy.sha256sum != file.sha256sum) {
            _invalid();
          }
        }
      }
      final db = await openDatabase(snapshot, singleInstance: false);
      try {
        await db.transaction(
          (tx) => _rewrite(
            tx,
            (book, local) async => local
                ? p.relative(p.join(assets!.path, book), from: root.path)
                : book,
            (cover) async =>
                cover == null ||
                    cover.isEmpty ||
                    _remote(cover) ||
                    _inlineCover(cover)
                ? cover
                : p.join(assets!.path, cover),
          ),
        );
      } finally {
        await db.close();
      }
      final preserve = (await _tables(
        await _service.database,
      )).difference(_libraryTables);
      await _service.restoreSnapshot(
        snapshot,
        localConfigKeys: const {},
        preserveTables: preserve,
      );
      committed = true;
    } finally {
      if (!committed && assets != null) await assets.delete(recursive: true);
    }
  }

  static Future<Set<String>> _tables(
    DatabaseExecutor db,
  ) async => (await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT GLOB 'sqlite_*' AND name != 'android_metadata'",
  )).map((row) => row['name'] as String).toSet();

  static bool _local(Map<String, Object?> row) =>
      row['origin'] == 'local' || row['origin'] == '';
  static bool _remote(String value) {
    final uri = Uri.tryParse(value);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  static bool _inlineCover(String value) {
    if (value.length > 8 * 1024 * 1024 || !value.startsWith('data:image/')) {
      return false;
    }
    final data = Uri.tryParse(value)?.data;
    return data != null &&
        data.isBase64 &&
        {
          'image/jpeg',
          'image/png',
          'image/webp',
          'image/gif',
        }.contains(data.mimeType);
  }

  static bool _validBookName(String name) =>
      _bookName.hasMatch(name) && FileService().isSupportedBookFormat(name);

  Future<File?> _find(
    String value,
    List<Directory> roots, {
    required bool original,
  }) async {
    final uri = Uri.tryParse(value);
    final String relativeOrAbsolute;
    if (uri?.scheme == 'file') {
      relativeOrAbsolute = uri!.toFilePath();
    } else {
      if (uri?.hasScheme == true) _invalid();
      relativeOrAbsolute = value;
    }
    if (p.split(relativeOrAbsolute).contains('..') ||
        relativeOrAbsolute.contains('\\')) {
      _invalid();
    }
    final candidates = <File>[
      if (p.isAbsolute(relativeOrAbsolute))
        File(relativeOrAbsolute)
      else
        ...roots.map((root) => File(p.join(root.path, relativeOrAbsolute))),
    ];
    for (final file in candidates) {
      for (final root in roots) {
        final filename = p.normalize(file.absolute.path);
        if (!p.isWithin(p.normalize(root.absolute.path), filename)) continue;
        final parts = p.split(p.relative(filename, from: root.absolute.path));
        final allowed = original
            ? parts.first == AppConstants.booksPath
            : parts.first == 'covers' ||
                  parts.first == AppConstants.booksPath ||
                  parts.first == 'epub_covers' ||
                  (parts.length >= 3 &&
                      parts[0] == AppConstants.cachePath &&
                      parts[1] == 'epub_covers');
        if (!allowed) continue;
        var current = root.path;
        var missing = false;
        for (var index = 0; index < parts.length; index++) {
          current = p.join(current, parts[index]);
          final type = await FileSystemEntity.type(current, followLinks: false);
          if (type == FileSystemEntityType.notFound) {
            missing = true;
            break;
          }
          if (type !=
              (index == parts.length - 1
                  ? FileSystemEntityType.file
                  : FileSystemEntityType.directory)) {
            _invalid();
          }
        }
        if (!missing) {
          // Use the same resolver as the reader, once the candidate is confined
          // to supported storage roots. Covers are directly read by the UI.
          if (original && _resolve != null) {
            final resolved = await _resolve(value);
            if (p.equals(resolved.absolute.path, file.absolute.path)) {
              return resolved;
            }
          }
          return file;
        }
      }
    }
    return null;
  }

  static Future<void> _libraries(
    DatabaseExecutor db,
    Future<void> Function(Map<String, Object?>, String) visit,
  ) async {
    for (final table in ['books', 'book_groups']) {
      int? last;
      while (true) {
        final batch = await db.query(
          table,
          columns: ['rowid AS transfer_rowid', '*'],
          where: last == null ? null : 'rowid > ?',
          whereArgs: last == null ? null : [last],
          orderBy: 'rowid',
          limit: 256,
        );
        if (batch.isEmpty) break;
        for (final row in batch) {
          await visit(row, table);
        }
        last = batch.last['transfer_rowid'] as int;
      }
    }
  }

  static Future<void> _rewrite(
    Transaction tx,
    Future<String> Function(String, bool) relocate,
    Future<String?> Function(String?) cover,
  ) async {
    await tx.execute('PRAGMA defer_foreign_keys = ON');
    await _libraries(tx, (row, table) async {
      final changes = <String, Object?>{};
      for (final field in _coverFields.where(row.containsKey)) {
        final previous = row[field] as String?;
        final next = await cover(previous);
        if (previous != next) changes[field] = next;
      }
      if (table == 'books') {
        final old = row['book_url'] as String;
        final next = await relocate(old, _local(row));
        if (old != next) {
          changes['book_url'] = next;
          final toc = row['toc_url'] as String;
          changes['toc_url'] = _replacePath(toc, old, next);
          for (final linked in _linked) {
            await tx.update(
              linked,
              {'book_url': next},
              where: 'book_url = ?',
              whereArgs: [old],
            );
          }
          for (final field in ['url', 'base_url', 'resource_url']) {
            await tx.rawUpdate(
              'UPDATE book_chapters SET $field = ? || substr($field, length(?) + 1) '
              'WHERE book_url = ? AND ($field = ? OR substr($field, 1, length(?) + 1) = ?)',
              [next, old, next, old, old, '$old#'],
            );
          }
        }
      }
      if (changes.isNotEmpty) {
        await tx.update(
          table,
          changes,
          where: 'rowid = ?',
          whereArgs: [row['transfer_rowid']],
        );
      }
    });
    await tx.update('book_chapters', {'is_cached': 0}, where: 'is_cached != 0');
  }

  static String _replacePath(String value, String old, String next) =>
      value == old || value.startsWith('$old#')
      ? '$next${value.substring(old.length)}'
      : value;

  static List<_Payload> _manifest(Object? manifest, int payloadSize) {
    if (manifest is! Map<String, dynamic> ||
        manifest.length != 2 ||
        manifest['version'] != 1 ||
        manifest['version'] is! int) {
      _invalid();
    }
    final files = manifest['files'];
    if (files is! List ||
        files.isEmpty ||
        files.length > _maxEntries ||
        payloadSize > _maxTotal) {
      _invalid();
    }
    final seen = <String>{};
    var remaining = payloadSize;
    final entries = <_Payload>[];
    for (final row in files) {
      if (row is! Map<String, dynamic> || row.length != 3) _invalid();
      final name = row['name'];
      final size = row['size'];
      final hash = row['sha256'];
      if (name is! String ||
          size is! int ||
          hash is! String ||
          !(entries.isEmpty
              ? name == _database
              : _validBookName(name) || _coverName.hasMatch(name)) ||
          !seen.add(name) ||
          size <= 0 ||
          size > _maxFile ||
          size > remaining ||
          !_hash.hasMatch(hash)) {
        _invalid();
      }
      entries.add(_Payload(name, size, hash));
      remaining -= size;
    }
    if (remaining != 0) _invalid();
    return entries;
  }

  static Future<int> _regularSize(File file) async {
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.file) {
      _invalid();
    }
    final length = await file.length();
    if (length <= 0) _invalid();
    return length;
  }

  static Future<_Payload> _inspect(
    File file,
    String name, {
    required int limit,
  }) => _measure(file, null, name, limit);
  static Future<_Payload> _copy(
    File source,
    File copy,
    String name, {
    int limit = _maxFile,
  }) => _measure(source, copy, name, limit);

  static Future<_Payload> _measure(
    File file,
    File? copy,
    String name,
    int limit,
  ) async {
    final size = await _regularSize(file);
    if (size > _maxFile || size > limit) _invalid();
    final output = await copy?.open(mode: FileMode.write);
    final result = _DigestSink();
    final hasher = sha256.startChunkedConversion(result);
    var copied = 0;
    try {
      await for (final chunk in file.openRead()) {
        copied += chunk.length;
        if (copied > size) _invalid();
        hasher.add(chunk);
        await output?.writeFrom(chunk);
      }
      hasher.close();
      if (copied != size) _invalid();
      await output?.flush();
      return _Payload(name, size, result.digest.toString());
    } finally {
      await output?.close();
    }
  }
}

class PreparedTransferArchive {
  PreparedTransferArchive._(
    this._owner,
    this._stage,
    this.books,
    this._files,
    this.bytes,
    this.missingSourceCount,
    this.booksWithMissingSources,
  );

  final TransferArchive _owner;
  final Directory _stage;
  final List<_Payload> _files;
  final int books;
  final int bytes;
  final int missingSourceCount;
  final int booksWithMissingSources;
  int get originals => _files
      .where((entry) => TransferArchive._validBookName(entry.name))
      .length;
  int get covers => _files.length - 1 - originals;
  bool _consumed = false;
  Future<void>? _restore;
  Future<void>? _dispose;

  /// Uses exactly the staged bytes inspected by the preview, even if the user
  /// replaces or removes the selected file while the dialog is open.
  Future<void> restore() {
    if (_consumed) throw StateError('此归档预览已关闭');
    _consumed = true;
    return _restore = _owner._restore(_stage, _files);
  }

  Future<void> dispose() => _dispose ??= _discard();

  Future<void> _discard() async {
    _consumed = true;
    try {
      await _restore;
    } catch (_) {
      // The restore caller already receives the failure. Disposal still owns cleanup.
    }
    await _stage.delete(recursive: true);
  }
}

class _Payload {
  const _Payload(this.name, this.size, this.sha256sum);
  final String name;
  final int size;
  final String sha256sum;
  Map<String, Object> toJson() => {
    'name': name,
    'size': size,
    'sha256': sha256sum,
  };
}

class _DigestSink implements Sink<Digest> {
  late Digest digest;
  @override
  void add(Digest value) => digest = value;
  @override
  void close() {}
}
