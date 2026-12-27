import 'package:legado_ios/models/settings/app_config.dart';
import 'package:legado_ios/utils/logger.dart';

typedef _Rule = _FieldRule;

/// Validates and merges an exported settings document onto the current config.
///
/// Only recognized settings sections and fields are accepted. Missing sections
/// or fields keep their current values instead of falling back to defaults, so
/// an older or partial export never resets preferences that it did not contain.
class SettingsImportValidator {
  const SettingsImportValidator._();

  static final Map<String, Map<String, _FieldRule>> _sections = {
    'general': {
      'showUnread': _Rule.boolValue,
      'showLastUpdateTime': _Rule.boolValue,
      'showWaitUpCount': _Rule.boolValue,
      'showDiscovery': _Rule.boolValue,
      'showRSS': _Rule.boolValue,
      'autoRefreshBook': _Rule.boolValue,
      'enableReview': _Rule.boolValue,
      'threadCount': _Rule.intRange(1, 32),
      'enableReadRecord': _Rule.boolValue,
      'bookshelfLayout': _Rule.intRange(0, 1),
      'bookGroupStyle': _Rule.intRange(0, 10),
      'bookshelfSort': _Rule.intRange(0, 3),
      'showBookshelfFastScroller': _Rule.boolValue,
      'defaultHomePage': _Rule.nonEmptyString(64),
      'saveTabPosition': _Rule.intRange(0, 4),
      'chineseConverterType': _Rule.intRange(0, 2),
      'openBookInfoByClickTitle': _Rule.boolValue,
      'showAddToShelfAlert': _Rule.boolValue,
      'autoUpdateSubscription': _Rule.boolValue,
      'subscriptionUpdateInterval': _Rule.intRange(15, 1440),
    },
    'source': {
      'changeSourceCheckAuthor': _Rule.boolValue,
      'autoChangeSource': _Rule.boolValue,
      'changeSourceLoadInfo': _Rule.boolValue,
      'changeSourceLoadToc': _Rule.boolValue,
      'changeSourceLoadWordCount': _Rule.boolValue,
      'batchChangeSourceDelay': _Rule.intRange(0, 60000),
      'importKeepName': _Rule.boolValue,
      'importKeepGroup': _Rule.boolValue,
      'importKeepEnable': _Rule.boolValue,
      'replaceEnableDefault': _Rule.boolValue,
      'tocUiUseReplace': _Rule.boolValue,
      'tocCountWords': _Rule.boolValue,
      'searchScope': _Rule.string(4096),
      'searchGroup': _Rule.string(4096),
      'sourceEditMaxLine': _Rule.intRange(1, 2147483647),
      'searchBatchSize': _Rule.intRange(1, 1000),
      'maxSearchConcurrent': _Rule.intRange(1, 9),
      'searchTimeout': _Rule.intRange(5, 60),
      'changeSourceTimeout': _Rule.intRange(5, 60),
      'precisionSearch': _Rule.boolValue,
      'maxBooksPerSource': _Rule.intRange(0, 100),
      'searchResultBatchSize': _Rule.intRange(1, 50),
    },
    'reading': {
      'textSelectAble': _Rule.boolValue,
      'textFullJustify': _Rule.boolValue,
      'textBottomJustify': _Rule.boolValue,
      'readBodyToLh': _Rule.boolValue,
      'useZhLayout': _Rule.boolValue,
      'useAntiAlias': _Rule.boolValue,
      'hideStatusBar': _Rule.boolValue,
      'hideNavigationBar': _Rule.boolValue,
      'autoReadSpeed': _Rule.intRange(1, 10),
      'readBrightness': _Rule.intRange(0, 255),
      'nightBrightness': _Rule.intRange(0, 255),
      'showReadTitleBarAddition': _Rule.boolValue,
      'readBarStyleFollowPage': _Rule.boolValue,
      'clickActionTL': _Rule.intRange(0, 20),
      'clickActionTC': _Rule.intRange(0, 20),
      'clickActionTR': _Rule.intRange(0, 20),
      'clickActionML': _Rule.intRange(0, 20),
      'clickActionMC': _Rule.intRange(0, 20),
      'clickActionMR': _Rule.intRange(0, 20),
      'clickActionBL': _Rule.intRange(0, 20),
      'clickActionBC': _Rule.intRange(0, 20),
      'clickActionBR': _Rule.intRange(0, 20),
      'noAnimScrollPage': _Rule.boolValue,
      'volumeKeyPage': _Rule.boolValue,
      'volumeKeyPageOnPlay': _Rule.boolValue,
      'mouseWheelPage': _Rule.boolValue,
      'keyPageOnLongPress': _Rule.boolValue,
      'pageTouchSlop': _Rule.intRange(0, 100),
      'contentSelectSpeakMod': _Rule.intRange(0, 2),
      'previewImageByClick': _Rule.boolValue,
      'paddingDisplayCutouts': _Rule.boolValue,
      'readUrlInBrowser': _Rule.boolValue,
      'brightnessVwPos': _Rule.boolValue,
      'doublePageHorizontal': _Rule.nullableString(32),
      'progressBarBehavior': _Rule.oneOf(const {'page', 'chapter'}),
    },
    'interface': {
      'themeMode': _Rule.oneOf(const {'0', '1', '2', '3'}),
      'transparentStatusBar': _Rule.boolValue,
      'immNavigationBar': _Rule.boolValue,
      'screenOrientation': _Rule.nullableOneOf(
        const {'auto', 'portrait', 'landscape'},
      ),
      'systemTypefaces': _Rule.intRange(0, 1000),
      'elevation': _Rule.intRange(0, 32),
      'useDefaultCover': _Rule.boolValue,
      'loadCoverOnlyWifi': _Rule.boolValue,
      'optimizeRender': _Rule.boolValue,
      'showMangaUi': _Rule.boolValue,
    },
    'backup': {
      'backupPath': _Rule.nullableString(4096),
      'defaultBookTreeUri': _Rule.nullableString(4096),
      'webDavDir': _Rule.nonEmptyString(255),
      'webDavDeviceName': _Rule.nonEmptyString(255),
      'onlyLatestBackup': _Rule.boolValue,
      'syncBookProgress': _Rule.boolValue,
      'syncBookProgressPlus': _Rule.boolValue,
      'exportCharset': _Rule.nonEmptyString(32),
      'exportUseReplace': _Rule.boolValue,
      'exportToWebDav': _Rule.boolValue,
      'exportNoChapterName': _Rule.boolValue,
      'enableCustomExport': _Rule.boolValue,
      'exportType': _Rule.intRange(0, 10),
      'exportPictureFile': _Rule.boolValue,
      'parallelExportBook': _Rule.boolValue,
      'bookExportFileName': _Rule.nullableString(512),
      'episodeExportFileName': _Rule.nullableString(512),
      'bookImportFileName': _Rule.nullableString(512),
      'importBookPath': _Rule.nullableString(4096),
    },
    'webService': {
      'webPort': _Rule.intRange(1024, 65535),
      'remoteServerId': _Rule.intRange(0, 2147483647),
      'keepScreenOn': _Rule.boolValue,
      'autoStart': _Rule.boolValue,
    },
    'network': {
      'useCronet': _Rule.boolValue,
      'forceWebView': _Rule.boolValue,
      // The network settings screen explicitly allows an empty value to mean
      // "use the default User-Agent"; an exported config must round-trip.
      'userAgent': _Rule.string(2048),
    },
    'cache': {
      'preDownloadNum': _Rule.intRange(0, 100),
      'bitmapCacheSize': _Rule.intRange(10, 500),
      'imageRetainNum': _Rule.intRange(0, 1000),
      'mangaPreDownloadNum': _Rule.intRange(0, 100),
    },
    'performance': {'updateToVariant': _Rule.nonEmptyString(64)},
    'privacy': {'recordLog': _Rule.boolValue, 'recordHeapDump': _Rule.boolValue},
  };

