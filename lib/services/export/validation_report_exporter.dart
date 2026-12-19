import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/share_helper.dart';

typedef ShareValidationReportFile =
    Future<void> Function(String path, {String? text, String? subject});

/// 将书源验证报告写入临时文件并交给系统分享。
class ValidationReportExporter {
  ValidationReportExporter({
    Future<Directory> Function()? getTemporaryDirectoryOverride,
    ShareValidationReportFile? shareFileOverride,
  }) : _getTemporaryDirectory =
           getTemporaryDirectoryOverride ?? getTemporaryDirectory,
       _shareFile = shareFileOverride;

  final Future<Directory> Function() _getTemporaryDirectory;
  final ShareValidationReportFile? _shareFile;

  Future<bool> export(String report) async {
    final temporaryDirectory = await _getTemporaryDirectory();
    final exportDirectory = await temporaryDirectory.createTemp(
      'book_source_validation_',
    );
    final reportFile = File(
      '${exportDirectory.path}/book_source_validation_report.md',
    );

    try {
      await reportFile.writeAsString(report, encoding: utf8);
      final share = _shareFile;
      if (share == null) {
        return await ShareHelper.shareFile(
          reportFile.path,
          text: '书源验证报告',
          subject: 'Legado 书源验证报告',
        );
      }
      await share(reportFile.path, text: '书源验证报告', subject: 'Legado 书源验证报告');
      return true;
    } finally {
      try {
        if (await exportDirectory.exists()) {
          await exportDirectory.delete(recursive: true);
        }
      } catch (e) {
        AppLogger.instance.warning('清理验证报告临时文件失败: $e');
      }
    }
  }
}
