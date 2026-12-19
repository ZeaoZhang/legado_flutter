import 'dart:io';
import 'package:legado_ios/models/sync/sync_state.dart';

abstract class SyncManager {
  Future<void> init();
  Future<void> performAutoSync();
  Future<void> uploadFile(File file, String remotePath);
  Future<File?> downloadFile(String remotePath, String localPath);
  Future<List<String>> listFiles(String remotePath);
  void cancelSync();
  void dispose();
  Stream<SyncState> get syncStateStream;
}
