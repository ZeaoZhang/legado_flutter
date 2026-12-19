import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Writes a validation report as a UTF-8 Markdown file under
/// `<docs>/validation_reports/`.
/// Returns the written file.
Future<File> writeValidationReportFile(String report) async {
  final dir = await getApplicationDocumentsDirectory();
  final reportsDir = Directory('${dir.path}/validation_reports');
  if (!await reportsDir.exists()) {
    await reportsDir.create(recursive: true);
  }
  final timestamp = DateTime.now().millisecondsSinceEpoch;
  final file = File('${reportsDir.path}/book_source_validation_$timestamp.md');
  await file.writeAsString(report, encoding: utf8);
  return file;
}
