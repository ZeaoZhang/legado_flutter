import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/bookshelf/bookshelf_main_page.dart';
import 'package:legado_ios/pages/book/explore/explore_main_page.dart';
import 'package:legado_ios/pages/rss/rss_main_page.dart';
import 'package:legado_ios/pages/my/my_main_page.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

/// 主屏幕
/// 使用 iOS 风格 TabBar
class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final _tabController = CupertinoTabController();
  DateTime? _lastRouterPopAt;
  DateTime? _lastBackPressTime;

  final List<_TabItem> _tabItems = const [
    _TabItem(
      icon: CupertinoIcons.book,
      activeIcon: CupertinoIcons.book_fill,
      label: '书架',
    ),
    _TabItem(
      icon: CupertinoIcons.compass,
      activeIcon: CupertinoIcons.compass_fill,
      label: '发现',
    ),
    _TabItem(
      icon: CupertinoIcons.antenna_radiowaves_left_right,
      activeIcon: CupertinoIcons.antenna_radiowaves_left_right,
      label: '订阅',
    ),
    _TabItem(
      icon: CupertinoIcons.person,
      activeIcon: CupertinoIcons.person_fill,
      label: '我的',
    ),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // CupertinoTabBar.currentIndex only seeds the scaffold's internal
    // controller. Back and goHome must also switch the already mounted view.
    _tabController.index = Provider.of<AppProvider>(
      context,
    ).currentMainTabIndex;
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;
    final currentIndex = _tabController.index;
    Color tabColor(Color color) => ReaderChromePalette.ensureContrast(
      color,
      tokens.secondaryBackground,
      minimumRatio: 4.5,
    );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        final now = DateTime.now();
        final lastRouterPopAt = _lastRouterPopAt;
        if (lastRouterPopAt != null &&
            now.difference(lastRouterPopAt) <
                const Duration(milliseconds: 350)) {
          return;
        }

        // 优先让 GoRouter 处理 pushed 页面的 pop。
        // iOS 连续返回手势可能在同一次手势内继续触发根页 pop，记录时间防止穿透到 tab 重置逻辑。
        final router = GoRouter.of(context);
        if (router.canPop()) {
          _lastRouterPopAt = now;
          router.pop();
          return;
        }
        _onWillPop(context, currentIndex);
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          final platform = defaultTargetPlatform;
          final showSidebar =
              constraints.maxWidth >= 1000 && constraints.maxHeight >= 420;
          final onSelect = context.read<AppProvider>().setCurrentMainTabIndex;
          final destinations = _tabItems
              .map(
                (item) => BottomNavigationBarItem(
                  icon: ExcludeSemantics(child: Icon(item.icon)),
                  activeIcon: ExcludeSemantics(child: Icon(item.activeIcon)),
                  label: item.label,
                  tooltip: item.label,
                ),
              )
              .toList(growable: false);
          // CupertinoTabScaffold deliberately disables scaling in its tab
          // region. Size the actual label and bar from the parent's preference
          // so large text remains visible without changing navigation stacks.
          final cupertinoTheme = CupertinoTheme.of(context);
          final tabLabel = cupertinoTheme.textTheme.tabLabelTextStyle;
          final tabTextSize = MediaQuery.textScalerOf(context)
              .scale(12)
              .clamp(
                12.0,
                (constraints.maxWidth / _tabItems.length - 10).clamp(
                      24.0,
                      80.0,
                    ) /
                    2,
              )
              .toDouble();
          final isApple =
              platform == TargetPlatform.macOS ||
              platform == TargetPlatform.iOS;
          final keys = [
            LogicalKeyboardKey.digit1,
            LogicalKeyboardKey.digit2,
            LogicalKeyboardKey.digit3,
            LogicalKeyboardKey.digit4,
          ];

          return CallbackShortcuts(
            bindings: showSidebar
                ? {
                    for (var index = 0; index < keys.length; index++)
                      SingleActivator(
                        keys[index],
                        meta: isApple,
                        control: !isApple,
                      ): () =>
                          onSelect(index),
                  }
                : const {},
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showSidebar)
                  _MainSidebar(
                    items: _tabItems,
                    currentIndex: currentIndex,
                    onSelected: onSelect,
                  )
                else
                  const SizedBox.shrink(),
                Expanded(
                  child: CupertinoTheme(
                    data: cupertinoTheme.copyWith(
                      textTheme: cupertinoTheme.textTheme.copyWith(
                        tabLabelTextStyle: tabLabel.copyWith(
                          fontSize: tabTextSize,
                        ),
                      ),
                    ),
                    child: CupertinoTabScaffold(
                      controller: _tabController,
                      backgroundColor: backgroundColor,
                      tabBar: showSidebar
                          ? _SidebarTabBar(items: destinations)
                          : CupertinoTabBar(
                              currentIndex: currentIndex,
                              onTap: onSelect,
                              backgroundColor: tokens.secondaryBackground,
                              height: 52 + (tabTextSize - 12) * 1.4,
                              iconSize: 22,
                              border: Border(
                                top: BorderSide(
                                  color: tokens.separator,
                                  width: 0.5,
                                ),
                              ),
                              activeColor: tabColor(tokens.primary),
                              inactiveColor: tabColor(
                                Theme.of(context).colorScheme.onSurfaceVariant,
                              ),
                              items: destinations,
                            ),
                      tabBuilder: (context, index) =>
                          CupertinoTabView(builder: (_) => _pageForTab(index)),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _pageForTab(int index) => switch (index) {
    1 => const ExploreMainPage(),
    2 => const RssMainPage(),
    3 => const MyMainPage(),
    _ => const BookshelfMainPage(),
  };

  void _onWillPop(BuildContext context, int currentIndex) {
    if (currentIndex != 0) {
      context.read<AppProvider>().setCurrentMainTabIndex(0);
      return;
    }

    // 当前标签的 NavigatorPopHandler 会先关闭多选，根页不再提示退出。
    if (context.read<BookshelfProvider?>()?.isSelecting == true) return;
    final now = DateTime.now();
    if (_lastBackPressTime == null ||
        now.difference(_lastBackPressTime!) > const Duration(seconds: 2)) {
      _lastBackPressTime = now;

      // 使用 iOS 风格提示
      showCupertinoDialog(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) {
          Future.delayed(const Duration(seconds: 2), () {
            if (dialogContext.mounted && Navigator.of(dialogContext).canPop()) {
              Navigator.of(dialogContext).pop();
            }
          });
          return Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '再按一次退出应用',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  decoration: TextDecoration.none,
                  fontWeight: FontWeight.normal,
                ),
              ),
            ),
          );
        },
      );
      return;
    }
  }
}

