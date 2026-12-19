import 'dart:async';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'; // Add for kDebugMode
import 'package:flutter/services.dart';
import 'package:flutter_easyloading/flutter_easyloading.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart'; // Moved to top
import 'package:legado_ios/services/localization/localization_system.dart'; // Moved to top
import 'package:legado_ios/services/error_logger_service.dart';

import 'package:legado_ios/constants/constants.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/providers/providers.dart';
import 'package:legado_ios/providers/proxy_provider.dart' as proxy;
import 'package:legado_ios/providers/rss_reader_settings_provider.dart';
import 'package:legado_ios/providers/rss_star_provider.dart';
import 'package:legado_ios/providers/rss_search_provider.dart';
import 'package:legado_ios/repositories/rss_repository.dart';
import 'package:legado_ios/services/settings/settings_service.dart';
import 'package:legado_ios/utils/utils.dart';

import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/services/notification_service.dart';
import 'package:legado_ios/services/rss/rss_auto_refresh_scheduler.dart';
import 'package:legado_ios/widgets/intent_handler.dart';

import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/search_repository.dart';
import 'package:legado_ios/repositories/text_annotation_repository.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/file/file_import_service.dart'
    as file_import_service;
import 'package:legado_ios/services/cache/preload_manager.dart';
import 'package:legado_ios/services/cache/preload_service.dart';
import 'package:legado_ios/apis/download/download_manager.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/repositories/read_record_repository.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart'
    as chapter_repo;
import 'package:legado_ios/repositories/chapter_cache_repository.dart';
import 'package:legado_ios/repositories/rule_subscription_repository.dart';
import 'package:legado_ios/repositories/rss_source_repository.dart';
import 'package:legado_ios/services/sync/sync_data_export_service.dart';
import 'package:dio/dio.dart';
import 'package:legado_ios/apis/book_content_api.dart';
import 'package:legado_ios/services/cache/chapter_cache_service.dart';
import 'package:legado_ios/services/annotation/annotation_service.dart';
import 'package:legado_ios/services/browser/browser_service.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:legado_ios/services/book_source_explore_service.dart';
import 'package:legado_ios/apis/source/book_source_rule_engine.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/webdav/webdav_service.dart';
import 'package:legado_ios/utils/book_source_initializer.dart'; // Add book source initializer
import 'package:legado_ios/utils/rss_source_initializer.dart';
import 'package:legado_ios/services/subscription/subscription_auto_update_service.dart'; // Add subscription auto update service
import 'package:legado_ios/services/rss/rss_template_engine.dart'; // RSS 模板引擎
import 'package:legado_ios/utils/snackbar_route_observer.dart'; // SnackBar 路由观察器和全局 Key
import 'package:legado_ios/services/web/web_server_service.dart';
import 'package:legado_ios/widgets/app_fatal_error_view.dart';
import 'package:legado_ios/widgets/app_restart.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/rss_article.dart';
import 'package:legado_ios/models/rss_source.dart';

const bool _e2eMode = bool.fromEnvironment(
  'LEGADO_E2E_MODE',
  defaultValue: false,
);
const bool _e2eStartWebService = bool.fromEnvironment(
  'LEGADO_E2E_START_WEB_SERVICE',
  defaultValue: false,
);
const int _e2eWebServicePort = int.fromEnvironment(
  'LEGADO_E2E_WEB_SERVICE_PORT',
  defaultValue: 0,
);

Future<void> main() => startLegadoApp();

