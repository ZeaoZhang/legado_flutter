import 'package:json_annotation/json_annotation.dart';

part 'backup_settings.g.dart';

/// Backup and sync settings
@JsonSerializable(explicitToJson: true)
class BackupSettings {
  /// Backup path
  final String? backupPath;

  /// Default book tree URI
  final String? defaultBookTreeUri;

  /// WebDAV directory name
  final String webDavDir;

  /// WebDAV device name
  final String webDavDeviceName;

  /// Only keep latest backup
  final bool onlyLatestBackup;

  /// Sync book progress to WebDAV
  final bool syncBookProgress;

  /// Sync book progress plus (extended sync)
  final bool syncBookProgressPlus;

  /// Export charset
  final String exportCharset;

  /// Export use replace rules
  final bool exportUseReplace;

  /// Export to WebDAV
  final bool exportToWebDav;

  /// Export without chapter name
  final bool exportNoChapterName;

  /// Enable custom export
  final bool enableCustomExport;

  /// Export type (0: txt, 1: epub, etc)
  final int exportType;

  /// Export picture files
  final bool exportPictureFile;

  /// Parallel export book
  final bool parallelExportBook;

  /// Book export file name pattern
  final String? bookExportFileName;

  /// Episode export file name pattern
  final String? episodeExportFileName;

  /// Book import file name pattern
  final String? bookImportFileName;

  /// Import book path
  final String? importBookPath;

  const BackupSettings({
    this.backupPath,
    this.defaultBookTreeUri,
    this.webDavDir = 'legado',
    this.webDavDeviceName = 'iOS',
    this.onlyLatestBackup = true,
    this.syncBookProgress = true,
    this.syncBookProgressPlus = false,
    this.exportCharset = 'UTF-8',
    this.exportUseReplace = true,
    this.exportToWebDav = false,
    this.exportNoChapterName = false,
    this.enableCustomExport = false,
    this.exportType = 0,
    this.exportPictureFile = false,
    this.parallelExportBook = false,
    this.bookExportFileName,
    this.episodeExportFileName,
    this.bookImportFileName,
    this.importBookPath,
  });

  factory BackupSettings.fromJson(Map<String, dynamic> json) =>
      _$BackupSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$BackupSettingsToJson(this);

  BackupSettings copyWith({
    String? backupPath,
    String? defaultBookTreeUri,
    String? webDavDir,
    String? webDavDeviceName,
    bool? onlyLatestBackup,
    bool? syncBookProgress,
    bool? syncBookProgressPlus,
    String? exportCharset,
    bool? exportUseReplace,
    bool? exportToWebDav,
    bool? exportNoChapterName,
    bool? enableCustomExport,
    int? exportType,
    bool? exportPictureFile,
    bool? parallelExportBook,
    String? bookExportFileName,
    String? episodeExportFileName,
    String? bookImportFileName,
    String? importBookPath,
  }) {
    return BackupSettings(
      backupPath: backupPath ?? this.backupPath,
      defaultBookTreeUri: defaultBookTreeUri ?? this.defaultBookTreeUri,
      webDavDir: webDavDir ?? this.webDavDir,
      webDavDeviceName: webDavDeviceName ?? this.webDavDeviceName,
      onlyLatestBackup: onlyLatestBackup ?? this.onlyLatestBackup,
      syncBookProgress: syncBookProgress ?? this.syncBookProgress,
      syncBookProgressPlus: syncBookProgressPlus ?? this.syncBookProgressPlus,
      exportCharset: exportCharset ?? this.exportCharset,
      exportUseReplace: exportUseReplace ?? this.exportUseReplace,
      exportToWebDav: exportToWebDav ?? this.exportToWebDav,
      exportNoChapterName: exportNoChapterName ?? this.exportNoChapterName,
      enableCustomExport: enableCustomExport ?? this.enableCustomExport,
      exportType: exportType ?? this.exportType,
      exportPictureFile: exportPictureFile ?? this.exportPictureFile,
      parallelExportBook: parallelExportBook ?? this.parallelExportBook,
      bookExportFileName: bookExportFileName ?? this.bookExportFileName,
      episodeExportFileName:
          episodeExportFileName ?? this.episodeExportFileName,
      bookImportFileName: bookImportFileName ?? this.bookImportFileName,
      importBookPath: importBookPath ?? this.importBookPath,
    );
  }
}
