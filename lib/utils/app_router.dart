import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/web/webview_overlay_manager.dart';
import 'package:legado_ios/utils/snackbar_route_observer.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/routes/book_routes.dart';
import 'package:legado_ios/utils/routes/source_routes.dart';
import 'package:legado_ios/utils/routes/rss_routes.dart';
import 'package:legado_ios/utils/routes/settings_routes.dart';
import 'package:legado_ios/utils/routes/misc_routes.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

// 重新导出路由常量和导航扩展，保持向后兼容
export 'package:legado_ios/utils/routes/route_constants.dart';
export 'package:legado_ios/utils/navigation_extensions.dart';

/// GoRouter 配置入口
///
/// 路由定义已拆分到以下模块文件：
/// - [route_constants.dart] 路由常量
/// - [book_routes.dart] 书籍相关路由
/// - [source_routes.dart] 书源相关路由
/// - [rss_routes.dart] RSS 相关路由
/// - [settings_routes.dart] 设置相关路由
/// - [misc_routes.dart] 其他路由
/// - [navigation_extensions.dart] 导航扩展方法
class AppRouterConfig {
  static const String _initialRouteOverride = String.fromEnvironment(
    'LEGADO_INITIAL_ROUTE',
  );

  static final GoRouter router = GoRouter(
    // 全局 navigatorKey，供 WebViewOverlayManager 访问 Navigator context
    navigatorKey: WebViewOverlayManager.navigatorKey,
    initialLocation: _initialRouteOverride.isNotEmpty
        ? _initialRouteOverride
        : AppRouter.home,
    debugLogDiagnostics: true,
    // 添加路由观察器，在页面切换时自动清除 SnackBar
    observers: [SnackBarRouteObserver()],
    redirect: (BuildContext context, GoRouterState state) async {
      // Check if user has completed onboarding
      final prefs = await SharedPreferences.getInstance();
      final onboardingCompleted =
          prefs.getBool('onboarding_completed') ?? false;

      // If onboarding not completed and not already on welcome page, redirect to welcome
      if (!onboardingCompleted && state.uri.path != AppRouter.welcome) {
        return AppRouter.welcome;
      }

      // If onboarding completed and on welcome page, redirect to home
      if (onboardingCompleted && state.uri.path == AppRouter.welcome) {
        return AppRouter.home;
      }

      return null; // No redirect needed
    },
    routes: [
      ...getMiscRoutes(),
      ...getBookRoutes(),
      ...getSourceRoutes(),
      ...getRssRoutes(),
      ...getSettingsRoutes(),
    ],
    errorBuilder: (context, state) => Scaffold(
      appBar: AppBar(title: const Text('页面不存在')),
      body: IOSEmptyState(
        icon: Icons.link_off_outlined,
        title: '无法打开此页面',
        subtitle: state.uri.path,
        buttonText: '返回首页',
        onButtonPressed: () => context.go(AppRouter.home),
      ),
    ),
  );
}