Future<void> startLegadoApp({VoidCallback? beforeRunApp}) async {
  // Run app within error-guarded zone
  await runZonedGuarded<Future<void>>(
    () async {
      // Ensure Flutter binding is initialized
      WidgetsFlutterBinding.ensureInitialized();

      if (kIsWeb) {
        beforeRunApp?.call();
        runApp(const LegadoWebBootstrapApp());
        return;
      }

      // 初始化日志开关状态（根据已保存的隐私设置）
      final bootstrapPrefs = await SharedPreferences.getInstance();
      final bootstrapSettingsService = SettingsService(bootstrapPrefs);
      final bootstrapConfig = await bootstrapSettingsService.loadConfig();

      // Initialize error logger first
      final errorLogger = ErrorLoggerService();
      await errorLogger.setLoggingEnabled(
        bootstrapConfig.privacy.recordLog,
        context: '应用启动',
      );

      // Set up Flutter framework error handler
      FlutterError.onError = (FlutterErrorDetails details) {
        // Log to file
        errorLogger.logFlutterError(details);
        // Also print to console in debug mode
        if (kDebugMode) {
          FlutterError.presentError(details);
        }

        // “智能重启”：仅对非 FlutterError（通常是业务/运行时异常）触发一次软重启
        // 说明：RenderFlex overflow 等 FlutterError 不应自动重启，避免误触发。
        if (!kDebugMode && details.exception is! FlutterError) {
          AppRestart.restart(
            reason: 'flutter_error:${details.exception.runtimeType}',
          );
        }
      };

      // 替换默认红屏，确保异常时仍可操作（返回/重启）
      ErrorWidget.builder = (FlutterErrorDetails details) {
        // 注意：这里不要抛异常，避免二次崩溃
        return AppFatalErrorView(details: details);
      };

      // Clean up old logs (keep last 7 days)
      await errorLogger.cleanOldLogs(keepDays: 7);

      beforeRunApp?.call();

      // 开发阶段不做存储迁移，直接启动应用
      runApp(
        AppRestart(
          key: AppRestart.globalKey,
          child: _buildMainApp(errorLogger),
        ),
      );
    },
    (error, stackTrace) {
      // Handle uncaught errors
      final errorLogger = ErrorLoggerService();
      errorLogger.logZoneError(error, stackTrace);

      // Print to console in debug mode
      if (kDebugMode) {
        AppLogger.instance.debug('Uncaught error: $error');
        AppLogger.instance.debug('Stack trace: $stackTrace');
      }

      // 兜底：异步未捕获异常可能导致页面不可交互，尝试触发一次软重启恢复
      if (!kDebugMode) {
        AppRestart.restart(reason: 'zone_uncaught:${error.runtimeType}');
      }
    },
  );
}

@visibleForTesting
class LegadoWebBootstrapApp extends StatelessWidget {
  const LegadoWebBootstrapApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Legado Web',
      debugShowCheckedModeBanner: false,
      theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultLight),
      darkTheme: ThemeBuilderService.buildThemeData(ThemePresets.defaultDark),
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: const Padding(
                padding: EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Icon(Icons.menu_book_outlined, size: 56),
                    SizedBox(height: 24),
                    Text(
                      'Legado Web',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Flutter Web 入口已渲染。完整浏览器界面由桌面端本地服务提供。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 16, height: 1.45),
                    ),
                    SizedBox(height: 20),
                    Text(
                      'http://127.0.0.1:1122/vue/',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Build the main app widget
Widget _buildMainApp(ErrorLoggerService errorLogger) {
  return FutureBuilder<_AppInitData>(
    future: _initializeAppData(errorLogger),
    builder: (context, snapshot) {
      if (snapshot.connectionState == ConnectionState.waiting) {
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultLight),
          darkTheme: ThemeBuilderService.buildThemeData(
            ThemePresets.defaultDark,
          ),
          home: const Scaffold(
            body: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('初始化应用...'),
                ],
              ),
            ),
          ),
        );
      }

      if (snapshot.hasError) {
        return _ErrorScreen(error: '初始化失败: ${snapshot.error}');
      }

      final data = snapshot.data!;
      return LegadoApp(
        prefs: data.prefs,
        fontLoaderService: data.fontLoaderService,
      );
    },
  );
}

/// Container for app initialization data
class _AppInitData {
  final SharedPreferences prefs;
  final FontLoaderService fontLoaderService;

  _AppInitData({required this.prefs, required this.fontLoaderService});
}

/// Initialize app data
Future<_AppInitData> _initializeAppData(ErrorLoggerService errorLogger) async {
  // Initialize notification service
  await NotificationService().init();

  // Initialize RSS auto-refresh scheduler
  await RssAutoRefreshScheduler.initialize();
  AppLogger.instance.info('[App] RSS 自动刷新调度器已初始化');

  // Load custom fonts
  final fontLoaderService = FontLoaderService();
  await fontLoaderService.loadCustomFonts();

  // Initialize logging system
  AppLogger.instance.initialize(
    loggerName: 'LegadoApp',
    enableConsoleOutput: true,
  );

  // Initialize shared preferences
  final prefs = await SharedPreferences.getInstance();

  // Auto-start local web service when the user enabled that setting.
  await _initializeAutoStartWebService(prefs);

  // Initialize database service
  final databaseService = DatabaseService();

  // Initialize RSS source configuration during app bootstrap
  try {
    await RssTemplateEngine.instance.initialize();
    final rssInitializer = RssSourceInitializer(
      repository: RssSourceRepository.instance,
    );
    await rssInitializer.initialize();
  } catch (e, stackTrace) {
    AppLogger.instance.debug('[Main] RSS 源初始化失败: $e');
    await errorLogger.logError(
      error: e,
      stackTrace: stackTrace,
      context: 'RSS 源初始化失败',
    );
  }

  // Initialize book sources (clean invalid sources)
  try {
    final bookSourceRepo = BookSourceRepository(
      databaseService: databaseService,
    );
    final initializer = BookSourceInitializer(repository: bookSourceRepo);
    await initializer.initialize();
  } catch (e) {
    AppLogger.instance.debug('[Main] 书源初始化失败: $e');
    await errorLogger.logError(error: e, context: '书源初始化失败');
  }

  return _AppInitData(prefs: prefs, fontLoaderService: fontLoaderService);
}

