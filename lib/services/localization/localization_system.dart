import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:ui' as ui;

/// Supported locales for the app
enum AppLocale {
  zh, // Simplified Chinese
  zhTW, // Traditional Chinese
  zhHK, // Hong Kong Chinese
  en, // English
  ja, // Japanese
  vi, // Vietnamese
  ptBR, // Brazilian Portuguese
  es, // Spanish
}

/// Locale helper class
class LocaleHelper {
  static const Map<AppLocale, Locale> _locales = {
    AppLocale.zh: Locale('zh', 'CN'),
    AppLocale.zhTW: Locale('zh', 'TW'),
    AppLocale.zhHK: Locale('zh', 'HK'),
    AppLocale.en: Locale('en', 'US'),
    AppLocale.ja: Locale('ja', 'JP'),
    AppLocale.vi: Locale('vi', 'VN'),
    AppLocale.ptBR: Locale('pt', 'BR'),
    AppLocale.es: Locale('es', 'ES'),
  };

  static const Map<AppLocale, String> _names = {
    AppLocale.zh: '简体中文',
    AppLocale.zhTW: '繁體中文（台灣）',
    AppLocale.zhHK: '繁體中文（香港）',
    AppLocale.en: 'English',
    AppLocale.ja: '日本語',
    AppLocale.vi: 'Tiếng Việt',
    AppLocale.ptBR: 'Português (Brasil)',
    AppLocale.es: 'Español',
  };

  static Locale getLocale(AppLocale appLocale) {
    return _locales[appLocale] ?? const Locale('zh', 'CN');
  }

  static String getName(AppLocale appLocale) {
    return _names[appLocale] ?? 'Unknown';
  }

  static AppLocale? fromLocale(Locale locale) {
    for (final entry in _locales.entries) {
      if (entry.value.languageCode == locale.languageCode &&
          entry.value.countryCode == locale.countryCode) {
        return entry.key;
      }
    }
    // Fallback to language code only
    for (final entry in _locales.entries) {
      if (entry.value.languageCode == locale.languageCode) {
        return entry.key;
      }
    }
    return null;
  }

  static List<Locale> getSupportedLocales() {
    return _locales.values.toList();
  }

  static List<AppLocale> getAllLocales() {
    return AppLocale.values;
  }
}

/// App localization strings
class AppLocalizations {
  final Locale locale;

  AppLocalizations(this.locale);

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  // Common
  String get appName => _getString('app_name');
  String get ok => _getString('ok');
  String get cancel => _getString('cancel');
  String get confirm => _getString('confirm');
  String get delete => _getString('delete');
  String get edit => _getString('edit');
  String get save => _getString('save');
  String get search => _getString('search');
  String get settings => _getString('settings');
  String get loading => _getString('loading');
  String get error => _getString('error');
  String get success => _getString('success');
  String get retry => _getString('retry');
  String get close => _getString('close');

  // Navigation
  String get bookshelf => _getString('bookshelf');
  String get explore => _getString('explore');
  String get rss => _getString('rss');
  String get my => _getString('my');

  // Book management
  String get book => _getString('book');
  String get books => _getString('books');
  String get author => _getString('author');
  String get chapter => _getString('chapter');
  String get chapters => _getString('chapters');
  String get bookmark => _getString('bookmark');
  String get bookmarks => _getString('bookmarks');
  String get readingProgress => _getString('reading_progress');
  String get lastRead => _getString('last_read');
  String get addToBookshelf => _getString('add_to_bookshelf');
  String get removeFromBookshelf => _getString('remove_from_bookshelf');

  // Batch operations
  String get selectAll => _getString('select_all');
  String selectAllCount(int selected, int total) {
    return _getStringWithArgs('select_all_count', [selected, total]);
  }

  String get invertSelection => _getString('invert_selection');
  String get batchDelete => _getString('batch_delete');
  String get batchEdit => _getString('batch_edit');
  String get selectionMode => _getString('selection_mode');
  String selectedCount(int count) {
    return _getStringWithArgs('selected_count', [count]);
  }

  // Gestures
  String get gestureSettings => _getString('gesture_settings');
  String get nextPage => _getString('next_page');
  String get previousPage => _getString('previous_page');
  String get nextChapter => _getString('next_chapter');
  String get previousChapter => _getString('previous_chapter');
  String get showMenu => _getString('show_menu');
  String get addBookmark => _getString('add_bookmark');
  String get openSettings => _getString('open_settings');
  String get adjustBrightness => _getString('adjust_brightness');
  String get textSelection => _getString('text_selection');
  String get autoScroll => _getString('auto_scroll');
  String get showProgress => _getString('show_progress');

