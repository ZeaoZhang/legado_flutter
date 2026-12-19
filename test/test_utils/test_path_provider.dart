import 'dart:io';

import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';

class TestPathProvider extends PathProviderPlatform {
  TestPathProvider({
    required this.temporaryDirectory,
    required this.applicationDocumentsDirectory,
    Directory? applicationSupportDirectory,
  }) : applicationSupportDirectory =
           applicationSupportDirectory ?? applicationDocumentsDirectory;

  final Directory temporaryDirectory;
  final Directory applicationDocumentsDirectory;
  final Directory applicationSupportDirectory;

  @override
  Future<String?> getTemporaryPath() async => temporaryDirectory.path;

  @override
  Future<String?> getApplicationDocumentsPath() async =>
      applicationDocumentsDirectory.path;

  @override
  Future<String?> getApplicationSupportPath() async =>
      applicationSupportDirectory.path;
}