Future<void> _initializeAutoStartWebService(SharedPreferences prefs) async {
  try {
    final settings = await SettingsService(prefs).loadWebServiceSettings();
    final forceStartForE2e = _e2eMode && _e2eStartWebService;

    if (!settings.autoStart && !forceStartForE2e) {
      return;
    }

    final webService = WebServerService();
    if (webService.isRunning) {
      return;
    }

    final targetPort = forceStartForE2e && _e2eWebServicePort > 0
        ? _e2eWebServicePort
        : settings.webPort;
    final started = await webService.startServer(port: targetPort);
    if (started) {
      AppLogger.instance.info('[App] Web 服务已随应用自动启动 (port=$targetPort)');
    } else {
      AppLogger.instance.error('[App] Web 服务自动启动失败 (port=$targetPort)');
    }
  } catch (e) {
    AppLogger.instance.error('[App] 初始化自动启动 Web 服务失败: $e');
  }
}

class LegadoApp extends StatelessWidget {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );

  final SharedPreferences prefs;
  final FontLoaderService fontLoaderService;

  const LegadoApp({
    super.key,
    required this.prefs,
    required this.fontLoaderService,
  });

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: _buildProviders(),
      child: IntentHandler(
        router: AppRouterConfig.router,
        child: const _AppContent(),
      ),
    );
  }

  /// Build provider tree
  ///
  /// Provider hierarchy:
  /// 1. App-level (AppProvider, ThemeProvider, SettingsProvider)
  /// 2. Feature-level (Bookshelf, BookSource, Search, Sync)
  /// 3. Reading (ReadConfig, ReadBook, ReadingConfig)
  /// 4. Supporting (BookGroup, ReplaceRule, TTS)
  List<SingleChildWidget> _buildProviders() {
    return [
      // === App-level providers ===
      // Must be initialized first as other providers may depend on them
      ChangeNotifierProvider(
        create: (_) => AppProvider()..initialize(),
        lazy: false,
      ),

      ChangeNotifierProvider(
        create: (_) => ThemeProvider()..initialize(),
        lazy: false,
      ),

      ChangeNotifierProvider(
        create: (_) =>
            SettingsProvider(settingsService: SettingsService(prefs))
              ..initialize(),
        lazy: false,
      ),

      ChangeNotifierProvider(
        // Add LocaleManager
        create: (_) => LocaleManager(prefs)..initialize(),
        lazy: false,
      ),

      // === Repositories ===
      Provider<DatabaseService>(create: (_) => DatabaseService(), lazy: false),
      Provider<BookRepository>(
        create: (context) =>
            BookRepository(databaseService: context.read<DatabaseService>()),
      ),
      Provider<SearchRepository>(
        create: (context) =>
            SearchRepository(databaseService: context.read<DatabaseService>()),
      ),
      Provider<BookSourceRepository>(
        create: (context) => BookSourceRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      // BookSourceService 必须在 BookContentApi 之前定义
      Provider<BookSourceService>(
        create: (context) => BookSourceService(
          context.read<BookSourceRepository>(),
          ruleAnalyzer: BookSourceRuleEngine.instance.ruleAnalyzer,
        ),
      ),
      Provider<BookContentApi>(
        create: (context) => BookContentApi(
          bookSourceRepository: context.read<BookSourceRepository>(),
          bookSourceService: context.read<BookSourceService>(),
        ),
      ),
      Provider<BookmarkRepository>(
        create: (context) => BookmarkRepository(
          databaseService: context.read<DatabaseService>(),
          bookRepository: context.read<BookRepository>(),
        ),
      ),
      Provider<TextAnnotationRepository>(
        create: (context) => TextAnnotationRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<ReadRecordRepository>(
        // Add ReadRecordRepository
        create: (context) => ReadRecordRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<ReadingStatsRepository>(
        // Add ReadingStatsRepository
        create: (context) => ReadingStatsRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<chapter_repo.ChapterRepository>(
        // Add ChapterRepository
        create: (context) => chapter_repo.ChapterRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<ChapterCacheRepository>(
        // Add ChapterCacheRepository for cache file management
        create: (context) => ChapterCacheRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<ChapterCacheService>(
        // Add ChapterCacheService
        create: (context) => ChapterCacheService(
          chapterRepository: context.read<chapter_repo.ChapterRepository>(),
        ),
      ),
      Provider<RssSourceRepository>(
        // Add RssSourceRepository for RSS subscription
        create: (_) => RssSourceRepository.instance,
      ),
      Provider<RuleSubscriptionRepository>(
        // Add RuleSubscriptionRepository
        create: (context) => RuleSubscriptionRepository(
          databaseService: context.read<DatabaseService>(),
        ),
      ),
      Provider<Dio>(
        // Add shared Dio instance for network requests
        create: (_) => Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 30),
            followRedirects: true,
          ),
        ),
      ),

      // === Services ===
      Provider<PreloadManager>(
        create: (context) {
          final manager = PreloadManager(
            chapterRepository: context.read<chapter_repo.ChapterRepository>(),
            bookRepository: context.read<BookRepository>(),
            chapterCacheService: context.read<ChapterCacheService>(),
            battery: Battery(),
            connectivity: Connectivity(),
          );
          DownloadManager.configurePreloadManagerProvider(() => manager);
          return manager;
        },
      ),
      Provider<PreloadService>(
        create: (context) => context.read<PreloadManager>().preloadService,
      ),
      Provider<NotificationService>(create: (_) => NotificationService()),
      Provider<AnnotationService>(
        // Add AnnotationService
        create: (context) =>
            AnnotationService(databaseService: context.read<DatabaseService>()),
      ),
      Provider<BrowserService>(
        // Add BrowserService
        create: (context) =>
            BrowserService(databaseService: context.read<DatabaseService>()),
      ),
      Provider<file_import_service.ImportService>(
        create: (_) => file_import_service.ImportService(),
      ),
      Provider<FontLoaderService>.value(value: fontLoaderService),
      Provider<BookSourceExploreService>(
        // Add BookSourceExploreService
        create: (_) => BookSourceExploreService(),
      ),
      ProxyProvider4<
        BookRepository,
        BookSourceRepository,
        BookmarkRepository,
        TextAnnotationRepository,
        SyncDataExportService
      >(
        update:
            (_, bookRepo, bookSourceRepo, bookmarkRepo, annotationRepo, _) =>
                SyncDataExportService(
                  bookRepository: bookRepo,
                  bookmarkRepository: bookmarkRepo,
                  annotationRepository: annotationRepo,
                ),
      ),
      Provider<TxtParser>(
        // Provide TxtParser
        create: (_) => TxtParser(),
      ),
      Provider<EpubParser>(
        // Provide EpubParser
        create: (_) => EpubParser(),
      ),

      // === Feature providers ===
      // Core app features
      ChangeNotifierProvider(
        create: (context) =>
            PreloadProvider(preloadManager: context.read<PreloadManager>()),
      ),

      ChangeNotifierProvider(
        create: (_) => proxy.ProxyProvider()..initialize(),
        lazy: false,
      ),

      ChangeNotifierProvider(
        create: (context) =>
            BookshelfProvider(databaseService: context.read<DatabaseService>())
              ..initialize(),
      ),

      ChangeNotifierProvider(create: (_) => BookSourceProvider()),

      ChangeNotifierProvider(
        create: (context) => ExploreProvider(
          // Add ExploreProvider
          context.read<BookSourceRepository>(),
          context.read<BookSourceExploreService>(),
        ),
      ),

      ChangeNotifierProvider(
        create: (context) => RSSManagementProvider(
          // Add RSSManagementProvider
          databaseService: context.read<DatabaseService>(),
        ),
      ),

      ChangeNotifierProvider(
        create: (_) => RssReaderSettingsProvider()..initialize(),
        lazy: false,
      ),

      ChangeNotifierProvider(create: (_) => RssStarProvider()),

      // === RssSearchProvider ===
      // RSS 搜索 Provider，支持按源/分组搜索文章
      ChangeNotifierProvider(
        create: (context) => RssSearchProvider(
          repository: RssRepository(
            databaseService: context.read<DatabaseService>(),
          ),
        ),
      ),

      // === CacheProvider ===
      // 缓存管理Provider，管理章节缓存相关的状态和业务逻辑
      ChangeNotifierProvider(
        create: (context) =>
            CacheProvider(databaseService: context.read<DatabaseService>())
              ..initialize(),
      ),

      ChangeNotifierProvider(
        create: (context) => BookSearchProvider(
          bookSourceService: context.read<BookSourceService>(),
          bookSourceRepository: context.read<BookSourceRepository>(),
          bookRepository: context.read<BookRepository>(),
          searchRepository: context.read<SearchRepository>(),
          getSourceSettings: () => context.read<SettingsProvider>().source,
        ),
      ),

      // 添加 ChangeSourceProvider 用于换源功能
      ChangeNotifierProxyProvider6<
        BookRepository,
        BookSourceRepository,
        chapter_repo.ChapterRepository,
        ChapterCacheRepository,
        BookSourceService,
        SettingsProvider,
        ChangeSourceProvider
      >(
        create: (context) => ChangeSourceProvider(
          bookRepository: context.read<BookRepository>(),
          bookSourceRepository: context.read<BookSourceRepository>(),
          chapterRepository: context.read<chapter_repo.ChapterRepository>(),
          chapterCacheRepository: context.read<ChapterCacheRepository>(),
          bookSourceService: context.read<BookSourceService>(),
          getSourceSettings: () => context.read<SettingsProvider>().source,
        ),
        update:
            (
              _,
              bookRepo,
              sourceRepo,
              chapterRepo,
              chapterCacheRepo,
              sourceService,
              settingsProvider,
              provider,
            ) {
              return provider ??
                  ChangeSourceProvider(
                    bookRepository: bookRepo,
                    bookSourceRepository: sourceRepo,
                    chapterRepository: chapterRepo,
                    chapterCacheRepository: chapterCacheRepo,
                    bookSourceService: sourceService,
                    getSourceSettings: () => settingsProvider.source,
                  );
            },
      ),

      // SearchProvider 已移除，统一使用 BookSearchProvider
      ChangeNotifierProvider(
        lazy: false,
        create: (context) => SyncProvider(
          webDavService: WebDavService(),
          bookRepository: context.read<BookRepository>(),
          bookmarkRepository: context.read<BookmarkRepository>(),
          textAnnotationRepository: context.read<TextAnnotationRepository>(),
        )..initialize(),
      ),
      ChangeNotifierProvider(
        create: (context) =>
            WebDavSyncProvider(dataSync: context.read<SyncProvider>()),
      ),

      // === Book Source related providers ===
      ChangeNotifierProvider(create: (_) => BookSourceValidationProvider()),

      ChangeNotifierProvider(create: (_) => BookSourceImportExportProvider()),

      ChangeNotifierProvider(
        create: (context) => AnnotationProvider(
          annotationService: context.read<AnnotationService>(),
        ),
      ),

      ChangeNotifierProvider(
        create: (context) =>
            BrowserProvider(browserService: context.read<BrowserService>()),
      ),

      // === Import/Export providers ===
      ChangeNotifierProvider(
        // Modify BookImportProvider
        create: (context) => BookImportProvider(
          importService: context.read<file_import_service.ImportService>(),
          txtParser: context.read<TxtParser>(),
          epubParser: context.read<EpubParser>(),
          pdfParser: PdfParser(),
          bookRepository: context.read<BookRepository>(),
          chapterRepository: context.read<chapter_repo.ChapterRepository>(),
        ),
      ),

      // === Reading providers ===
      // ReadBookProvider is created per page, not at app level

      // === Supporting providers ===
      ChangeNotifierProvider(
        create: (context) =>
            BookGroupProvider(databaseService: context.read<DatabaseService>()),
      ),

      ChangeNotifierProvider(create: (_) => ReplaceRuleProvider()),

      ChangeNotifierProvider(create: (_) => TTSConfigProvider()),

      // === Web Service Provider ===
      ChangeNotifierProvider(create: (_) => WebServiceProvider()),

      // === Rule Subscription Provider ===
      ChangeNotifierProvider(
        create: (context) => RuleSubscriptionProvider(
          repository: context.read<RuleSubscriptionRepository>(),
          dio: context.read<Dio>(),
          bookSourceRepository: context.read<BookSourceRepository>(),
        )..loadSubscriptions(),
      ),

      // === Subscription Auto Update Service ===
      // Starts background auto-update for subscriptions
      Provider<SubscriptionAutoUpdateService>(
        create: (context) {
          return SubscriptionAutoUpdateService(
            dio: context.read<Dio>(),
            subscriptionRepository: context.read<RuleSubscriptionRepository>(),
            bookSourceRepository: context.read<BookSourceRepository>(),
          );
        },
        lazy: false,
        dispose: (_, service) => service.dispose(),
      ),
    ];
  }
}

/// App content widget
///
/// This widget rebuilds when theme or locale changes

// ...

class _AppContent extends StatefulWidget {
  const _AppContent();

  @override
  State<_AppContent> createState() => _AppContentState();
}

class _AppContentState extends State<_AppContent> {
  SettingsProvider? _settingsProvider;
  bool? _lastAutoUpdate;
  int? _lastAutoUpdateInterval;

  static const bool _bypassInitializationScreenForE2e = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );
  static const String _e2eLoginSourceUrl = String.fromEnvironment(
    'LEGADO_E2E_LOGIN_SOURCE_URL',
  );
  static const String _e2eLoginSourceName = String.fromEnvironment(
    'LEGADO_E2E_LOGIN_SOURCE_NAME',
  );
  static const bool _e2eOpenRssVideoReader = bool.fromEnvironment(
    'LEGADO_E2E_OPEN_RSS_VIDEO_READER',
    defaultValue: false,
  );
  static const bool _e2eOpenRssWebViewPlaybackReader = bool.fromEnvironment(
    'LEGADO_E2E_OPEN_RSS_WEBVIEW_PLAYBACK_READER',
    defaultValue: false,
  );
  static const String _e2eRssVideoUrl = String.fromEnvironment(
    'LEGADO_E2E_RSS_VIDEO_URL',
    defaultValue:
        'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4',
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(context.read<WebServiceProvider>().initialize());
      final settingsProvider = context.read<SettingsProvider>();
      _settingsProvider = settingsProvider;
      settingsProvider.addListener(_syncAutoUpdateSchedule);
      _syncAutoUpdateSchedule();
    });
  }

  void _syncAutoUpdateSchedule() {
    if (!mounted) return;
    final general = context.read<SettingsProvider>().general;
    if (_lastAutoUpdate == general.autoUpdateSubscription &&
        _lastAutoUpdateInterval == general.subscriptionUpdateInterval) {
      return;
    }
    _lastAutoUpdate = general.autoUpdateSubscription;
    _lastAutoUpdateInterval = general.subscriptionUpdateInterval;
    try {
      final service = context.read<SubscriptionAutoUpdateService>();
      if (general.autoUpdateSubscription) {
        service.start(checkInterval: general.subscriptionUpdateInterval);
      } else {
        service.stop();
      }
    } catch (_) {
      // 服务可能未注册（例如独立测试 Widget）。
    }
  }

  @override
  void dispose() {
    _settingsProvider?.removeListener(_syncAutoUpdateSchedule);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watch providers that affect app-wide configuration
    final appProvider = context.watch<AppProvider>();
    final themeProvider = context.watch<ThemeProvider>();
    final settingsProvider = context.watch<SettingsProvider>();
    final localeManager = context.watch<LocaleManager>(); // Watch LocaleManager
    final interfaceSettings = settingsProvider.interface;
    final lightTheme = applyE2eThemeOverrides(
      themeProvider.lightThemeData,
      isE2eMode: LegadoApp._isE2eMode,
    );
    final darkTheme = applyE2eThemeOverrides(
      themeProvider.darkThemeData,
      isE2eMode: LegadoApp._isE2eMode,
    );

    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      // 全局 ScaffoldMessengerKey，用于在路由切换时清除 SnackBar
      scaffoldMessengerKey: globalScaffoldMessengerKey,

      // Theme configuration - 使用 ThemeProvider 统一管理主题模式
      themeMode: themeProvider.themeMode,
      theme: lightTheme,
      darkTheme: darkTheme,

      // Locale configuration
      locale: localeManager.getEffectiveLocale(
        null,
      ), // Pass null since we don't need context anymore
      supportedLocales:
          LocaleHelper.getSupportedLocales(), // Use supported locales
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],

      // Router configuration
      routerConfig: AppRouterConfig.router,

      // EasyLoading configuration
      builder: EasyLoading.init(
        builder: (context, child) {
          // 应用状态栏/导航栏设置
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final overlayStyle = SystemUiOverlayStyle(
            // 透明状态栏设置
            statusBarColor: interfaceSettings.transparentStatusBar
                ? Colors.transparent
                : null,
            statusBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            statusBarBrightness: isDark ? Brightness.dark : Brightness.light,
            // 沉浸式导航栏设置
            systemNavigationBarColor: interfaceSettings.immNavigationBar
                ? Colors.transparent
                : Theme.of(context).scaffoldBackgroundColor,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarContrastEnforced: false,
          );

          return AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayStyle,
            child: AppStartupStateGate(
              appProvider: appProvider,
              bypassInitializationScreen: _bypassInitializationScreenForE2e,
              child: child ?? const SizedBox(),
            ),
          );
        },
      ),
    );
  }
}

