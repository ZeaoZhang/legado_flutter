import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_input.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/explore_kind.dart';
import 'package:legado_ios/models/dict_rule.dart';
import 'package:legado_ios/pages/main/main_screen.dart';
import 'package:legado_ios/pages/welcome/welcome_page.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/pages/import/book_import_screen.dart';
import 'package:legado_ios/pages/file_management/file_management_screen.dart';
import 'package:legado_ios/pages/sync/sync_log_page.dart';
import 'package:legado_ios/pages/sync/sync_settings_page.dart' as webdav_sync;
import 'package:legado_ios/pages/dict/dict_rule_list_page.dart';
import 'package:legado_ios/pages/dict/dict_rule_edit_page.dart';
import 'package:legado_ios/pages/dict/dict_query_history_page.dart';
import 'package:legado_ios/pages/qrcode/qrcode_generator_page.dart';
import 'package:legado_ios/pages/qrcode/qrcode_scanner_page.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/pages/login/universal_login_page.dart';
import 'package:legado_ios/pages/book/explore/explore_source_page.dart';
import 'package:legado_ios/pages/book/explore/explore_result_page.dart';

/// 其他路由
List<RouteBase> getMiscRoutes() {
  return [
    GoRoute(
      path: AppRouter.home,
      name: 'home',
      builder: (context, state) => const MainScreen(),
    ),
    GoRoute(
      path: AppRouter.welcome,
      name: 'welcome',
      builder: (context, state) => const WelcomePage(),
    ),
    GoRoute(
      path: AppRouter.bookshelf,
      name: 'bookshelf',
      builder: (context, state) => const BookshelfMainPage(standalone: true),
    ),
    GoRoute(
      path: AppRouter.import,
      name: 'import',
      builder: (context, state) => const BookImportScreen(),
    ),
    GoRoute(
      path: AppRouter.fileManagement,
      name: 'fileManagement',
      builder: (context, state) => const FileManagementScreen(),
    ),
    GoRoute(
      path: AppRouter.syncLog,
      name: 'syncLog',
      builder: (context, state) => const SyncLogPage(),
    ),
    GoRoute(
      path: AppRouter.syncSettings,
      name: 'syncSettings',
      builder: (context, state) => const webdav_sync.SyncSettingsPage(),
    ),
    GoRoute(
      path: AppRouter.dictRuleList,
      name: 'dictRuleList',
      builder: (context, state) => const DictRuleListPage(),
    ),
    GoRoute(
      path: AppRouter.dictRuleEdit,
      name: 'dictRuleEdit',
      builder: (context, state) {
        final extra = state.extra;
        final dictRule = decodeRouteExtra(extra, DictRule.fromJson);
        if (extra != null && dictRule == null) {
          return const InvalidRouteInputPage('字典规则', '无法读取字典规则');
        }
        return DictRuleEditPage(dictRule: dictRule);
      },
    ),
    GoRoute(
      path: AppRouter.dictQueryHistory,
      name: 'dictQueryHistory',
      builder: (context, state) => const DictQueryHistoryPage(),
    ),
    GoRoute(
      path: AppRouter.qrcodeGenerator,
      name: 'qrcodeGenerator',
      builder: (context, state) {
        final extra = state.extra;
        final content = extra is Map<String, dynamic> ? extra['content'] : null;
        final title = extra is Map<String, dynamic> ? extra['title'] : null;
        final type = extra is Map<String, dynamic> ? extra['type'] : null;
        if (content is! String ||
            content.isEmpty ||
            (title != null && title is! String) ||
            (type != null && type is! QRCodeType)) {
          return const InvalidRouteInputPage('二维码', '缺少有效的二维码内容');
        }
        return QRCodeGeneratorPage(
          content: content,
          title: title is String ? title : '二维码',
          type: type is QRCodeType ? type : null,
        );
      },
    ),
    GoRoute(
      path: AppRouter.qrcodeScanner,
      name: 'qrcodeScanner',
      builder: (context, state) => const QRCodeScannerPage(),
    ),
    GoRoute(
      path: AppRouter.universalLogin,
      name: 'universalLogin',
      builder: (context, state) {
        final bookSource = decodeRouteExtra(state.extra, BookSource.fromJson);
        if (bookSource == null || bookSource.bookSourceUrl.trim().isEmpty) {
          return const InvalidRouteInputPage('登录', '缺少有效的书源');
        }
        return UniversalLoginPage(bookSource: bookSource);
      },
    ),
    GoRoute(
      path: AppRouter.exploreSource,
      name: 'exploreSource',
      builder: (context, state) {
        final source = decodeRouteExtra(state.extra, BookSource.fromJson);
        if (source == null || source.bookSourceUrl.trim().isEmpty) {
          return const InvalidRouteInputPage('发现', '缺少有效的书源');
        }
        return ExploreSourcePage(source: source);
      },
    ),
    GoRoute(
      path: AppRouter.exploreResult,
      name: 'exploreResult',
      builder: (context, state) {
        final extra = state.extra;
        final source = decodeRouteExtra(
          extra is Map<String, dynamic> ? extra['source'] : null,
          BookSource.fromJson,
        );
        final rule = decodeRouteExtra(
          extra is Map<String, dynamic> ? extra['rule'] : null,
          ExploreKind.fromJson,
        );
        if (source == null ||
            source.bookSourceUrl.trim().isEmpty ||
            rule == null) {
          return const InvalidRouteInputPage('发现结果', '缺少有效的书源或发现规则');
        }
        return ExploreResultPage(source: source, rule: rule);
      },
    ),
  ];
}
