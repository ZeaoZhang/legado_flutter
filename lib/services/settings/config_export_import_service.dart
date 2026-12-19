import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';
import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/services/settings/settings_import_validator.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/share_helper.dart';

enum SettingsExportOutcome {
  /// The system share sheet reported that sharing completed.
  shared,

  /// The settings file was written, and the user dismissed the share sheet.
  cancelled,

  /// The settings file was written, but sharing failed or its result is unknown.
  shareFailed,

  /// The settings file could not be written; nothing was shared.
  failed,
}

/// Service for exporting and importing configuration
class ConfigExportImportService {
  static const String _configFileName = 'legado_config.json';

  /// Export configuration to JSON file
  Future<File?> exportConfig(AppConfig config) async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/$_configFileName');

      final configJson = json.encode(config.toJson());
      await file.writeAsString(configJson);

      return file;
    } catch (e) {
      AppLogger.instance.debug('Error exporting config: $e');
      return null;
    }
  }

  /// Export and share configuration, preserving whether a file was written,
  /// whether sharing was dismissed, or whether sharing failed/was unconfirmed.
  Future<SettingsExportOutcome> exportAndShareDetailed(
    AppConfig config, {
    String? subject,
    BuildContext? context,
  }) async {
    File? file;
    try {
      file = await exportConfig(config);
      if (file == null) return SettingsExportOutcome.failed;
      if (context != null && !context.mounted) {
        return SettingsExportOutcome.shareFailed;
      }

      final outcome = await ShareHelper.shareFileOutcome(
        file.path,
        subject: subject ?? 'Legado Configuration',
        text: 'Share Legado app configuration',
        context: context,
        reportFailure: false,
      );
      return switch (outcome) {
        ShareOutcome.success => SettingsExportOutcome.shared,
        ShareOutcome.dismissed => SettingsExportOutcome.cancelled,
        ShareOutcome.failed => SettingsExportOutcome.shareFailed,
      };
    } catch (e) {
      AppLogger.instance.debug('Error sharing config: $e');
      return file == null
          ? SettingsExportOutcome.failed
          : SettingsExportOutcome.shareFailed;
    }
  }

  /// Validate and merge an exported settings document over [current].
  ///
  /// Missing sections/fields keep [current] values; invalid, empty, unrelated
  /// or out-of-range documents return null.
  AppConfig? mergeConfigFromString(String configJson, AppConfig current) {
    try {
      final decoded = json.decode(configJson);
      if (decoded is! Map<String, dynamic>) return null;
      return SettingsImportValidator.mergeInto(current, decoded);
    } catch (e) {
      AppLogger.instance.debug('Error importing config from string: $e');
      return null;
    }
  }

  /// Export configuration to JSON string
  String exportConfigToString(AppConfig config) {
    try {
      return json.encode(config.toJson());
    } catch (e) {
      AppLogger.instance.debug('Error exporting config to string: $e');
      return '';
    }
  }

  /// Generate QR code data for configuration
  /// Returns JSON string suitable for QR code generation
  String generateQRData(AppConfig config) {
    try {
      final compactConfig = config.toJson();
      return json.encode(compactConfig);
    } catch (e) {
      AppLogger.instance.debug('Error generating QR data: $e');
      return '';
    }
  }

  /// Validate configuration JSON
  bool validateConfig(String configJson) {
    try {
      final decoded = json.decode(configJson);
      if (decoded is! Map<String, dynamic>) return false;
      return SettingsImportValidator.validateMap(decoded);
    } catch (e) {
      AppLogger.instance.debug('Config validation failed: $e');
      return false;
    }
  }

  /// Get default export file name with timestamp
  String getExportFileName() {
    final now = DateTime.now();
    final timestamp =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
    return 'legado_config_$timestamp.json';
  }
}