@visibleForTesting
class AppStartupStateGate extends StatelessWidget {
  const AppStartupStateGate({
    super.key,
    required this.appProvider,
    required this.bypassInitializationScreen,
    required this.child,
  });

  final AppProvider appProvider;
  final bool bypassInitializationScreen;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    // 错误态必须优先于“初始化中”，否则 AppProvider 初始化失败后
    // appState 不会进入 running，界面会被无限 Initializing... 遮住。
    if (appProvider.error != null) {
      return _ErrorScreen(error: appProvider.error!);
    }

    if (!appProvider.isInitialized && !bypassInitializationScreen) {
      return const _InitializationScreen();
    }

    final media = MediaQuery.of(context);
    var safeMedia = media;
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      final display = View.of(context).display;
      final screen = display.size / display.devicePixelRatio;
      // iPadOS window controls can overlay the first 44 points below the
      // status bar. Keep the same widget tree when resizing to full screen.
      if (screen.shortestSide >= 600 &&
          (media.size.shortestSide < screen.shortestSide - 1 ||
              media.size.longestSide < screen.longestSide - 1)) {
        final minimum = media.viewPadding.top < 76 ? 76.0 : media.viewPadding.top;
        safeMedia = media.copyWith(
          padding: media.padding.copyWith(top: minimum),
          viewPadding: media.viewPadding.copyWith(top: minimum),
        );
      }
    }
    return _E2eStartupNavigationGate(
      enabled: LegadoApp._isE2eMode,
      loginSourceUrl: _AppContentState._e2eLoginSourceUrl,
      loginSourceName: _AppContentState._e2eLoginSourceName,
      openRssVideoReader: _AppContentState._e2eOpenRssVideoReader,
      openRssWebViewPlaybackReader:
          _AppContentState._e2eOpenRssWebViewPlaybackReader,
      rssVideoUrl: _AppContentState._e2eRssVideoUrl,
      child: MediaQuery(data: safeMedia, child: child),
    );
  }
}