  // Themes
  String get themeSettings => _getString('theme_settings');
  String get lightTheme => _getString('light_theme');
  String get darkTheme => _getString('dark_theme');
  String get systemTheme => _getString('system_theme');
  String get eInkMode => _getString('e_ink_mode');
  String get customTheme => _getString('custom_theme');
  String get createTheme => _getString('create_theme');
  String get editTheme => _getString('edit_theme');
  String get themeName => _getString('theme_name');
  String get primaryColor => _getString('primary_color');
  String get accentColor => _getString('accent_color');
  String get backgroundColor => _getString('background_color');
  String get barElevation => _getString('bar_elevation');
  String get fontScale => _getString('font_scale');
  String get exportTheme => _getString('export_theme');
  String get importTheme => _getString('import_theme');

  // RSS
  String get rssSource => _getString('rss_source');
  String get rssSources => _getString('rss_sources');
  String get addRssSource => _getString('add_rss_source');
  String get editRssSource => _getString('edit_rss_source');
  String get rssUrl => _getString('rss_url');
  String get rssName => _getString('rss_name');
  String get rssGroup => _getString('rss_group');
  String get rssIcon => _getString('rss_icon');
  String get refreshRss => _getString('refresh_rss');

  // Replace rules
  String get replaceRule => _getString('replace_rule');
  String get replaceRules => _getString('replace_rules');
  String get addReplaceRule => _getString('add_replace_rule');
  String get editReplaceRule => _getString('edit_replace_rule');
  String get ruleName => _getString('rule_name');
  String get matchPattern => _getString('match_pattern');
  String get replacement => _getString('replacement');
  String get useRegex => _getString('use_regex');
  String get enableRule => _getString('enable_rule');
  String get testRule => _getString('test_rule');
  String get ruleGroup => _getString('rule_group');
  String get ruleScope => _getString('rule_scope');

  // Statistics
  String get statistics => _getString('statistics');
  String get readingStats => _getString('reading_stats');
  String get readingTime => _getString('reading_time');
  String get booksRead => _getString('books_read');
  String get chaptersRead => _getString('chapters_read');
  String get readingSpeed => _getString('reading_speed');
  String get averageSpeed => _getString('average_speed');
  String get longestSession => _getString('longest_session');
  String get bookAnalysis => _getString('book_analysis');
  String get sourceStats => _getString('source_stats');
  String get trends => _getString('trends');
  String get dailyReadingTime => _getString('daily_reading_time');

  // Accessibility
  String get accessibility => _getString('accessibility');
  String get screenReader => _getString('screen_reader');
  String get highContrast => _getString('high_contrast');
  String get largeText => _getString('large_text');
  String get voiceOver => _getString('voice_over');

  // Error messages
  String get networkError => _getString('network_error');
  String get fileNotFound => _getString('file_not_found');
  String get permissionDenied => _getString('permission_denied');
  String get unknownError => _getString('unknown_error');
  String get validationError => _getString('validation_error');

  // Time and dates
  String get today => _getString('today');
  String get yesterday => _getString('yesterday');
  String get thisWeek => _getString('this_week');
  String get thisMonth => _getString('this_month');
  String get thisYear => _getString('this_year');
  String get all => _getString('all');

  // Units
  String get minutes => _getString('minutes');
  String get hours => _getString('hours');
  String get days => _getString('days');
  String get weeks => _getString('weeks');
  String get months => _getString('months');
  String get years => _getString('years');

  String _getString(String key) {
    return _strings[locale.toString()]?[key] ?? _strings['zh_CN']?[key] ?? key;
  }

  String _getStringWithArgs(String key, List<dynamic> args) {
    final template = _getString(key);
    String result = template;
    for (int i = 0; i < args.length; i++) {
      result = result.replaceAll('%${i + 1}\$d', args[i].toString());
      result = result.replaceAll('%${i + 1}\$s', args[i].toString());
    }
    return result;
  }

