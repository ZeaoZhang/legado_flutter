// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'backup_settings.dart';

// **************************************************************************
// JsonSerializableGenerator
// **************************************************************************

BackupSettings _$BackupSettingsFromJson(Map<String, dynamic> json) =>
    BackupSettings(
      backupPath: json['backupPath'] as String?,
      defaultBookTreeUri: json['defaultBookTreeUri'] as String?,
      webDavDir: json['webDavDir'] as String? ?? 'legado',
      webDavDeviceName: json['webDavDeviceName'] as String? ?? 'iOS',
      onlyLatestBackup: json['onlyLatestBackup'] as bool? ?? true,
      syncBookProgress: json['syncBookProgress'] as bool? ?? true,
      syncBookProgressPlus: json['syncBookProgressPlus'] as bool? ?? false,
      exportCharset: json['exportCharset'] as String? ?? 'UTF-8',
      exportUseReplace: json['exportUseReplace'] as bool? ?? true,
      exportToWebDav: json['exportToWebDav'] as bool? ?? false,
      exportNoChapterName: json['exportNoChapterName'] as bool? ?? false,
      enableCustomExport: json['enableCustomExport'] as bool? ?? false,
      exportType: (json['exportType'] as num?)?.toInt() ?? 0,
      exportPictureFile: json['exportPictureFile'] as bool? ?? false,
      parallelExportBook: json['parallelExportBook'] as bool? ?? false,
      bookExportFileName: json['bookExportFileName'] as String?,
      episodeExportFileName: json['episodeExportFileName'] as String?,
      bookImportFileName: json['bookImportFileName'] as String?,
      importBookPath: json['importBookPath'] as String?,
    );

Map<String, dynamic> _$BackupSettingsToJson(BackupSettings instance) =>
    <String, dynamic>{
      'backupPath': instance.backupPath,
      'defaultBookTreeUri': instance.defaultBookTreeUri,
      'webDavDir': instance.webDavDir,
      'webDavDeviceName': instance.webDavDeviceName,
      'onlyLatestBackup': instance.onlyLatestBackup,
      'syncBookProgress': instance.syncBookProgress,
      'syncBookProgressPlus': instance.syncBookProgressPlus,
      'exportCharset': instance.exportCharset,
      'exportUseReplace': instance.exportUseReplace,
      'exportToWebDav': instance.exportToWebDav,
      'exportNoChapterName': instance.exportNoChapterName,
      'enableCustomExport': instance.enableCustomExport,
      'exportType': instance.exportType,
      'exportPictureFile': instance.exportPictureFile,
      'parallelExportBook': instance.parallelExportBook,
      'bookExportFileName': instance.bookExportFileName,
      'episodeExportFileName': instance.episodeExportFileName,
      'bookImportFileName': instance.bookImportFileName,
      'importBookPath': instance.importBookPath,
    };