class _E2eStartupNavigationGate extends StatefulWidget {
  const _E2eStartupNavigationGate({
    required this.enabled,
    required this.loginSourceUrl,
    required this.loginSourceName,
    required this.openRssVideoReader,
    required this.rssVideoUrl,
    required this.openRssWebViewPlaybackReader,
    required this.child,
  });

  final bool enabled;
  final String loginSourceUrl;
  final String loginSourceName;
  final bool openRssVideoReader;
  final String rssVideoUrl;
  final bool openRssWebViewPlaybackReader;
  final Widget child;

  @override
  State<_E2eStartupNavigationGate> createState() =>
      _E2eStartupNavigationGateState();
}

class _E2eStartupNavigationGateState extends State<_E2eStartupNavigationGate> {
  bool _navigationScheduled = false;
  bool _navigationCompleted = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scheduleStartupNavigation();
  }

  void _scheduleStartupNavigation() {
    if (!widget.enabled ||
        _navigationScheduled ||
        _navigationCompleted ||
        (!widget.openRssVideoReader &&
            !widget.openRssWebViewPlaybackReader &&
            widget.loginSourceUrl.isEmpty &&
            widget.loginSourceName.isEmpty)) {
      return;
    }

    _navigationScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _navigationScheduled = false;
      if (!mounted || _navigationCompleted) return;

      if (widget.openRssVideoReader) {
        _navigationCompleted = true;
        _openRssVideoReader();
        return;
      }

      if (widget.openRssWebViewPlaybackReader) {
        _navigationCompleted = true;
        _openRssWebViewPlaybackReader();
        return;
      }

      final repo = context.read<BookSourceRepository>();
      BookSource? source;
      if (kDebugMode) {
        debugPrint(
          '[E2E_GATE] schedule login navigation url="${widget.loginSourceUrl}" '
          'name="${widget.loginSourceName}"',
        );
      }

      final targetUrl = widget.loginSourceUrl.trim();
      if (targetUrl.isNotEmpty) {
        source = await repo.getBookSourceByUrl(targetUrl);
        if (kDebugMode) {
          debugPrint('[E2E_GATE] lookup by url -> ${source?.bookSourceName}');
        }
      }

      final targetName = widget.loginSourceName.trim();
      if (source == null && targetName.isNotEmpty) {
        final allSources = await repo.getAllBookSources();
        final matches = allSources
            .where((candidate) => candidate.bookSourceName == targetName)
            .toList();
        source = matches.cast<BookSource?>().firstWhere(
          (candidate) =>
              candidate?.loginUrl != null &&
              candidate!.loginUrl!.trim().isNotEmpty,
          orElse: () => matches.isNotEmpty ? matches.first : null,
        );
        if (kDebugMode) {
          final loginCapable = matches
              .where(
                (candidate) =>
                    candidate.loginUrl != null &&
                    candidate.loginUrl!.trim().isNotEmpty,
              )
              .length;
          debugPrint(
            '[E2E_GATE] lookup by name -> ${source?.bookSourceUrl} '
            '(matches=${matches.length}, loginCapable=$loginCapable)',
          );
        }
      }

      if (!mounted ||
          source == null ||
          source.loginUrl == null ||
          source.loginUrl!.trim().isEmpty) {
        if (kDebugMode) {
          debugPrint(
            '[E2E_GATE] skip navigation mounted=$mounted '
            'source=${source?.bookSourceName} loginUrl=${source?.loginUrl}',
          );
        }
        return;
      }

      _navigationCompleted = true;
      if (kDebugMode) {
        debugPrint(
          '[E2E_GATE] navigating to source login for ${source.bookSourceName}',
        );
      }
      AppRouterConfig.router.push(
        AppRouter.sourceLogin,
        extra: {
          'loginUrl': source.loginUrl,
          'baseUrl': source.bookSourceUrl,
          'source': source,
        },
      );
    });
  }

  void _openRssVideoReader() {
    final videoUrl = widget.rssVideoUrl.trim().isNotEmpty
        ? widget.rssVideoUrl.trim()
        : 'https://flutter.github.io/assets-for-api-docs/assets/videos/bee.mp4';
    final source = RssSource(
      sourceUrl: 'https://example.test/rss-video',
      sourceName: 'RSS 视频实机测试',
      contentRenderMode: ContentRenderMode.native,
    );
    final article = RssArticle(
      origin: source.sourceUrl,
      sort: '视频',
      title: 'RSS 视频实机样例',
      link: videoUrl,
      description:
          '<article>'
          '<h1>RSS 视频实机样例</h1>'
          '<p>这是一段来自 RSS description 的 HTML 正文，用来验证阅读页不会再把 HTML 标签当作普通源码展示。'
          '它模拟 Legado ruleDescription 直接产出可渲染内容的语义，并保留足够长的正文，避免阅读器在启动后立刻尝试二次抓取完整正文。'
          '测试通过时，页面应显示正文文本、媒体识别卡片，以及原生播放和网页播放入口。'
          '这条路径只在 E2E 模式下通过 dart-define 启用，不进入普通用户的正式导航。</p>'
          '<video src="$videoUrl" controls></video>'
          '</article>',
    );

    if (kDebugMode) {
      debugPrint('[E2E_GATE] navigating to RSS video reader sample');
    }
    AppRouterConfig.router.push(
      AppRouter.rssArticleReader,
      extra: {'source': source, 'article': article},
    );
  }

  void _openRssWebViewPlaybackReader() {
    const source = RssSource(
      sourceUrl: 'https://example.test/rss-webview-playback',
      sourceName: 'RSS WebView 播放页实机测试',
      contentRenderMode: ContentRenderMode.native,
      enableJs: true,
    );
    const article = RssArticle(
      origin: 'https://example.test/rss-webview-playback',
      sort: '视频',
      title: 'RSS WebView 播放页实机样例',
      link: 'https://example.test/rss-webview-playback/post/1',
      content: '''
<!DOCTYPE html>
<html>
<head>
  <meta name="viewport" content="width=device-width">
  <script>window.player = {url: "https://cdn.example.com/index.m3u8"};</script>
</head>
<body>
  <div id="MacPlayer"><iframe src="https://player.example.com/embed?id=1"></iframe></div>
</body>
</html>
''',
    );

    if (kDebugMode) {
      debugPrint('[E2E_GATE] navigating to RSS WebView playback reader sample');
    }
    AppRouterConfig.router.push(
      AppRouter.rssArticleReader,
      extra: {'source': source, 'article': article},
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

ThemeData applyE2eThemeOverrides(ThemeData theme, {required bool isE2eMode}) {
  if (!isE2eMode) {
    return theme;
  }

  return theme.copyWith(pageTransitionsTheme: noAnimationPageTransitionsTheme);
}

const PageTransitionsTheme noAnimationPageTransitionsTheme =
    PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.iOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.macOS: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.windows: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.linux: NoAnimationPageTransitionsBuilder(),
        TargetPlatform.fuchsia: NoAnimationPageTransitionsBuilder(),
      },
    );

class NoAnimationPageTransitionsBuilder extends PageTransitionsBuilder {
  const NoAnimationPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

/// Initialization screen shown during app startup
class _InitializationScreen extends StatelessWidget {
  const _InitializationScreen();

  @override
  Widget build(BuildContext context) {
    final appProvider = context.watch<AppProvider>();

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultLight),
      darkTheme: ThemeBuilderService.buildThemeData(ThemePresets.defaultDark),
      home: Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 24),
              Text(
                appProvider.loadingMessage ?? 'Initializing...',
                style: const TextStyle(fontSize: 16),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Error screen shown when initialization fails
class _ErrorScreen extends StatelessWidget {
  final String error;

  const _ErrorScreen({required this.error});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeBuilderService.buildThemeData(ThemePresets.defaultLight),
      darkTheme: ThemeBuilderService.buildThemeData(ThemePresets.defaultDark),
      home: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.error_outline, size: 32),
                const SizedBox(height: 24),
                const Text(
                  '初始化失败',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 16),
                Text(
                  error,
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 16),
                ),
                const SizedBox(height: 32),
                FilledButton(
                  onPressed: () {
                    AppRestart.restart(reason: 'app_init_error_retry');
                  },
                  child: const Text('重试'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
