import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/models/source_login_result.dart';
import 'package:legado_ios/pages/source/source_list_screen.dart';
import 'package:legado_ios/pages/source/source_edit_screen.dart';
import 'package:legado_ios/pages/source/debug/book_source_debug_page.dart';
import 'package:legado_ios/pages/source/validation/book_source_validation_page.dart';
import 'package:legado_ios/pages/source/import_export/book_source_import_export_page.dart';
import 'package:legado_ios/pages/source/subscription/rule_subscription_page.dart';
import 'package:legado_ios/pages/source/login/source_login_page.dart';
import 'package:legado_ios/pages/source/ai/ai_source_analysis_page.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 书源相关路由
List<RouteBase> getSourceRoutes() {
  return [
    GoRoute(
      path: AppRouter.sourceList,
      name: 'sourceList',
      builder: (context, state) => const SourceListScreen(),
      routes: [
        GoRoute(
          path: 'edit',
          name: 'sourceEdit',
          builder: (context, state) {
            final sourceUrl = state.uri.queryParameters['sourceUrl'];
            return SourceEditScreen(sourceUrl: sourceUrl);
          },
        ),
        GoRoute(
          path: 'debug',
          name: 'sourceDebug',
          builder: (context, state) {
            final extra = state.extra;
            if (extra is! BookSource) {
              return Scaffold(
                appBar: AppBar(title: const Text('调试书源')),
                body: const IOSEmptyState(
                  icon: Icons.source_outlined,
                  title: '缺少书源参数',
                ),
              );
            }
            return BookSourceDebugPage(source: extra);
          },
        ),
        GoRoute(
          path: 'validation',
          name: 'sourceValidation',
          builder: (context, state) {
            final extra = state.extra;
            if (extra is List<BookSource>) {
              return BookSourceValidationPage(sources: extra);
            }
            return const BookSourceValidationPage();
          },
        ),
        GoRoute(
          path: 'import-export',
          name: 'sourceImportExport',
          builder: (context, state) {
            final tab = state.uri.queryParameters['tab'];
            if (state.extra case (BookSearchOptions options, String keyword)) {
              return BookSourceImportExportPage(
                initialTab: tab,
                searchOptions: options,
                searchKeyword: keyword,
              );
            }
            return BookSourceImportExportPage(initialTab: tab);
          },
        ),
        GoRoute(
          path: 'subscription',
          name: 'ruleSubscription',
          builder: (context, state) => const RuleSubscriptionPage(),
        ),
        GoRoute(
          path: 'ai-analysis',
          name: 'aiSourceAnalysis',
          builder: (context, state) => const AiSourceAnalysisPage(),
        ),
      ],
    ),
    GoRoute(
      path: AppRouter.sourceLogin,
      name: 'sourceLogin',
      builder: (context, state) {
        final extra = state.extra;
        String? loginUrl;
        String? baseUrl;
        BookSource? source;
        SourceLoginAttempt? attempt;
        var forceWebView = false;

        if (extra is Map) {
          final map = extra.cast<Object?, Object?>();
          final dynamicLoginUrl = map['loginUrl'];
          final dynamicBaseUrl = map['baseUrl'];
          final dynamicSource = map['source'];
          attempt = map['attempt'] as SourceLoginAttempt?;
          forceWebView = map['forceWebView'] == true;

          loginUrl = dynamicLoginUrl?.toString();
          baseUrl = dynamicBaseUrl?.toString();
          if (dynamicSource is BookSource) {
            source = dynamicSource;
            loginUrl ??= source.loginUrl;
            baseUrl ??= source.bookSourceUrl;
          }
        } else if (extra is BookSource) {
          source = extra;
          loginUrl = source.loginUrl;
          baseUrl = source.bookSourceUrl;
        }

        if (loginUrl == null || loginUrl.trim().isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('登录')),
            body: const IOSEmptyState(
              icon: Icons.link_off_outlined,
              title: '缺少登录地址',
            ),
          );
        }

        return SourceLoginPage(
          loginUrl: loginUrl,
          baseUrl: baseUrl,
          source: source,
          attempt: attempt,
          forceWebView: forceWebView,
        );
      },
    ),
  ];
}