  // Localized strings data
  static const Map<String, Map<String, String>> _strings = {
    'zh_CN': {
      'app_name': '阅读',
      'ok': '确定',
      'cancel': '取消',
      'confirm': '确认',
      'delete': '删除',
      'edit': '编辑',
      'save': '保存',
      'search': '搜索',
      'settings': '设置',
      'loading': '加载中...',
      'error': '错误',
      'success': '成功',
      'retry': '重试',
      'close': '关闭',

      'bookshelf': '书架',
      'explore': '发现',
      'rss': '订阅',
      'my': '我的',

      'book': '书籍',
      'books': '书籍',
      'author': '作者',
      'chapter': '章节',
      'chapters': '章节',
      'bookmark': '书签',
      'bookmarks': '书签',
      'reading_progress': '阅读进度',
      'last_read': '最近阅读',
      'add_to_bookshelf': '加入书架',
      'remove_from_bookshelf': '移出书架',

      'select_all': '全选',
      'select_all_count': '全选 (%1\$d/%2\$d)',
      'invert_selection': '反选',
      'batch_delete': '批量删除',
      'batch_edit': '批量编辑',
      'selection_mode': '选择模式',
      'selected_count': '已选择 %1\$d 项',

      'gesture_settings': '手势设置',
      'next_page': '下一页',
      'previous_page': '上一页',
      'next_chapter': '下一章',
      'previous_chapter': '上一章',
      'show_menu': '显示菜单',
      'add_bookmark': '添加书签',
      'open_settings': '打开设置',
      'adjust_brightness': '调节亮度',
      'text_selection': '文本选择',
      'auto_scroll': '自动翻页',
      'show_progress': '显示进度',

      'theme_settings': '主题设置',
      'light_theme': '浅色主题',
      'dark_theme': '深色主题',
      'system_theme': '跟随系统',
      'e_ink_mode': 'E-ink模式',
      'custom_theme': '自定义主题',
      'create_theme': '创建主题',
      'edit_theme': '编辑主题',
      'theme_name': '主题名称',
      'primary_color': '主题色',
      'accent_color': '强调色',
      'background_color': '背景色',
      'bar_elevation': '工具栏阴影',
      'font_scale': '字体缩放',
      'export_theme': '导出主题',
      'import_theme': '导入主题',

      'rss_source': 'RSS源',
      'rss_sources': 'RSS源',
      'add_rss_source': '添加RSS源',
      'edit_rss_source': '编辑RSS源',
      'rss_url': 'RSS地址',
      'rss_name': 'RSS名称',
      'rss_group': 'RSS分组',
      'rss_icon': 'RSS图标',
      'refresh_rss': '刷新RSS',

      'replace_rule': '替换规则',
      'replace_rules': '替换规则',
      'add_replace_rule': '添加替换规则',
      'edit_replace_rule': '编辑替换规则',
      'rule_name': '规则名称',
      'match_pattern': '匹配模式',
      'replacement': '替换内容',
      'use_regex': '正则表达式',
      'enable_rule': '启用规则',
      'test_rule': '测试规则',
      'rule_group': '规则分组',
      'rule_scope': '作用范围',

      'statistics': '统计',
      'reading_stats': '阅读统计',
      'reading_time': '阅读时间',
      'books_read': '已读书籍',
      'chapters_read': '已读章节',
      'reading_speed': '阅读速度',
      'average_speed': '平均速度',
      'longest_session': '最长会话',
      'book_analysis': '书籍分析',
      'source_stats': '书源统计',
      'trends': '趋势图表',
      'daily_reading_time': '每日阅读时间',

      'accessibility': '辅助功能',
      'screen_reader': '屏幕阅读器',
      'high_contrast': '高对比度',
      'large_text': '大文本',
      'voice_over': '语音播放',

      'network_error': '网络错误',
      'file_not_found': '文件未找到',
      'permission_denied': '权限被拒绝',
      'unknown_error': '未知错误',
      'validation_error': '验证错误',

      'today': '今日',
      'yesterday': '昨日',
      'this_week': '本周',
      'this_month': '本月',
      'this_year': '今年',
      'all': '全部',

      'minutes': '分钟',
      'hours': '小时',
      'days': '天',
      'weeks': '周',
      'months': '月',
      'years': '年',
    },

    'en_US': {
      'app_name': 'Reading',
      'ok': 'OK',
      'cancel': 'Cancel',
      'confirm': 'Confirm',
      'delete': 'Delete',
      'edit': 'Edit',
      'save': 'Save',
      'search': 'Search',
      'settings': 'Settings',
      'loading': 'Loading...',
      'error': 'Error',
      'success': 'Success',
      'retry': 'Retry',
      'close': 'Close',

      'bookshelf': 'Bookshelf',
      'explore': 'Explore',
      'rss': 'RSS',
      'my': 'Profile',

      'book': 'Book',
      'books': 'Books',
      'author': 'Author',
      'chapter': 'Chapter',
      'chapters': 'Chapters',
      'bookmark': 'Bookmark',
      'bookmarks': 'Bookmarks',
      'reading_progress': 'Reading Progress',
      'last_read': 'Last Read',
      'add_to_bookshelf': 'Add to Bookshelf',
      'remove_from_bookshelf': 'Remove from Bookshelf',

      'select_all': 'Select All',
      'select_all_count': 'Select All (%1\$d/%2\$d)',
      'invert_selection': 'Invert Selection',
      'batch_delete': 'Batch Delete',
      'batch_edit': 'Batch Edit',
      'selection_mode': 'Selection Mode',
      'selected_count': '%1\$d Selected',

      'gesture_settings': 'Gesture Settings',
      'next_page': 'Next Page',
      'previous_page': 'Previous Page',
      'next_chapter': 'Next Chapter',
      'previous_chapter': 'Previous Chapter',
      'show_menu': 'Show Menu',
      'add_bookmark': 'Add Bookmark',
      'open_settings': 'Open Settings',
      'adjust_brightness': 'Adjust Brightness',
      'text_selection': 'Text Selection',
      'auto_scroll': 'Auto Scroll',
      'show_progress': 'Show Progress',

      'theme_settings': 'Theme Settings',
      'light_theme': 'Light Theme',
      'dark_theme': 'Dark Theme',
      'system_theme': 'System Theme',
      'e_ink_mode': 'E-ink Mode',
      'custom_theme': 'Custom Theme',
      'create_theme': 'Create Theme',
      'edit_theme': 'Edit Theme',
      'theme_name': 'Theme Name',
      'primary_color': 'Primary Color',
      'accent_color': 'Accent Color',
      'background_color': 'Background Color',
      'bar_elevation': 'Bar Elevation',
      'font_scale': 'Font Scale',
      'export_theme': 'Export Theme',
      'import_theme': 'Import Theme',

      'rss_source': 'RSS Source',
      'rss_sources': 'RSS Sources',
      'add_rss_source': 'Add RSS Source',
      'edit_rss_source': 'Edit RSS Source',
      'rss_url': 'RSS URL',
      'rss_name': 'RSS Name',
      'rss_group': 'RSS Group',
      'rss_icon': 'RSS Icon',
      'refresh_rss': 'Refresh RSS',

      'replace_rule': 'Replace Rule',
      'replace_rules': 'Replace Rules',
      'add_replace_rule': 'Add Replace Rule',
      'edit_replace_rule': 'Edit Replace Rule',
      'rule_name': 'Rule Name',
      'match_pattern': 'Match Pattern',
      'replacement': 'Replacement',
      'use_regex': 'Use Regex',
      'enable_rule': 'Enable Rule',
      'test_rule': 'Test Rule',
      'rule_group': 'Rule Group',
      'rule_scope': 'Rule Scope',

      'statistics': 'Statistics',
      'reading_stats': 'Reading Stats',
      'reading_time': 'Reading Time',
      'books_read': 'Books Read',
      'chapters_read': 'Chapters Read',
      'reading_speed': 'Reading Speed',
      'average_speed': 'Average Speed',
      'longest_session': 'Longest Session',
      'book_analysis': 'Book Analysis',
      'source_stats': 'Source Stats',
      'trends': 'Trends',
      'daily_reading_time': 'Daily Reading Time',

      'accessibility': 'Accessibility',
      'screen_reader': 'Screen Reader',
      'high_contrast': 'High Contrast',
      'large_text': 'Large Text',
      'voice_over': 'Voice Over',

      'network_error': 'Network Error',
      'file_not_found': 'File Not Found',
      'permission_denied': 'Permission Denied',
      'unknown_error': 'Unknown Error',
      'validation_error': 'Validation Error',

      'today': 'Today',
      'yesterday': 'Yesterday',
      'this_week': 'This Week',
      'this_month': 'This Month',
      'this_year': 'This Year',
      'all': 'All',

      'minutes': 'minutes',
      'hours': 'hours',
      'days': 'days',
      'weeks': 'weeks',
      'months': 'months',
      'years': 'years',
    },
  };
}

