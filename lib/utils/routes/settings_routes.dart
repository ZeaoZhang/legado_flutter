import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_input.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/http_tts.dart';
import 'package:legado_ios/models/replace_rule.dart';
import 'package:legado_ios/pages/settings/settings_screen.dart';
import 'package:legado_ios/pages/settings/general_settings_page.dart';
import 'package:legado_ios/pages/settings/theme_settings_screen.dart';
import 'package:legado_ios/pages/settings/network_settings_screen.dart';
import 'package:legado_ios/pages/settings/storage_settings_screen.dart';
import 'package:legado_ios/pages/settings/advanced_settings_screen.dart';
import 'package:legado_ios/pages/settings/preload_settings_page.dart';
import 'package:legado_ios/pages/settings/web_service_settings_page.dart';
import 'package:legado_ios/pages/settings/privacy_settings_page.dart';
import 'package:legado_ios/pages/settings/sync_settings_page.dart';
import 'package:legado_ios/pages/settings/backup_settings_page.dart';
import 'package:legado_ios/pages/settings/reading_settings_page.dart';
import 'package:legado_ios/pages/settings/proxy_settings_page.dart';
import 'package:legado_ios/pages/settings/book_source_monitor_dashboard.dart';
import 'package:legado_ios/pages/settings/settings_export_import_page.dart';
import 'package:legado_ios/pages/settings/logs_viewer_page.dart';
import 'package:legado_ios/pages/settings/performance_monitor_page.dart';
import 'package:legado_ios/pages/settings/config_qr_scanner_page.dart';
import 'package:legado_ios/pages/settings/theme/theme_gallery_page.dart';
import 'package:legado_ios/pages/settings/theme/theme_schedule_page.dart';
import 'package:legado_ios/pages/settings/theme/theme_editor_page.dart';
import 'package:legado_ios/pages/about/about_page.dart';
import 'package:legado_ios/pages/about/licenses_page.dart';
import 'package:legado_ios/pages/about/contributors_page.dart';
import 'package:legado_ios/pages/about/changelog_page.dart';
import 'package:legado_ios/pages/tts/tts_config_screen.dart';
import 'package:legado_ios/pages/tts/http_tts_edit_screen.dart';
import 'package:legado_ios/pages/replace_rule/replace_rule_management_screen.dart';
import 'package:legado_ios/pages/replace_rule/replace_rule_edit_screen.dart';