/// Keep CupertinoTabScaffold's cached navigation stacks when the visible
/// destination control changes between the sidebar and bottom tabs.
class _SidebarTabBar extends CupertinoTabBar {
  const _SidebarTabBar({required super.items}) : super(height: 0);

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();

  @override
  CupertinoTabBar copyWith({
    Key? key,
    List<BottomNavigationBarItem>? items,
    Color? backgroundColor,
    Color? activeColor,
    Color? inactiveColor,
    double? iconSize,
    double? height,
    Border? border,
    int? currentIndex,
    ValueChanged<int>? onTap,
  }) => _SidebarTabBar(items: items ?? this.items);
}

class _MainSidebar extends StatelessWidget {
  const _MainSidebar({
    required this.items,
    required this.currentIndex,
    required this.onSelected,
  });

  final List<_TabItem> items;
  final int currentIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppColorTokens.of(context);
    final width = MediaQuery.textScalerOf(context).scale(17) >= 26
        ? 216.0
        : 184.0;
    return SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: BorderDirectional(
            end: BorderSide(color: tokens.separator, width: 0.5),
          ),
        ),
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 0.5),
          child: Material(
            color: tokens.secondaryBackground,
            child: SafeArea(
              right: false,
              child: FocusTraversalGroup(
                child: ListView(
                  padding: const EdgeInsets.all(AppSpacing.sm),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 14, 12, 12),
                      child: Semantics(
                        header: true,
                        child: Text(
                          'Legado',
                          style: theme.textTheme.titleMedium,
                        ),
                      ),
                    ),
                    for (var index = 0; index < items.length; index++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: AppSpacing.xs),
                        child: Semantics(
                          selected: index == currentIndex,
                          child: TextButton(
                            onPressed: () => onSelected(index),
                            style: TextButton.styleFrom(
                              alignment: AlignmentDirectional.centerStart,
                              backgroundColor: index == currentIndex
                                  ? tokens.systemGray5
                                  : null,
                              foregroundColor: ReaderChromePalette.ensureContrast(
                                index == currentIndex
                                    ? tokens.primary
                                    : theme.colorScheme.onSurface,
                                index == currentIndex
                                    ? tokens.systemGray5
                                    : tokens.secondaryBackground,
                                minimumRatio: 4.5,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 10,
                              ),
                            ),
                            child: Row(
                              children: [
                                ExcludeSemantics(
                                  child: Icon(
                                    index == currentIndex
                                        ? items[index].activeIcon
                                        : items[index].icon,
                                    size: 20,
                                  ),
                                ),
                                const SizedBox(width: AppSpacing.sm),
                                Expanded(child: Text(items[index].label)),
                              ],
                            ),
                          ),
                        ),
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

class _TabItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const _TabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