/// Localization delegate
class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) {
    return LocaleHelper.fromLocale(locale) != null;
  }

  @override
  Future<AppLocalizations> load(Locale locale) async {
    return AppLocalizations(locale);
  }

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// Locale manager for handling app language settings
class LocaleManager extends ChangeNotifier {
  static const String _prefsKeyLocale = 'app_locale';
  static const String _prefsKeyUseSystem = 'app_use_system_locale';

  final SharedPreferences _prefs;

  AppLocale? _currentLocale;
  bool _useSystemLocale = true;

  AppLocale? get currentLocale => _currentLocale;
  bool get useSystemLocale => _useSystemLocale;

  LocaleManager(this._prefs);

  /// Initialize locale manager
  Future<void> initialize() async {
    _useSystemLocale = _prefs.getBool(_prefsKeyUseSystem) ?? true;
    final storedLocale = _prefs.getString(_prefsKeyLocale);
    if (storedLocale != null) {
      _currentLocale = AppLocale.values.firstWhere(
        (e) => e.toString() == storedLocale,
        orElse: () => AppLocale.zh, // Default fallback
      );
    } else {
      _currentLocale = AppLocale.zh; // Default fallback
    }

    notifyListeners();
  }

  /// Set app locale
  void setLocale(AppLocale locale) {
    _currentLocale = locale;
    _useSystemLocale = false;
    _prefs.setString(_prefsKeyLocale, locale.toString());
    _prefs.setBool(_prefsKeyUseSystem, false);
    notifyListeners();
  }