  // Migration is a complete snapshot, unlike a partial settings import.
  // Never include backup/sync paths, web service identity or diagnostics.
  static const _portableSections = {
    'general',
    'source',
    'reading',
    'interface',
    'network',
    'cache',
    'performance',
  };

  static Map<String, dynamic> portableSettings(AppConfig config) {
    final json = config.toJson();
    return {
      for (final section in _portableSections)
        section: {
          for (final key in _sections[section]!.keys)
            key: (json[section] as Map<String, dynamic>)[key],
        },
    };
  }

  static AppConfig parsePortable(Map<String, dynamic> document) {
    if (document.length != _portableSections.length) {
      throw const FormatException('迁移应用设置无效');
    }
    for (final section in _portableSections) {
      final values = document[section];
      final fields = _sections[section]!;
      if (values is! Map<String, dynamic> ||
          values.length != fields.length ||
          !fields.keys.every(values.containsKey)) {
        throw const FormatException('迁移应用设置字段无效');
      }
    }
    if (!validateMap(document)) {
      throw const FormatException('迁移应用设置值无效');
    }
    return AppConfig.fromJson(document);
  }

  /// Returns true only for a settings document with at least one recognized
  /// section and valid types/ranges for every recognized field it contains.
  static bool validateMap(Map<String, dynamic> document) {
    final configVersion = document['configVersion'];
    if (configVersion != null &&
        (configVersion is! String ||
            configVersion.isEmpty ||
            configVersion.length > 64)) {
      return false;
    }
    final lastModified = document['lastModified'];
    if (lastModified != null &&
        (lastModified is! String || DateTime.tryParse(lastModified) == null)) {
      return false;
    }

    var recognizedSections = 0;
    var recognizedFields = 0;
    for (final entry in _sections.entries) {
      if (!document.containsKey(entry.key)) continue;
      final rawSection = document[entry.key];
      if (rawSection is! Map<String, dynamic>) return false;
      var sectionFields = 0;
      for (final field in rawSection.entries) {
        final rule = entry.value[field.key];
        if (rule == null) continue;
        sectionFields++;
        recognizedFields++;
        if (!rule.accepts(field.value)) {
          AppLogger.instance.debug(
            '[SettingsImport] 无效字段: ${entry.key}.${field.key}',
          );
          return false;
        }
      }
      if (sectionFields == 0) return false;
      recognizedSections++;
    }
    return recognizedSections > 0 && recognizedFields > 0;
  }

