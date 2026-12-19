import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:legado_ios/services/webdav/webdav_service.dart';

class MemoryWebDavService extends WebDavService {
  MemoryWebDavService({this.configured = true}) : super.testing();

  bool configured;
  bool testConnectionResult = true;
  int initCount = 0;

  final Map<String, Uint8List> storage = <String, Uint8List>{};
  final List<String> uploadPaths = <String>[];
  final List<String> uploadFilePaths = <String>[];
  final List<String> downloadFilePaths = <String>[];
  final List<String> deletePaths = <String>[];

  @override
  bool get isConfigured => configured;

  @override
  Future<void> init() async {
    initCount++;
  }

  @override
  Future<bool> testConnection() async {
    return testConnectionResult;
  }

  @override
  Future<bool> createIfAbsent(
    String remotePath,
    List<int> data, {
    bool Function()? isCancelled,
  }) async {
    if (storage.containsKey(remotePath)) return false;
    await upload(remotePath, Uint8List.fromList(data));
    return true;
  }

  @override
  Future<bool> createFileIfAbsent(
    File local,
    String remotePath, {
    required void Function() checkCancelled,
  }) async {
    checkCancelled();
    if (storage.containsKey(remotePath)) return false;
    await uploadFile(local, remotePath);
    return true;
  }

  @override
  Future<void> upload(String remotePath, Uint8List data) async {
    _ensureConfiguredForTest();
    storage[remotePath] = Uint8List.fromList(data);
    uploadPaths.add(remotePath);
  }

  @override
  Future<Uint8List> download(String remotePath) async {
    _ensureConfiguredForTest();
    final data = storage[remotePath];
    if (data == null) {
      throw StateError('Missing remote file: $remotePath');
    }
    return Uint8List.fromList(data);
  }

  @override
  Future<bool> exists(String remotePath) async {
    _ensureConfiguredForTest();
    return storage.containsKey(remotePath);
  }

  @override
  Future<bool> fileExists(String remotePath) => exists(remotePath);

  @override
  Future<List<String>> listFiles(String remotePath) async {
    _ensureConfiguredForTest();
    final prefix = _directoryPrefix(remotePath);
    final names = storage.keys
        .where((path) => path.startsWith(prefix))
        .map((path) => path.substring(prefix.length))
        .where((name) => name.isNotEmpty && !name.contains('/'))
        .toList();
    return names..sort();
  }

  @override
  Future<void> delete(String remotePath) async {
    _ensureConfiguredForTest();
    storage.remove(remotePath);
    deletePaths.add(remotePath);
  }

  @override
  Future<void> uploadFile(
    File localFile,
    String remotePath, {
    void Function(int sent, int total)? onProgress,
  }) async {
    _ensureConfiguredForTest();
    final bytes = await localFile.readAsBytes();
    onProgress?.call(0, bytes.length);
    storage[remotePath] = Uint8List.fromList(bytes);
    uploadFilePaths.add(remotePath);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  Future<void> downloadFile(
    String remotePath,
    File localFile, {
    void Function(int received, int total)? onProgress,
  }) async {
    _ensureConfiguredForTest();
    final bytes = storage[remotePath];
    if (bytes == null) {
      throw StateError('Missing remote file: $remotePath');
    }

    onProgress?.call(0, bytes.length);
    await localFile.parent.create(recursive: true);
    await localFile.writeAsBytes(bytes);
    downloadFilePaths.add(remotePath);
    onProgress?.call(bytes.length, bytes.length);
  }

  @override
  Future<List<WebDavFileInfo>> listDirectory(String remotePath) async {
    _ensureConfiguredForTest();
    final prefix = _directoryPrefix(remotePath);
    final files = storage.entries
        .where((entry) => entry.key.startsWith(prefix))
        .map((entry) => MapEntry(entry.key.substring(prefix.length), entry))
        .where((entry) => entry.key.isNotEmpty && !entry.key.contains('/'))
        .map(
          (entry) => WebDavFileInfo(
            name: entry.key,
            path: entry.value.key,
            isDirectory: false,
            size: entry.value.value.length,
          ),
        )
        .toList();
    return files..sort((a, b) => a.name.compareTo(b.name));
  }

  void writeText(String remotePath, String value) {
    storage[remotePath] = Uint8List.fromList(utf8.encode(value));
  }

  String readText(String remotePath) {
    final data = storage[remotePath];
    if (data == null) {
      throw StateError('Missing remote file: $remotePath');
    }
    return utf8.decode(data);
  }

  String _directoryPrefix(String remotePath) {
    if (remotePath.isEmpty || remotePath.endsWith('/')) {
      return remotePath;
    }
    return '$remotePath/';
  }

  void _ensureConfiguredForTest() {
    if (!configured) {
      throw StateError('WebDAV is not configured');
    }
  }
}