  /// Use system locale
  void enableSystemLocale() {
    _useSystemLocale = true;
    _prefs.setBool(_prefsKeyUseSystem, true);
    notifyListeners();
  }

  /// Get effective locale based on settings and system
  ///
  /// Note: This method should NOT access Localizations.localeOf(context)
  /// as it may be called during MaterialApp initialization before
  /// Localizations is available.
  Locale getEffectiveLocale(BuildContext? context) {
    if (_useSystemLocale) {
      // Use platform locale instead of Localizations.localeOf to avoid
      // "Requested the Locale of a context that does not include a
      // Localizations ancestor" error during app initialization
      final systemLocale = ui.PlatformDispatcher.instance.locale;
      final appLocale = LocaleHelper.fromLocale(systemLocale);
      return appLocale != null
          ? LocaleHelper.getLocale(appLocale)
          : LocaleHelper.getLocale(AppLocale.zh); // Fallback
    }

    return _currentLocale != null
        ? LocaleHelper.getLocale(_currentLocale!)
        : LocaleHelper.getLocale(AppLocale.zh);
  }
}

/// Pluralization helper
class PluralHelper {
  static String plural(int count, String singular, String plural) {
    return count == 1 ? singular : plural;
  }

  static String pluralWithCount(int count, String singular, String plural) {
    return '$count ${count == 1 ? singular : plural}';
  }

  // Chinese doesn't need plural forms, but other languages do
  static String getLocalizedCount(BuildContext context, int count, String key) {
    final locale = Localizations.localeOf(context);

    if (locale.languageCode == 'zh') {
      // Chinese doesn't differentiate plural
      return '$count ${AppLocalizations.of(context)?._getString(key) ?? key}';
    }

    // For other languages, use plural forms
    final singularKey = '${key}_singular';
    final pluralKey = '${key}_plural';

    final l10n = AppLocalizations.of(context);
    final word = count == 1
        ? (l10n?._getString(singularKey) ?? l10n?._getString(key) ?? key)
        : (l10n?._getString(pluralKey) ?? l10n?._getString(key) ?? key);

    return '$count $word';
  }
}

/// Date/time formatting helper
class LocalizedDateFormat {
  static String formatDate(BuildContext context, DateTime date) {
    final locale = Localizations.localeOf(context);
    return DateFormat.yMd(locale.toString()).format(date);
  }

  static String formatTime(BuildContext context, DateTime time) {
    final locale = Localizations.localeOf(context);
    return DateFormat.Hm(locale.toString()).format(time);
  }

  static String formatDateTime(BuildContext context, DateTime dateTime) {
    final locale = Localizations.localeOf(context);
    return DateFormat.yMd(locale.toString()).add_Hm().format(dateTime);
  }

  static String formatRelativeTime(BuildContext context, DateTime dateTime) {
    final now = DateTime.now();
    final difference = now.difference(dateTime);
    final l10n = AppLocalizations.of(context);

    if (difference.inDays > 0) {
      if (difference.inDays == 1) {
        return l10n?.yesterday ?? 'Yesterday';
      } else if (difference.inDays < 7) {
        return '${difference.inDays} ${l10n?.days ?? 'days'} ago';
      } else {
        return formatDate(context, dateTime);
      }
    } else if (difference.inHours > 0) {
      return '${difference.inHours} ${l10n?.hours ?? 'hours'} ago';
    } else if (difference.inMinutes > 0) {
      return '${difference.inMinutes} ${l10n?.minutes ?? 'minutes'} ago';
    } else {
      return l10n?.today ?? 'Just now';
    }
  }
}