  /// Merge a validated document over [current], preserving anything the
  /// document does not contain.
  static AppConfig? mergeInto(
    AppConfig current,
    Map<String, dynamic> document,
  ) {
    if (!validateMap(document)) return null;
    try {
      final merged = Map<String, dynamic>.from(current.toJson());
      for (final entry in _sections.entries) {
        if (!document.containsKey(entry.key)) continue;
        final incoming = document[entry.key] as Map<String, dynamic>;
        final base = Map<String, dynamic>.from(
          merged[entry.key] as Map<String, dynamic>,
        );
        for (final field in incoming.entries) {
          if (!entry.value.containsKey(field.key)) continue;
          base[field.key] = field.value;
        }
        merged[entry.key] = base;
      }
      final configVersion = document['configVersion'];
      if (configVersion is String) merged['configVersion'] = configVersion;
      return AppConfig.fromJson(merged);
    } catch (e) {
      AppLogger.instance.debug('[SettingsImport] 合并设置失败: $e');
      return null;
    }
  }
}

class _FieldRule {
  const _FieldRule(this.accepts);

  final bool Function(Object? value) accepts;

  static final _FieldRule boolValue = _FieldRule((value) => value is bool);

  static _FieldRule intRange(int min, int max) =>
      _FieldRule((value) => value is int && value >= min && value <= max);

  static _FieldRule string(int maxLength) => _FieldRule(
    (value) => value is String && value.length <= maxLength,
  );

  static _FieldRule nonEmptyString(int maxLength) => _FieldRule(
    (value) =>
        value is String && value.trim().isNotEmpty && value.length <= maxLength,
  );

  static _FieldRule nullableString(int maxLength) => _FieldRule(
    (value) => value == null || (value is String && value.length <= maxLength),
  );

  static _FieldRule oneOf(Set<String> allowed) =>
      _FieldRule((value) => value is String && allowed.contains(value));

  static _FieldRule nullableOneOf(Set<String> allowed) => _FieldRule(
    (value) => value == null || (value is String && allowed.contains(value)),
  );
}