/// 设置相关路由
List<RouteBase> getSettingsRoutes() {
  return [
    GoRoute(
      path: AppRouter.settings,
      name: 'settings',
      builder: (context, state) => const SettingsScreen(),
      routes: [
        GoRoute(
          path: 'general',
          name: 'settingsGeneral',
          builder: (context, state) => const GeneralSettingsPage(),
        ),
        GoRoute(
          path: 'theme',
          name: 'settingsTheme',
          builder: (context, state) => const ThemeSettingsScreen(),
        ),
        GoRoute(
          path: 'network',
          name: 'settingsNetwork',
          builder: (context, state) => const NetworkSettingsScreen(),
        ),
        GoRoute(
          path: 'storage',
          name: 'settingsStorage',
          builder: (context, state) => const StorageSettingsScreen(),
        ),
        GoRoute(
          path: 'reading',
          name: 'settingsReading',
          builder: (context, state) => const ReadingSettingsPage(),
        ),
        GoRoute(
          path: 'backup',
          name: 'settingsBackup',
          builder: (context, state) => const BackupSettingsPage(),
        ),
        GoRoute(
          path: 'sync',
          name: 'settingsSync',
          builder: (context, state) => const SyncSettingsPage(),
        ),
        GoRoute(
          path: 'advanced',
          name: 'settingsAdvanced',
          builder: (context, state) => const AdvancedSettingsScreen(),
        ),
        GoRoute(
          path: 'preload',
          name: 'settingsPreload',
          builder: (context, state) => const PreloadSettingsPage(),
        ),
        GoRoute(
          path: 'replace-rules',
          name: 'settingsReplaceRules',
          builder: (context, state) => const ReplaceRuleManagementScreen(),
        ),
        GoRoute(
          path: 'web-service',
          name: 'settingsWebService',
          builder: (context, state) => const WebServiceSettingsPage(),
        ),
        GoRoute(
          path: 'privacy',
          name: 'settingsPrivacy',
          builder: (context, state) => const PrivacySettingsPage(),
        ),
        GoRoute(
          path: 'proxy',
          name: 'settingsProxy',
          builder: (context, state) => const ProxySettingsPage(),
        ),
        GoRoute(
          path: 'source-monitor',
          name: 'settingsSourceMonitor',
          builder: (context, state) => const BookSourceMonitorDashboard(),
        ),
      ],
    ),
    GoRoute(
      path: AppRouter.about,
      name: 'about',
      builder: (context, state) => const AboutPage(),
      routes: [
        GoRoute(
          path: 'licenses',
          name: 'aboutLicenses',
          builder: (context, state) => const LicensesPage(),
        ),
        GoRoute(
          path: 'contributors',
          name: 'aboutContributors',
          builder: (context, state) => const ContributorsPage(),
        ),
        GoRoute(
          path: 'changelog',
          name: 'aboutChangelog',
          builder: (context, state) => const ChangelogPage(),
        ),
      ],
    ),
    GoRoute(
      path: AppRouter.settingsExportImport,
      name: 'settingsExportImport',
      builder: (context, state) => const SettingsExportImportPage(),
    ),
    GoRoute(
      path: AppRouter.themeGallery,
      name: 'themeGallery',
      builder: (context, state) {
        final extra = state.extra;
        final Map<String, dynamic>? map;
        if (extra == null) {
          map = null;
        } else if (extra is Map) {
          map = extra.map((k, v) => MapEntry(k.toString(), v));
        } else {
          map = null;
        }
        return ThemeGalleryPage(
          showPresetsOnly: map?['showPresetsOnly'] == true,
          showCustomOnly: map?['showCustomOnly'] == true,
        );
      },
    ),
    GoRoute(
      path: AppRouter.themeSchedule,
      name: 'themeSchedule',
      builder: (context, state) => const ThemeSchedulePage(),
    ),
    GoRoute(
      path: AppRouter.themeEditor,
      name: 'themeEditor',
      builder: (context, state) {
        final extra = state.extra;
        final theme = decodeRouteExtra(extra, CustomTheme.fromJson);
        if (extra != null && theme == null) {
          return const InvalidRouteInputPage('主题编辑', '无法读取要编辑的主题');
        }
        return ThemeEditorPage(themeToEdit: theme);
      },
    ),
    GoRoute(
      path: AppRouter.ttsConfig,
      name: 'ttsConfig',
      builder: (context, state) => const TTSConfigScreen(),
    ),
    GoRoute(
      path: AppRouter.httpTtsEdit,
      name: 'httpTtsEdit',
      builder: (context, state) {
        final extra = state.extra;
        final httpTts = decodeRouteExtra(extra, HttpTTS.fromJson);
        if (extra != null && httpTts == null) {
          return const InvalidRouteInputPage('朗读引擎', '无法读取朗读引擎配置');
        }
        return HttpTTSEditScreen(httpTTS: httpTts);
      },
    ),
    GoRoute(
      path: AppRouter.replaceRuleManagement,
      name: 'replaceRuleManagement',
      builder: (context, state) => const ReplaceRuleManagementScreen(),
    ),
    GoRoute(
      path: AppRouter.replaceRuleEdit,
      name: 'replaceRuleEdit',
      builder: (context, state) {
        final extra = state.extra;
        final replaceRule = decodeRouteExtra(extra, ReplaceRule.fromJson);
        if (extra != null && replaceRule == null) {
          return const InvalidRouteInputPage('替换规则', '无法读取要编辑的替换规则');
        }
        return ReplaceRuleEditScreen(replaceRule: replaceRule);
      },
    ),
    GoRoute(
      path: AppRouter.logsViewer,
      name: 'logsViewer',
      builder: (context, state) => const LogsViewerPage(),
    ),
    GoRoute(
      path: AppRouter.performanceMonitor,
      name: 'performanceMonitor',
      builder: (context, state) => const PerformanceMonitorPage(),
    ),
    GoRoute(
      path: AppRouter.configQrScanner,
      name: 'configQrScanner',
      builder: (context, state) => const ConfigQRScannerPage(),
    ),
  ];
}
