import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/widgets/reading/reader_download_sheet.dart';
import 'package:legado_ios/models/reading/reader_typography_preset.dart';
import 'package:legado_ios/pages/book/changesource/widgets/change_source_panel.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/pages/reader/widgets/reading_guide.dart';
import 'package:legado_ios/pages/purchase/reading_presets_page.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/ui/theme/app_text_styles.dart';
import 'package:legado_ios/ui/utils/haptic_utils.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/services/font_loader_service.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';

/// 阅读器菜单组件
///
/// 设计理念：
/// - 参考 Apple Books 的极简设计，减少视觉干扰
/// - 使用随阅读纸色变化的不透明表面，保持文字对比度
/// - 触控区域 ≥44pt，符合 Apple HIG 规范
/// - 图标+文字组合，降低认知负担
enum _ReaderBottomPanel { none, settings, changeSource, readAloud, more }

enum _SettingsPage {
  home('排版'),
  paper('色纸'),
  presets('排版预设'),
  brightness('亮度'),
  spacing('字体与间距'),
  layout('页面与显示'),
  font('字体');

  const _SettingsPage(this.label);
  final String label;
  _SettingsPage get parent =>
      this == _SettingsPage.font ? _SettingsPage.spacing : _SettingsPage.home;
}

const double _readerChromeMaxWidth = 720;
const double _floatingActionSize = 44;
const double _floatingActionGap = 18;
const double _minimumFloatingActionGap = 4;
const double _floatingEdgeClearance = 6;
const double _minimumFloatingBand =
    _floatingActionSize * 2 +
    _minimumFloatingActionGap +
    _floatingEdgeClearance * 2;

// Decorative seams can be quieter than outlines on interactive controls.
Color _chromeHairline(ReaderChromePalette palette) =>
    Color.lerp(palette.surfaceColor, palette.borderColor, 0.38)!;

class ReaderMenuWidget extends StatefulWidget {
  const ReaderMenuWidget({
    super.key,
    required this.onClose,
    required this.onShowChapterList,
    required this.onConfigChanged,
    required this.onAddBookmark,
    required this.onSourceLogin,
    this.showPayAction = false,
    this.onReaderSourceChanged,
    this.onPayAction,
  });

  final VoidCallback onClose;
  final ValueChanged<Book>? onReaderSourceChanged;
  final VoidCallback onShowChapterList;
  final ValueChanged<ReadConfig> onConfigChanged;
  final FutureOr<void> Function() onAddBookmark;
  final Future<void> Function() onSourceLogin;
  final bool showPayAction;
  final VoidCallback? onPayAction;

  @override
  State<ReaderMenuWidget> createState() => _ReaderMenuWidgetState();
}

class _ReaderMenuWidgetState extends State<ReaderMenuWidget>
    with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _fadeAnimation;
  late Animation<Offset> _topSlideAnimation;
  late Animation<Offset> _bottomSlideAnimation;

  String? _loginSourceOrigin;
  Future<BookSource?>? _loginSourceFuture;

  _ReaderBottomPanel _activePanel = _ReaderBottomPanel.none;
  _SettingsPage _settingsPage = _SettingsPage.home;
  int _fontPage = 0;
  bool _showMaintenance = false;
  bool _clearingCache = false;
  bool _showAloudOptions = false;
  final _panelStorage = PageStorageBucket();
  final _settingsFocus = <_SettingsPage, FocusNode>{};
  final _maintenanceFocus = FocusNode();
  final _aloudOptionsFocus = FocusNode();

  FocusNode _settingsLinkFocus(_SettingsPage page) =>
      _settingsFocus.putIfAbsent(page, FocusNode.new);

  void _returnFocus(FocusNode? node) {
    if (node == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
  }

  ({ReadConfig config, ReadConfig? dayPaper, ReadConfig? nightPaper})?
  _settingsUndo;
  bool? _settingsUndoDark;
  Future<void> Function()? _settingsUndoBrightness;

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      duration: const Duration(milliseconds: 280),
      vsync: this,
    );

    _fadeAnimation = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeOut,
    );

    _topSlideAnimation =
        Tween<Offset>(begin: const Offset(0, -1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animationController,
            curve: Curves.easeOutCubic,
          ),
        );

    _bottomSlideAnimation =
        Tween<Offset>(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(
            parent: _animationController,
            curve: Curves.easeOutCubic,
          ),
        );

    _animationController.forward();
  }

  @override
  void dispose() {
    _animationController.dispose();
    for (final node in _settingsFocus.values) {
      node.dispose();
    }
    _maintenanceFocus.dispose();
    _aloudOptionsFocus.dispose();
    super.dispose();
  }

  Future<void> _dismiss(VoidCallback onDismissed) async {
    if (_animationController.status == AnimationStatus.reverse) return;
    if (!MediaQuery.disableAnimationsOf(context)) {
      await _animationController.reverse();
    }
    if (mounted) onDismissed();
  }

  void _handleClose() => unawaited(_dismiss(widget.onClose));

  void _handleBackToMain() => unawaited(
    _dismiss(() {
      final navigator = Navigator.of(context);
      if (navigator.canPop()) {
        navigator.pop();
        return;
      }
      if (context.canPop()) {
        context.pop();
        return;
      }
      context.go(AppRouter.home);
    }),
  );

  void _updateReadConfig(ReadConfig Function(ReadConfig latest) buildNext) {
    final provider = context.read<ReadBookProvider>();
    final current = provider.readConfig;
    final next = buildNext(current);
    if (identical(next, current)) return;
    if (_activePanel == _ReaderBottomPanel.settings && _settingsUndo == null) {
      final isDark = ReaderChromePalette.fromConfig(current).isDark;
      _settingsUndo = (
        config: current,
        dayPaper: isDark ? provider.papers.day : current,
        nightPaper: isDark ? current : provider.papers.night,
      );
    }
    widget.onConfigChanged(next);
    // The provider commits config synchronously, but only notifies the reader
    // once pagination and persistence finish. Keep the controls in sync meanwhile.
    if (mounted) setState(() {});
  }

  void _undoSettings(ReadBookProvider provider) {
    final undo = _settingsUndo;
    final dark = _settingsUndoDark;
    final brightness = _settingsUndoBrightness;
    setState(() {
      _settingsUndo = null;
      _settingsUndoDark = null;
      _settingsUndoBrightness = null;
    });
    if (undo != null) {
      provider.papers = (day: undo.dayPaper, night: undo.nightPaper);
      final paper = switch (dark) {
        true => undo.nightPaper ?? ReadConfig.darkConfig,
        false => undo.dayPaper ?? ReadConfig.defaultConfig,
        null => undo.config,
      };
      widget.onConfigChanged(
        identical(undo.config, paper)
            ? undo.config
            : _withPaper(undo.config, paper),
      );
    }
    if (brightness != null) unawaited(brightness());
  }

  ReadConfig _withPaper(ReadConfig config, ReadConfig paper) => config.copyWith(
    theme: paper.theme,
    bgColorHex: paper.bgColorHex ?? '#FFFFFFFF',
    textColorHex: paper.textColorHex ?? '#FF000000',
    backgroundImage: paper.backgroundImage,
    backgroundImageBlur: paper.backgroundImageBlur,
    backgroundImageOpacity: paper.backgroundImageOpacity,
  );

  void _rememberPaper(ReadBookProvider provider, bool isDark) {
    provider.papers = (
      day: isDark ? provider.papers.day : provider.readConfig,
      night: isDark ? provider.readConfig : provider.papers.night,
    );
  }

  void _toggleDayNight(ReadBookProvider provider, bool isDark) {
    final current = provider.readConfig;
    _rememberPaper(provider, isDark);
    final paper = isDark
        ? provider.papers.day ?? ReadConfig.defaultConfig
        : provider.papers.night ?? ReadConfig.darkConfig;
    // Undo restores both papers but keeps the last quick-switch destination.
    if (_settingsUndo != null) _settingsUndoDark = !isDark;
    widget.onConfigChanged(_withPaper(current, paper));
    if (mounted) setState(() {});
  }

  void _toggleBottomPanel(_ReaderBottomPanel panel) {
    final enter = _activePanel != panel;
    setState(() {
      _activePanel = enter ? panel : _ReaderBottomPanel.none;
      // The bottom tabs are entry points. A secondary page is restored only
      // when going Back within its own panel, never when changing tabs.
      _settingsPage = _SettingsPage.home;
      _showAloudOptions = false;
      _showMaintenance = false;
    });
    if (enter && panel == _ReaderBottomPanel.readAloud) {
      unawaited(context.read<ReadBookProvider>().refreshReadAloudTuning());
    }
  }

  void _backOneLevel() {
    if (_settingsPage != _SettingsPage.home) {
      final previous = _settingsPage;
      setState(() => _settingsPage = previous.parent);
      _returnFocus(_settingsFocus[previous]);
    } else if (_showAloudOptions) {
      setState(() => _showAloudOptions = false);
      _returnFocus(_aloudOptionsFocus);
    } else if (_showMaintenance) {
      setState(() => _showMaintenance = false);
      _returnFocus(_maintenanceFocus);
    } else if (_activePanel != _ReaderBottomPanel.none) {
      _toggleBottomPanel(_ReaderBottomPanel.none);
    } else {
      _handleClose();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop) _backOneLevel();
    },
    child: _buildMenu(context),
  );

  Widget _buildMenu(BuildContext context) {
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final provider = context.watch<ReadBookProvider>();
    final config = provider.readConfig;
    final palette = ReaderChromePalette.fromConfig(config);
    final mediaQuery = MediaQuery.of(context);
    final keyboardInset = mediaQuery.viewInsets.bottom;

    final isMainMenu = _activePanel == _ReaderBottomPanel.none;
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: _handleClose,
      child: FadeTransition(
        opacity: reducedMotion
            ? const AlwaysStoppedAnimation(1.0)
            : _fadeAnimation,
        child: ColoredBox(
          color: isMainMenu
              ? palette.scrimColor.withValues(alpha: palette.isDark ? .30 : .12)
              : palette.scrimColor,
          child: LayoutBuilder(
            builder: (context, viewport) {
              final availableHeight = viewport.maxHeight - keyboardInset;
              final showTopBar = isMainMenu || availableHeight >= 600;
              // With the keyboard or on compact displays, prioritize the source
              // results over a second toolbar; close returns to the quick actions.
              final showQuickActions =
                  _activePanel != _ReaderBottomPanel.changeSource ||
                  (availableHeight >= 620 &&
                      keyboardInset == 0 &&
                      mediaQuery.textScaler.scale(14) <= 21);
              return Column(
                children: [
                  if (showTopBar)
                    SlideTransition(
                      position: reducedMotion
                          ? const AlwaysStoppedAnimation(Offset.zero)
                          : _topSlideAnimation,
                      child: _buildTopBar(provider),
                    ),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: keyboardInset),
                      child: SafeArea(
                        top: !showTopBar,
                        minimum: const EdgeInsets.only(bottom: AppSpacing.sm),
                        child: SlideTransition(
                          position: reducedMotion
                              ? const AlwaysStoppedAnimation(Offset.zero)
                              : _bottomSlideAnimation,
                          child: Column(
                            children: [
                              Expanded(
                                child: _buildMenuAboveTray(
                                  provider,
                                  palette,
                                  isMainMenu: isMainMenu,
                                  allowShortcuts:
                                      showQuickActions &&
                                      keyboardInset == 0 &&
                                      (isMainMenu || availableHeight >= 620),
                                ),
                              ),
                              if (!isMainMenu && showQuickActions)
                                const SizedBox(height: AppSpacing.xs),
                              if (showQuickActions)
                                _buildQuickActions(
                                  provider,
                                  progress: isMainMenu
                                      ? _ReaderProgress(
                                          key: ObjectKey(provider.currentPages),
                                          provider: provider,
                                          showChapterTitle:
                                              viewport.maxHeight >= 420,
                                        )
                                      : null,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildMenuAboveTray(
    ReadBookProvider provider,
    ReaderChromePalette palette, {
    required bool isMainMenu,
    required bool allowShortcuts,
  }) {
    if (isMainMenu) {
      return allowShortcuts
          ? _buildCenteredFloatingShortcuts(provider, palette)
          : const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, space) {
        final showStack =
            allowShortcuts && space.maxHeight >= _minimumFloatingBand + 200;
        final defaultPanelHeight =
            _activePanel == _ReaderBottomPanel.changeSource ? 540.0 : 380.0;
        final panel = ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: showStack
                ? (space.maxHeight - _minimumFloatingBand).clamp(
                    0.0,
                    defaultPanelHeight,
                  )
                : space.maxHeight.clamp(0.0, defaultPanelHeight),
          ),
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: () {},
            child: _buildActiveBottomPanel(provider),
          ),
        );
        // 键盘升起时只移除快捷键，保留面板和输入焦点。
        return Column(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (showStack)
              Expanded(
                child: _buildCenteredFloatingShortcuts(provider, palette),
              ),
            panel,
          ],
        );
      },
    );
  }

  /// Center the pair in the available reading band, keeping its right inset
  /// aligned with the menu. The remaining space is not a hit target.
  Widget _buildCenteredFloatingShortcuts(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    return LayoutBuilder(
      builder: (context, band) {
        if (band.maxHeight < _minimumFloatingBand) {
          return const SizedBox.shrink();
        }
        final gap =
            (band.maxHeight -
                    _floatingActionSize * 2 -
                    _floatingEdgeClearance * 2)
                .clamp(_minimumFloatingActionGap, _floatingActionGap);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: _readerChromeMaxWidth),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Align(
                heightFactor: 1,
                alignment: Alignment.centerRight,
                child: Column(
                  key: const ValueKey('reader-menu-direct-actions'),
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ReaderFloatingAction(
                      key: const ValueKey('reader-menu-action-day-night'),
                      icon: palette.isDark
                          ? CupertinoIcons.sun_max
                          : CupertinoIcons.moon,
                      action: palette.isDark ? '切换日间模式' : '切换夜间模式',
                      status: palette.isDark ? '当前为夜间' : '当前为日间',
                      palette: palette,
                      onPressed: () =>
                          _toggleDayNight(provider, palette.isDark),
                    ),
                    SizedBox(height: gap),
                    _PageBookmarkShortcut(
                      key: ValueKey((
                        provider,
                        provider.currentBook?.bookUrl,
                        provider.currentChapterIndex,
                        provider.currentPage?.textStart,
                      )),
                      provider: provider,
                      palette: palette,
                      onAdd: widget.onAddBookmark,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildActiveBottomPanel(ReadBookProvider provider) {
    switch (_activePanel) {
      case _ReaderBottomPanel.settings:
        return _buildSettingsPanel(provider.readConfig);
      case _ReaderBottomPanel.changeSource:
        return _buildChangeSourcePanel(provider);
      case _ReaderBottomPanel.readAloud:
        return _buildReadAloudPanel(provider);
      case _ReaderBottomPanel.more:
        return _buildMoreOptionsPanel(provider);
      case _ReaderBottomPanel.none:
        return const SizedBox.shrink();
    }
  }

  /// 顶部导航栏 - 极简设计
  Widget _buildTopBar(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);

    return GestureDetector(
      excludeFromSemantics: true,
      onTap: () {},
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            key: const ValueKey('reader-top-chrome'),
            constraints: const BoxConstraints(maxWidth: _readerChromeMaxWidth),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                decoration: BoxDecoration(
                  color: palette.surfaceColor,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: _chromeHairline(palette)),
                ),
                child: Row(
                  children: [
                    _MenuIconButton(
                      key: const ValueKey('reader-menu-back-button'),
                      icon: CupertinoIcons.chevron_back,
                      iconColor: palette.textColor,
                      backgroundColor: palette.mutedFillColor,
                      semanticLabel: '返回',
                      onTap: _handleBackToMain,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        provider.currentBook?.name ?? '阅读中',
                        style: AppTextStyles.title3.copyWith(
                          fontSize: 15,
                          color: palette.textColor,
                        ),
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    _MenuIconButton(
                      key: const ValueKey('reader-menu-close-button'),
                      icon: CupertinoIcons.xmark,
                      iconColor: palette.textColor,
                      backgroundColor: palette.mutedFillColor,
                      semanticLabel: '关闭菜单',
                      onTap: _handleClose,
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

  /// Chapter movement and frequent tools share one thumb-height control surface.
  Widget _buildQuickActions(ReadBookProvider provider, {Widget? progress}) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final core = [
      _QuickActionButton(
        key: const ValueKey('reader-menu-action-toc'),
        icon: CupertinoIcons.list_bullet,
        label: '目录',
        hint: '当前章节',
        palette: palette,
        onTap: widget.onShowChapterList,
      ),
      _QuickActionButton(
        key: const ValueKey('reader-menu-action-settings'),
        icon: CupertinoIcons.slider_horizontal_3,
        label: '排版',
        palette: palette,
        isActive: _activePanel == _ReaderBottomPanel.settings,
        onTap: () => _toggleBottomPanel(_ReaderBottomPanel.settings),
      ),
      if (provider.currentBook?.isLocalBook == false)
        _QuickActionButton(
          key: const ValueKey('reader-menu-action-change-source'),
          icon: CupertinoIcons.arrow_2_squarepath,
          label: '换源',
          palette: palette,
          isActive: _activePanel == _ReaderBottomPanel.changeSource,
          onTap: () => _toggleBottomPanel(_ReaderBottomPanel.changeSource),
        ),
    ];
    final secondary = [
      _QuickActionButton(
        key: const ValueKey('reader-menu-action-read-aloud'),
        icon: CupertinoIcons.speaker_2,
        label: '朗读',
        palette: palette,
        secondary: true,
        isActive: _activePanel == _ReaderBottomPanel.readAloud,
        onTap: () => _toggleBottomPanel(_ReaderBottomPanel.readAloud),
      ),
      _QuickActionButton(
        key: const ValueKey('reader-menu-action-more'),
        icon: CupertinoIcons.ellipsis_circle,
        label: '更多',
        hint: '书源缓存',
        palette: palette,
        secondary: true,
        isActive: _activePanel == _ReaderBottomPanel.more,
        onTap: () => _toggleBottomPanel(_ReaderBottomPanel.more),
      ),
    ];

    return GestureDetector(
      excludeFromSemantics: true,
      onTap: () {},
      child: Center(
        child: ConstrainedBox(
          key: const ValueKey('reader-quick-actions-chrome'),
          constraints: const BoxConstraints(maxWidth: _readerChromeMaxWidth),
          child: Container(
            key: const ValueKey('reader-quick-actions-bar-surface'),
            margin: const EdgeInsets.symmetric(horizontal: 12),
            decoration: BoxDecoration(
              color: palette.surfaceColor,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: _chromeHairline(palette)),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (progress != null) ...[
                  progress,
                  Divider(
                    height: 1,
                    indent: 12,
                    endIndent: 12,
                    color: _chromeHairline(palette),
                  ),
                ],
                Padding(
                  padding: const EdgeInsets.all(6),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final perItem =
                          MediaQuery.textScalerOf(context).scale(11.5) * 2 + 8;
                      final singleRow =
                          (constraints.maxWidth - 13) /
                              (core.length + secondary.length) >=
                          (perItem > 48 ? perItem : 48);
                      if (!singleRow) {
                        return Column(
                          children: [
                            Row(
                              children: [
                                for (final action in core)
                                  Expanded(child: action),
                              ],
                            ),
                            Divider(height: 1, color: _chromeHairline(palette)),
                            Row(
                              children: [
                                for (final action in secondary)
                                  Expanded(child: action),
                              ],
                            ),
                          ],
                        );
                      }
                      return Row(
                        children: [
                          for (final action in core) Expanded(child: action),
                          SizedBox(
                            width: 13,
                            height: 24,
                            child: VerticalDivider(
                              color: _chromeHairline(palette),
                            ),
                          ),
                          for (final action in secondary)
                            Expanded(child: action),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openBookInfo(ReadBookProvider reader, Book book) async {
    await context.goToBookInfo(book, reader: reader);
    if (!mounted) return;
    final current = reader.currentBook;
    if (current == null ||
        (current.origin == book.origin && current.bookUrl == book.bookUrl)) {
      return;
    }
    widget.onReaderSourceChanged?.call(current);
    widget.onClose();
  }

  /// 朗读控制面板
  Widget _buildReadAloudPanel(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final state = provider.readAloudState;
    final playing = state == ReadAloudState.playing;
    final loading = state == ReadAloudState.loading;
    final canStop = playing || loading || state == ReadAloudState.paused;
    final progress = provider.ttsProgress.clamp(0.0, 1.0).toDouble();
    final progressLabel = '${(progress * 100).round()}%';
    final speed =
        '${provider.speechRate.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '')}×';
    final status = switch (state) {
      ReadAloudState.stopped => progress == 1 ? '本章已读完' : '从当前页开始',
      ReadAloudState.loading => '正在准备朗读…',
      ReadAloudState.playing => '正在朗读本章',
      ReadAloudState.paused => '已暂停',
      ReadAloudState.error => '未能开始朗读，请重试或检查语音设置',
    };
    final playLabel = switch (state) {
      ReadAloudState.playing => '暂停朗读',
      ReadAloudState.paused => '继续朗读',
      ReadAloudState.loading => '正在准备',
      ReadAloudState.error => '重试朗读',
      ReadAloudState.stopped => '开始朗读',
    };

    if (_showAloudOptions) {
      final networkVoice = provider.usesNetworkVoice;
      return _buildBottomPanelShell(
        palette: palette,
        title: '语音与速度',
        contentScrollKey: const PageStorageKey('aloud-options'),
        onBack: _backOneLevel,
        child: Column(
          children: [
            _SliderRow(
              label: '语速',
              value: provider.speechRate,
              min: 0.1,
              max: 3,
              accentColor: palette.accentColor,
              textColor: palette.textColor,
              secondaryTextColor: palette.secondaryTextColor,
              onChanged: provider.setSpeechRate,
            ),
            _SliderRow(
              label: networkVoice ? '音量' : '音调',
              value: networkVoice ? provider.speechVolume : provider.pitch,
              min: networkVoice ? 0 : 0.5,
              max: networkVoice ? 1 : 2,
              accentColor: palette.accentColor,
              textColor: palette.textColor,
              secondaryTextColor: palette.secondaryTextColor,
              onChanged: networkVoice
                  ? provider.setSpeechVolume
                  : provider.setPitch,
            ),
            if (provider.tuningSaveError case final error?)
              Text(error, style: TextStyle(color: palette.textColor)),
            const SizedBox(height: 4),
            _ReaderPanelList(
              palette: palette,
              rows: [
                _ReaderPanelRow(
                  key: const ValueKey('reader-aloud-voice-settings'),
                  icon: CupertinoIcons.waveform,
                  label: '语音与引擎',
                  detail: canStop ? '停止朗读后可更换' : '语言、发音人及试听',
                  palette: palette,
                  navigates: true,
                  onPressed: canStop
                      ? null
                      : () async {
                          // Reuse the existing settings/preview route. Do not
                          // replace the current reader or the chapter queue.
                          await context.push(AppRouter.ttsConfig);
                          if (mounted) {
                            await provider.refreshReadAloudTuning();
                          }
                        },
                ),
              ],
            ),
          ],
        ),
      );
    }

    return _buildBottomPanelShell(
      palette: palette,
      title: '朗读',
      contentScrollKey: const PageStorageKey('aloud-home'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
            child: Semantics(
              liveRegion: true,
              child: Text(
                status,
                style: TextStyle(
                  fontSize: 13,
                  color: state == ReadAloudState.error
                      ? palette.destructiveColor
                      : palette.secondaryTextColor,
                ),
              ),
            ),
          ),
          if (canStop || progress > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: LinearProgressIndicator(
                      key: const ValueKey('reader-read-aloud-progress'),
                      value: progress,
                      color: palette.accentColor,
                      backgroundColor: palette.mutedFillColor,
                      semanticsLabel: '朗读进度',
                      semanticsValue: (progress * 100).round().toString(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: ExcludeSemantics(
                      child: Text(
                        progressLabel,
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.secondaryTextColor,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                Expanded(
                  child: CupertinoButton(
                    key: ValueKey(
                      playing
                          ? 'reader-read-aloud-pause-button'
                          : 'reader-read-aloud-play-button',
                    ),
                    minimumSize: const Size(48, 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 8,
                    ),
                    color: palette.accentColor,
                    disabledColor: palette.mutedFillColor,
                    borderRadius: BorderRadius.circular(12),
                    onPressed: loading
                        ? null
                        : () {
                            HapticUtils.light();
                            if (playing) {
                              provider.pauseAloud();
                            } else {
                              provider.playAloud();
                            }
                          },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          playing
                              ? CupertinoIcons.pause_fill
                              : CupertinoIcons.play_fill,
                          size: 15,
                          color: loading
                              ? palette.secondaryTextColor
                              : palette.onAccentColor,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            playLabel,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: loading
                                  ? palette.secondaryTextColor
                                  : palette.onAccentColor,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (canStop) ...[
                  const SizedBox(width: 6),
                  _MenuIconButton(
                    key: const ValueKey('reader-read-aloud-stop-button'),
                    icon: CupertinoIcons.stop_fill,
                    iconColor: palette.textColor,
                    backgroundColor: palette.mutedFillColor,
                    semanticLabel: '停止朗读',
                    onTap: provider.stopAloud,
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
          _ReaderPanelList(
            palette: palette,
            rows: [
              _ReaderPanelRow(
                key: const ValueKey('reader-aloud-options'),
                focusNode: _aloudOptionsFocus,
                icon: CupertinoIcons.slider_horizontal_3,
                label: '语音与速度',
                detail: '当前语速 $speed',
                palette: palette,
                navigates: true,
                onPressed: () => setState(() => _showAloudOptions = true),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSettingsPanel(ReadConfig config) {
    final provider = context.read<ReadBookProvider>();
    final palette = ReaderChromePalette.fromConfig(config);
    final canUndo = _settingsUndo != null || _settingsUndoBrightness != null;
    Future<void> show(_SettingsPage page) async {
      if (page == _SettingsPage.brightness) {
        await provider.loadReaderBrightness();
        if (!mounted ||
            _activePanel != _ReaderBottomPanel.settings ||
            _settingsPage != _SettingsPage.home) {
          return;
        }
      }
      setState(() => _settingsPage = page);
    }

    final quickLabelSize = MediaQuery.textScalerOf(context).scale(13);
    final buttonWidth = (quickLabelSize * 2 + 12).clamp(48.0, double.infinity);
    Widget link(_SettingsPage page) => _TinyActionButton(
      key: ValueKey('reader-settings-open-${page.name}'),
      label: page == _SettingsPage.presets ? '预设' : page.label,
      semanticLabel: page.label,
      focusNode: _settingsLinkFocus(page),
      palette: palette,
      onTap: () => show(page),
    );

    final isHome = _settingsPage == _SettingsPage.home;
    final fontName = _getFontDisplayName(config.textFont ?? '系统默认');
    final child = switch (_settingsPage) {
      _SettingsPage.home => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ReaderControlGrid(
            minWidth: 238,
            children: [
              _StepperRow(
                key: const ValueKey('reader-settings-row-font-size'),
                palette: palette,
                label: '字号',
                value: '${config.textSize.toInt()}',
                decrementKey: const ValueKey('reader-font-size-decrease'),
                incrementKey: const ValueKey('reader-font-size-increase'),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final newSize = (latest.textSize - 1).clamp(12, 48);
                    return latest.copyWith(textSize: newSize);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final newSize = (latest.textSize + 1).clamp(12, 48);
                    return latest.copyWith(textSize: newSize);
                  });
                },
              ),
              _StepperRow(
                key: const ValueKey('reader-settings-row-line-spacing'),
                palette: palette,
                label: '行距',
                value: config.lineSpacing.toStringAsFixed(1),
                decrementKey: const ValueKey('reader-line-spacing-decrease'),
                incrementKey: const ValueKey('reader-line-spacing-increase'),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final newSpacing = (latest.lineSpacing - 0.1).clamp(
                      1.2,
                      2.2,
                    );
                    return latest.copyWith(lineSpacing: newSpacing);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final newSpacing = (latest.lineSpacing + 0.1).clamp(
                      1.2,
                      2.2,
                    );
                    return latest.copyWith(lineSpacing: newSpacing);
                  });
                },
              ),
            ],
          ),
          _ReaderControlGrid(
            minWidth: buttonWidth,
            children: [
              link(_SettingsPage.presets),
              link(_SettingsPage.paper),
              link(_SettingsPage.brightness),
            ],
          ),
          const SizedBox(height: 8),
          _ReaderPanelList(
            palette: palette,
            rows: [
              _ReaderPanelRow(
                key: const ValueKey('reader-settings-open-spacing'),
                focusNode: _settingsLinkFocus(_SettingsPage.spacing),
                icon: CupertinoIcons.textformat,
                label: _SettingsPage.spacing.label,
                detail: '字体、字距、段距',
                palette: palette,
                navigates: true,
                onPressed: () => show(_SettingsPage.spacing),
              ),
              _ReaderPanelRow(
                key: const ValueKey('reader-settings-open-layout'),
                focusNode: _settingsLinkFocus(_SettingsPage.layout),
                icon: CupertinoIcons.rectangle,
                label: _SettingsPage.layout.label,
                detail: '边距、页眉页脚、翻页方式',
                palette: palette,
                navigates: true,
                onPressed: () => show(_SettingsPage.layout),
              ),
            ],
          ),
          if (!provider.isMangaContent)
            Align(
              alignment: Alignment.centerLeft,
              child: CupertinoButton(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 12),
                onPressed: () => showReadingGuide(
                  context,
                  config,
                  scroll: provider.animationType == PageFlipAnimation.scroll,
                  review: true,
                ),
                child: Text(
                  '回看手势',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.secondaryTextColor,
                  ),
                ),
              ),
            ),
        ],
      ),
      _SettingsPage.spacing => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ReaderPanelList(
            palette: palette,
            rows: [
              _ReaderPanelRow(
                key: const ValueKey('reader-font-picker-button'),
                focusNode: _settingsLinkFocus(_SettingsPage.font),
                icon: CupertinoIcons.textformat,
                label: '字体',
                detail: fontName,
                palette: palette,
                navigates: true,
                onPressed: () {
                  _fontPage = 0;
                  show(_SettingsPage.font);
                },
              ),
            ],
          ),
          _ReaderControlGrid(
            minWidth: 238,
            children: [
              _StepperRow(
                key: const ValueKey('reader-settings-row-letter-spacing'),
                palette: palette,
                label: '字间距',
                value: config.letterSpacing.toStringAsFixed(2),
                decrementKey: const ValueKey('reader-letter-spacing-decrease'),
                incrementKey: const ValueKey('reader-letter-spacing-increase'),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.letterSpacing - 0.05).clamp(0.0, 1.0);
                    return latest.copyWith(letterSpacing: v);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.letterSpacing + 0.05).clamp(0.0, 1.0);
                    return latest.copyWith(letterSpacing: v);
                  });
                },
              ),
              _StepperRow(
                key: const ValueKey('reader-settings-row-paragraph-spacing'),
                palette: palette,
                label: '段间距',
                value: config.paragraphSpacing.toStringAsFixed(0),
                decrementKey: const ValueKey(
                  'reader-paragraph-spacing-decrease',
                ),
                incrementKey: const ValueKey(
                  'reader-paragraph-spacing-increase',
                ),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paragraphSpacing - 2).clamp(0.0, 30.0);
                    return latest.copyWith(paragraphSpacing: v);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paragraphSpacing + 2).clamp(0.0, 30.0);
                    return latest.copyWith(paragraphSpacing: v);
                  });
                },
              ),
            ],
          ),
        ],
      ),
      _SettingsPage.layout => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _settingsHeading('宽度与对齐', palette),
          _ReaderControlGrid(
            minWidth: 230,
            children: [
              _StepperRow(
                key: const ValueKey('reader-settings-row-horizontal-margin'),
                palette: palette,
                label: '左右边距',
                value: config.paddingLeft.toStringAsFixed(0),
                decrementKey: const ValueKey('reader-page-width-decrease'),
                incrementKey: const ValueKey('reader-page-width-increase'),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingLeft - 2).clamp(8.0, 80.0);
                    return latest.copyWith(paddingLeft: v, paddingRight: v);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingLeft + 2).clamp(8.0, 80.0);
                    return latest.copyWith(paddingLeft: v, paddingRight: v);
                  });
                },
              ),
              _buildAlignmentControl(provider, palette),
            ],
          ),
          _settingsHeading('上下边距', palette),
          _ReaderControlGrid(
            minWidth: 230,
            children: [
              _StepperRow(
                key: const ValueKey('reader-settings-row-top-margin'),
                decrementKey: const ValueKey('reader-top-margin-decrease'),
                incrementKey: const ValueKey('reader-top-margin-increase'),
                palette: palette,
                label: '上边距',
                value: config.paddingTop.toStringAsFixed(0),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingTop - 2).clamp(0.0, 80.0);
                    return latest.copyWith(paddingTop: v);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingTop + 2).clamp(0.0, 80.0);
                    return latest.copyWith(paddingTop: v);
                  });
                },
              ),
              _StepperRow(
                key: const ValueKey('reader-settings-row-bottom-margin'),
                decrementKey: const ValueKey('reader-bottom-margin-decrease'),
                incrementKey: const ValueKey('reader-bottom-margin-increase'),
                palette: palette,
                label: '下边距',
                value: config.paddingBottom.toStringAsFixed(0),
                onDecrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingBottom - 2).clamp(16.0, 140.0);
                    return latest.copyWith(paddingBottom: v);
                  });
                },
                onIncrement: () {
                  _updateReadConfig((latest) {
                    final v = (latest.paddingBottom + 2).clamp(16.0, 140.0);
                    return latest.copyWith(paddingBottom: v);
                  });
                },
              ),
            ],
          ),
          _settingsHeading('页眉与页脚', palette),
          _buildDisplayOptionGrid(provider, palette),
          _settingsHeading('翻页方式', palette),
          _buildAnimationSelector(provider),
        ],
      ),
      _SettingsPage.paper => _buildPaperControls(provider, palette),
      _SettingsPage.presets => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _buildPresetRow(provider, palette),
          if (!provider.isMangaContent)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: palette.accentColor,
                  ),
                  onPressed: () => _chooseTypography(provider),
                  child: const Text('保存为我的方案'),
                ),
                if (provider.canUndoTypography)
                  TextButton(
                    style: TextButton.styleFrom(
                      foregroundColor: palette.accentColor,
                    ),
                    onPressed: () async {
                      final restored = await provider.undoTypography();
                      if (mounted) {
                        _showToast(restored ? '已撤销方案切换' : '未能撤销，当前排版已保留');
                      }
                    },
                    child: const Text('撤销方案切换'),
                  ),
              ],
            ),
        ],
      ),
      _SettingsPage.brightness => _buildBrightnessControls(provider, palette),
      _SettingsPage.font => _buildFontChoices(config, palette),
    };
    return _buildBottomPanelShell(
      palette: palette,
      title: _settingsPage.label,
      onBack: isHome ? null : _backOneLevel,
      contentScrollKey: PageStorageKey(_settingsPage),
      headerAction: canUndo
          ? CupertinoButton(
              key: const ValueKey('reader-settings-undo'),
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: () => _undoSettings(provider),
              child: Text(
                '撤销调整',
                style: TextStyle(color: palette.accentColor, fontSize: 12),
              ),
            )
          : null,
      child: child,
    );
  }

  Widget _settingsHeading(String label, ReaderChromePalette palette) {
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        child: Semantics(
          header: true,
          child: Text(
            label,
            style: AppTextStyles.title3.copyWith(
              color: palette.textColor,
              fontSize: 13,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPaperControls(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    final config = provider.readConfig;
    return Wrap(
      children: [
        for (final paper in provider.getAvailableThemes())
          Semantics(
            key: ValueKey('reader-paper-${paper.id}'),
            label: paper.name,
            selected:
                config.backgroundColor == paper.config.backgroundColor &&
                config.textColor == paper.config.textColor,
            child: CupertinoButton(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.all(6),
              onPressed: () {
                _rememberPaper(provider, palette.isDark);
                _updateReadConfig(
                  (latest) => applyReaderThemeToConfig(latest, paper.id),
                );
              },
              child: Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: paper.config.backgroundColor,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.borderColor),
                ),
                child:
                    config.backgroundColor == paper.config.backgroundColor &&
                        config.textColor == paper.config.textColor
                    ? Icon(
                        CupertinoIcons.check_mark,
                        size: 16,
                        color: paper.config.textColor,
                      )
                    : null,
              ),
            ),
          ),
      ],
    );
  }
  // ─── 排版预设 ─────────────────────────────────────────

  Future<void> _chooseTypography(ReadBookProvider provider) async {
    final preset = await showReaderPresets(context, provider.readConfig);
    if (!mounted ||
        preset == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final applied = await provider.applyTypography(preset);
    if (!mounted) return;
    if (applied) {
      _settingsUndo = null;
      _showToast('已应用「${preset.name}」，可在排版中撤销');
      _handleClose();
    } else {
      _showToast('未能切换，当前排版已保留');
    }
  }

  Widget _buildPresetRow(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    final config = provider.readConfig;
    final activePreset = _detectActivePreset(config);

    return _ReaderControlGrid(
      minWidth: 76,
      children: [
        _TinyActionButton(
          key: const ValueKey('reader-typography-preset-compact'),
          label: '紧凑',
          palette: palette,
          isActive: activePreset == ReaderTypographyPreset.compact,
          onTap: () =>
              _applyTypographyPreset(provider, ReaderTypographyPreset.compact),
        ),
        _TinyActionButton(
          key: const ValueKey('reader-typography-preset-standard'),
          label: '标准',
          palette: palette,
          isActive: activePreset == ReaderTypographyPreset.standard,
          onTap: () =>
              _applyTypographyPreset(provider, ReaderTypographyPreset.standard),
        ),
        _TinyActionButton(
          key: const ValueKey('reader-typography-preset-relaxed'),
          label: '舒展',
          palette: palette,
          isActive: activePreset == ReaderTypographyPreset.relaxed,
          onTap: () =>
              _applyTypographyPreset(provider, ReaderTypographyPreset.relaxed),
        ),
      ],
    );
  }

  /// Detect which typography preset matches the current config.
  /// Returns null if no preset exactly matches.
  ReaderTypographyPreset? _detectActivePreset(ReadConfig config) {
    for (final preset in ReaderTypographyPreset.values) {
      final p = preset.presetValues;
      if (config.textSize == p.textSize &&
          config.lineSpacing == p.lineSpacing &&
          config.letterSpacing == p.letterSpacing &&
          config.paragraphSpacing == p.paragraphSpacing &&
          config.paddingLeft == p.paddingHorizontal &&
          config.paddingRight == p.paddingHorizontal &&
          config.paddingTop == p.paddingTop &&
          config.paddingBottom == p.paddingBottom) {
        return preset;
      }
    }
    return null;
  }

  void _applyTypographyPreset(
    ReadBookProvider provider,
    ReaderTypographyPreset preset,
  ) {
    final p = preset.presetValues;
    _updateReadConfig(
      (latest) => latest.copyWith(
        textSize: p.textSize,
        lineSpacing: p.lineSpacing,
        letterSpacing: p.letterSpacing,
        paragraphSpacing: p.paragraphSpacing,
        paddingLeft: p.paddingHorizontal,
        paddingRight: p.paddingHorizontal,
        paddingTop: p.paddingTop,
        paddingBottom: p.paddingBottom,
      ),
    );
  }

  // ─── 对齐控件 ──────────────────────────────────────────

  Widget _buildAlignmentControl(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    Widget option(String key, String label, IconData icon, int alignment) {
      final selected = provider.readConfig.textAlignValue == alignment;
      return Semantics(
        key: ValueKey('reader-align-$key'),
        label: label,
        selected: selected,
        child: CupertinoButton(
          minimumSize: const Size.square(48),
          padding: EdgeInsets.zero,
          borderRadius: BorderRadius.circular(12),
          color: selected ? palette.accentColor : null,
          onPressed: () {
            HapticUtils.light();
            _updateReadConfig(
              (latest) => latest.copyWith(textAlignValue: alignment),
            );
          },
          child: Icon(
            icon,
            size: 18,
            color: selected ? palette.onAccentColor : palette.textColor,
          ),
        ),
      );
    }

    return _SettingsControlRow(
      key: const ValueKey('reader-settings-row-alignment'),
      label: '对齐',
      palette: palette,
      children: [
        option('left', '左对齐', CupertinoIcons.text_alignleft, 0),
        option('center', '居中', CupertinoIcons.text_aligncenter, 1),
        option('justify', '两端对齐', CupertinoIcons.text_justify, 2),
      ],
    );
  }

  Widget _buildMaintenancePanel(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    Widget actions({bool canLogin = false}) => Column(
      children: [
        _ReaderPanelList(
          palette: palette,
          rows: [
            _ReaderPanelRow(
              icon: CupertinoIcons.refresh,
              label: '刷新本章',
              detail: '重新加载当前正文',
              palette: palette,
              onPressed: () {
                provider.refreshCurrentChapter(
                  pageSize: provider.currentPageSize,
                );
                _showToast('正在刷新…');
              },
            ),
            if (canLogin)
              _ReaderPanelRow(
                icon: CupertinoIcons.person_crop_circle,
                label: '书源登录设置',
                palette: palette,
                navigates: true,
                onPressed: widget.onSourceLogin,
              ),
            if (widget.showPayAction && widget.onPayAction != null)
              _ReaderPanelRow(
                icon: CupertinoIcons.creditcard,
                label: '获取付费章节',
                palette: palette,
                navigates: true,
                onPressed: widget.onPayAction,
              ),
          ],
        ),
        _settingsHeading('离线缓存', palette),
        _ReaderPanelList(
          palette: palette,
          rows: [
            _ReaderPanelRow(
              icon: CupertinoIcons.trash,
              label: _clearingCache ? '正在清除缓存…' : '清除缓存',
              detail: '清除本书的章节缓存',
              palette: palette,
              destructive: true,
              onPressed: _clearingCache
                  ? null
                  : () => _showClearCacheDialog(provider),
            ),
          ],
        ),
      ],
    );

    final origin = provider.currentBook?.origin;
    if (origin == null || origin == 'local') return actions();
    if (_loginSourceOrigin != origin) {
      _loginSourceOrigin = origin;
      _loginSourceFuture = context
          .read<BookSourceRepository>()
          .getBookSourceByUrl(origin);
    }
    return FutureBuilder<BookSource?>(
      future: _loginSourceFuture,
      builder: (context, snapshot) {
        final source = snapshot.data;
        return actions(
          canLogin: source != null && SourceCredentialStore.canLogin(source),
        );
      },
    );
  }

  Widget _buildMoreOptionsPanel(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final book = provider.currentBook;
    final canDownload = book?.canCacheChapters == true;
    return _buildBottomPanelShell(
      palette: palette,
      title: _showMaintenance ? '书源与缓存' : '更多操作',
      contentScrollKey: PageStorageKey(
        _showMaintenance ? 'maintenance' : 'more',
      ),
      onBack: _showMaintenance ? _backOneLevel : null,
      child: _showMaintenance
          ? _buildMaintenancePanel(provider, palette)
          : Column(
              children: [
                _settingsHeading('阅读辅助', palette),
                _ReaderPanelList(
                  palette: palette,
                  rows: [
                    _ReaderPanelRow(
                      icon: provider.isAutoScrolling
                          ? CupertinoIcons.pause
                          : CupertinoIcons.play,
                      label: provider.isAutoScrolling ? '停止自动翻页' : '开始自动翻页',
                      palette: palette,
                      onPressed: () {
                        if (provider.isAutoScrolling) {
                          provider.stopAutoScroll();
                          _showToast('已停止自动翻页');
                        } else {
                          provider.startAutoScroll();
                          _showToast('已开启自动翻页');
                          _handleClose();
                        }
                      },
                    ),
                  ],
                ),
                _settingsHeading('书籍与来源', palette),
                _ReaderPanelList(
                  palette: palette,
                  rows: [
                    _ReaderPanelRow(
                      icon: CupertinoIcons.info_circle,
                      label: '书籍详情',
                      palette: palette,
                      navigates: true,
                      onPressed: book == null
                          ? null
                          : () => _openBookInfo(provider, book),
                    ),
                    if (canDownload)
                      _ReaderPanelRow(
                        key: const ValueKey('reader-more-download'),
                        icon: CupertinoIcons.arrow_down_circle,
                        label: '下载书籍',
                        detail: '选择章节或下载全书',
                        palette: palette,
                        navigates: true,
                        onPressed: () => showReaderDownloads(context, provider),
                      ),
                    _ReaderPanelRow(
                      key: const ValueKey('reader-more-maintenance'),
                      focusNode: _maintenanceFocus,
                      icon: CupertinoIcons.gear,
                      label: '书源与缓存',
                      detail: '刷新章节、管理离线缓存',
                      palette: palette,
                      navigates: true,
                      onPressed: () => setState(() => _showMaintenance = true),
                    ),
                  ],
                ),
              ],
            ),
    );
  }

  Widget _buildBottomPanelShell({
    required ReaderChromePalette palette,
    required String title,
    required Widget child,
    VoidCallback? onBack,
    Widget? headerAction,
    bool fill = false,
    Key? contentScrollKey,
  }) {
    return Align(
      alignment: Alignment.bottomCenter,
      heightFactor: 1,
      child: ConstrainedBox(
        key: const ValueKey('reader-bottom-panel-chrome'),
        constraints: const BoxConstraints(maxWidth: _readerChromeMaxWidth),
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 12),
          padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
          decoration: BoxDecoration(
            color: palette.surfaceColor,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: _chromeHairline(palette)),
          ),
          child: Column(
            mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
            children: [
              Row(
                children: [
                  if (onBack != null)
                    _MenuIconButton(
                      key: const ValueKey('reader-panel-back-button'),
                      icon: CupertinoIcons.chevron_back,
                      iconColor: palette.textColor,
                      backgroundColor: palette.mutedFillColor,
                      semanticLabel: '返回上一级',
                      onTap: onBack,
                    ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Semantics(
                        header: true,
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppTextStyles.title3.copyWith(
                            color: palette.textColor,
                            fontSize: 16,
                          ),
                        ),
                      ),
                    ),
                  ),
                  ?headerAction,
                  _MenuIconButton(
                    key: const ValueKey('reader-settings-close-button'),
                    icon: CupertinoIcons.xmark,
                    iconColor: palette.textColor,
                    backgroundColor: palette.mutedFillColor,
                    semanticLabel: '关闭',
                    onTap: () => _toggleBottomPanel(_ReaderBottomPanel.none),
                  ),
                ],
              ),
              if (fill)
                Expanded(child: child)
              else if (contentScrollKey != null)
                Flexible(
                  child: PageStorage(
                    bucket: _panelStorage,
                    child: SingleChildScrollView(
                      key: contentScrollKey,
                      primary: false,
                      child: child,
                    ),
                  ),
                )
              else
                child,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildChangeSourcePanel(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final book = provider.currentBook;
    if (book == null) {
      return _buildBottomPanelShell(
        palette: palette,
        title: '更换书源',
        child: Center(
          child: Text(
            '当前没有可切换的书籍',
            style: TextStyle(color: palette.secondaryTextColor, fontSize: 13),
          ),
        ),
      );
    }

    return _buildBottomPanelShell(
      palette: palette,
      title: '更换书源',
      fill: true,
      child: ReaderPanelTheme(
        palette: palette,
        child: ChangeSourcePanel.forReader(
          book: book,
          reader: provider,
          compact: true,
          onSourceChanged: (newBook) async {
            if (!mounted) return;
            widget.onReaderSourceChanged?.call(newBook);
            _showToast('换源成功 · 已定位到 ${newBook.durChapterTitle}');
            _handleClose();
          },
        ),
      ),
    );
  }

  Widget _buildDisplayOptionGrid(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    final config = provider.readConfig;
    final rows = <Widget>[
      _CompactToggleRow(
        key: const ValueKey('reader-settings-row-display-title'),
        label: '章标题',
        value: config.showTitle,
        palette: palette,
        onChanged: (value) =>
            _updateReadConfig((latest) => latest.copyWith(showTitle: value)),
      ),
      _CompactToggleRow(
        key: const ValueKey('reader-settings-row-display-top-title'),
        label: '顶部章节名',
        value: config.showTopTitle,
        palette: palette,
        onChanged: (value) =>
            _updateReadConfig((latest) => latest.copyWith(showTopTitle: value)),
      ),
      _CompactToggleRow(
        key: const ValueKey('reader-settings-row-display-progress'),
        label: '进度',
        value: config.showProgress,
        palette: palette,
        onChanged: (value) =>
            _updateReadConfig((latest) => latest.copyWith(showProgress: value)),
      ),
      _CompactToggleRow(
        key: const ValueKey('reader-settings-row-display-time'),
        label: '时间',
        value: config.showTime,
        palette: palette,
        onChanged: (value) =>
            _updateReadConfig((latest) => latest.copyWith(showTime: value)),
      ),
      _CompactToggleRow(
        key: const ValueKey('reader-settings-row-display-battery'),
        label: '电量',
        value: config.showBattery,
        palette: palette,
        onChanged: (value) =>
            _updateReadConfig((latest) => latest.copyWith(showBattery: value)),
      ),
    ];
    return _ReaderControlGrid(minWidth: 164, children: rows);
  }

  Widget _buildBrightnessControls(
    ReadBookProvider provider,
    ReaderChromePalette palette,
  ) {
    return Column(
      key: const ValueKey('reader-brightness-controls'),
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: Row(
              children: [
                Icon(
                  CupertinoIcons.sun_max_fill,
                  size: 18,
                  color: palette.accentColor,
                ),
                const SizedBox(width: AppSpacing.sm),
                const Spacer(),
                CupertinoButton(
                  key: const ValueKey('reader-brightness-reset'),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(48, 48),
                  borderRadius: BorderRadius.circular(12),
                  color: palette.accentSoftColor,
                  onPressed: provider.hasReaderBrightness
                      ? () {
                          _settingsUndoBrightness ??= provider.captureBrightnessUndo();
                          provider.resetReaderBrightness();
                          _showToast('已恢复系统亮度');
                        }
                      : null,
                  child: Text(
                    provider.hasReaderBrightness ? '跟随系统' : '系统亮度',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: palette.onAccentSoftColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        _SettingsSeparator(palette: palette),
        ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
            child: _SliderRow(
              key: const ValueKey('reader-brightness-slider-row'),
              label: '屏幕',
              value: provider.readerBrightness,
              min: 0.0,
              max: 1.0,
              accentColor: palette.accentColor,
              textColor: palette.textColor,
              secondaryTextColor: palette.secondaryTextColor,
              onChanged: (value) {
                _settingsUndoBrightness ??= provider.captureBrightnessUndo();
                provider.updateReaderBrightness(value);
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildFontChoices(ReadConfig config, ReaderChromePalette palette) {
    final fonts = [
      '系统默认',
      'PingFang SC',
      'Songti SC',
      'Kaiti SC',
      'Heiti SC',
      ...context.read<FontLoaderService>().customFontFamilies,
    ];
    const pageSize = 4;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _ReaderControlGrid(
          minWidth: 114,
          children: [
            for (final font in fonts.skip(_fontPage * pageSize).take(pageSize))
              _TinyActionButton(
                label: _getFontDisplayName(font),
                palette: palette,
                isActive: (config.textFont ?? '系统默认') == font,
                onTap: () => _updateReadConfig((latest) {
                  if (font != '系统默认') return latest.copyWith(textFont: font);
                  if (latest.textFont == null) return latest;
                  // copyWith(null) retains the current font.
                  return ReadConfig.fromJson(
                    latest.toJson()..['text_font'] = null,
                  );
                }),
              ),
          ],
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            CupertinoButton(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: _fontPage == 0
                  ? null
                  : () => setState(() => _fontPage--),
              child: Text(
                '上一组',
                style: TextStyle(
                  fontSize: 12,
                  color: _fontPage == 0
                      ? palette.secondaryTextColor
                      : palette.accentColor,
                ),
              ),
            ),
            CupertinoButton(
              minimumSize: const Size(48, 48),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              onPressed: (_fontPage + 1) * pageSize >= fonts.length
                  ? null
                  : () => setState(() => _fontPage++),
              child: Text(
                '下一组',
                style: TextStyle(
                  fontSize: 12,
                  color: (_fontPage + 1) * pageSize >= fonts.length
                      ? palette.secondaryTextColor
                      : palette.accentColor,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  String _getFontDisplayName(String fontFamily) {
    const fontNames = {
      '系统默认': '系统默认',
      'PingFang SC': '苹方',
      'Songti SC': '宋体',
      'Kaiti SC': '楷体',
      'Heiti SC': '黑体',
    };
    return fontNames[fontFamily] ?? fontFamily;
  }

  Widget _buildAnimationSelector(ReadBookProvider provider) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    return _ReaderControlGrid(
      minWidth: 82,
      children: [
        for (final entry in readerAnimationLabels.entries)
          _TinyActionButton(
            key: ValueKey('reader-animation-${entry.key.name}'),
            label: entry.value,
            semanticLabel: '翻页动画 ${entry.value}',
            isActive: provider.animationType == entry.key,
            palette: palette,
            onTap: () => _updateReadConfig(
              (latest) => latest.copyWith(pageAnim: entry.key.index),
            ),
          ),
      ],
    );
  }

  void _showClearCacheDialog(ReadBookProvider provider) {
    showCupertinoDialog<void>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('清除缓存'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('确定要清除当前书籍的缓存吗？'),
        ),
        actions: [
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              Navigator.pop(context);
              setState(() => _clearingCache = true);
              final cleared = await provider.clearCurrentBookCache();
              if (!mounted) return;
              setState(() => _clearingCache = false);
              _showToast(cleared ? '缓存已清除' : '未能清除缓存，请重试');
            },
            child: const Text('清除'),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: const Duration(seconds: 1),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        // Keep feedback centered so it does not block the right-hand shortcuts.
        width: (MediaQuery.sizeOf(context).width - 148).clamp(120.0, 320.0),
      ),
    );
  }
}

// ============================================================================
// 自定义组件
// ============================================================================

class _MenuIconButton extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final Color backgroundColor;
  final VoidCallback onTap;
  final String? semanticLabel;

  const _MenuIconButton({
    super.key,
    required this.icon,
    required this.iconColor,
    required this.backgroundColor,
    required this.onTap,
    this.semanticLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: semanticLabel,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticUtils.light();
          onTap();
        },
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(14),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 18, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }
}

/// One accessible action; the soft selection indicates an open lower panel.
class _QuickActionButton extends StatelessWidget {
  const _QuickActionButton({
    super.key,
    required this.icon,
    required this.label,
    this.hint,
    required this.palette,
    required this.onTap,
    this.isActive = false,
    this.secondary = false,
  });

  final IconData icon;
  final String label;
  final String? hint;
  final ReaderChromePalette palette;
  final VoidCallback onTap;
  final bool isActive;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final ink = isActive
        ? palette.onAccentSoftColor
        : secondary
        ? palette.secondaryTextColor
        : palette.textColor;
    void activate() {
      HapticUtils.light();
      onTap();
    }

    return Semantics(
      button: true,
      label: hint != null ? '$label $hint' : label,
      selected: isActive,
      excludeSemantics: true,
      onTap: activate,
      child: CupertinoButton(
        minimumSize: const Size(48, 52),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        borderRadius: BorderRadius.circular(12),
        color: isActive ? palette.accentSoftColor : null,
        onPressed: activate,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 19, color: ink),
            const SizedBox(height: 3),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: secondary ? FontWeight.w500 : FontWeight.w600,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// 重新分页/换章后重建进度条，旧手势不能跳到新章节的同一页码。
class _ReaderProgress extends StatefulWidget {
  const _ReaderProgress({
    super.key,
    required this.provider,
    required this.showChapterTitle,
  });

  final ReadBookProvider provider;
  final bool showChapterTitle;

  @override
  State<_ReaderProgress> createState() => _ReaderProgressState();
}

class _ReaderProgressState extends State<_ReaderProgress> {
  int? _previewPage;

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    final showChapterTitle = widget.showChapterTitle;
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);
    final chapterCount = provider.readableChapterCount;
    final pageCount = provider.currentPages.length;
    final pageIndex = _previewPage ?? provider.currentPageIndex;
    final chapterTitle = provider.currentChapter?.getDisplayTitle();
    final location = <String>[
      if (chapterCount > 0) '${provider.currentChapterNumber}/$chapterCount 章',
      if (pageCount > 0) '${pageIndex + 1}/$pageCount 页',
    ];
    return Padding(
      key: const ValueKey('reader-progress-chrome'),
      padding: EdgeInsets.fromLTRB(10, showChapterTitle ? 10 : 4, 10, 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (showChapterTitle &&
              chapterTitle != null &&
              chapterTitle.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 3),
              child: Text(
                chapterTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: palette.textColor,
                ),
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              _ProgressEdgeButton(
                key: const ValueKey('reader-progress-previous-chapter'),
                icon: CupertinoIcons.chevron_left,
                label: '上一章',
                palette: palette,
                enabled: !provider.isLoading && provider.hasPreviousChapter,
                onTap: () => provider.previousChapter(
                  pageSize: provider.currentPageSize,
                ),
              ),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (location.isNotEmpty)
                      Wrap(
                        alignment: WrapAlignment.center,
                        spacing: 7,
                        children: [
                          for (final part in location)
                            Text(
                              part,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: palette.secondaryTextColor,
                              ),
                            ),
                        ],
                      ),
                    if (pageCount > 1)
                      _buildSlider(provider, pageIndex, pageCount),
                  ],
                ),
              ),
              _ProgressEdgeButton(
                key: const ValueKey('reader-progress-next-chapter'),
                icon: CupertinoIcons.chevron_right,
                label: '下一章',
                palette: palette,
                enabled: !provider.isLoading && provider.hasNextChapter,
                onTap: () =>
                    provider.nextChapter(pageSize: provider.currentPageSize),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSlider(ReadBookProvider provider, int pageIndex, int pageCount) {
    final palette = ReaderChromePalette.fromConfig(provider.readConfig);

    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 3,
        activeTrackColor: palette.accentColor,
        inactiveTrackColor: palette.mutedFillColor,
        thumbColor: palette.accentColor,
        overlayColor: palette.accentSoftColor,
        thumbShape: const RoundSliderThumbShape(
          enabledThumbRadius: 6,
          elevation: 0,
          pressedElevation: 0,
        ),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
        trackShape: const RoundedRectSliderTrackShape(),
        showValueIndicator: ShowValueIndicator.onlyForDiscrete,
        valueIndicatorColor: palette.accentColor,
        valueIndicatorTextStyle: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: palette.onAccentColor,
        ),
      ),
      child: Slider(
        value: pageIndex.clamp(0, pageCount - 1).toDouble(),
        max: (pageCount - 1).toDouble(),
        divisions: pageCount - 1,
        label: '第 ${pageIndex + 1} 页',
        semanticFormatterCallback: (value) =>
            '本章第 ${value.round() + 1} 页，共 $pageCount 页',
        onChanged: provider.isLoading
            ? null
            : (value) => setState(() => _previewPage = value.round()),
        onChangeEnd: (value) {
          setState(() => _previewPage = null);
          final target = value.round();
          if (!provider.isLoading && target != provider.currentPageIndex) {
            provider.jumpToPage(target);
          }
        },
      ),
    );
  }
}

class _ProgressEdgeButton extends StatelessWidget {
  const _ProgressEdgeButton({
    super.key,
    required this.label,
    required this.icon,
    required this.palette,
    required this.enabled,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final ReaderChromePalette palette;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ink = enabled ? palette.textColor : palette.secondaryTextColor;
    return Opacity(
      opacity: enabled ? 1 : .58,
      child: CupertinoButton(
        minimumSize: const Size(54, 48),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        onPressed: enabled
            ? () {
                HapticUtils.light();
                onTap();
              }
            : null,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: ink),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11.5, color: ink)),
          ],
        ),
      ),
    );
  }
}

class _CompactToggleRow extends StatelessWidget {
  const _CompactToggleRow({
    super.key,
    required this.label,
    required this.value,
    required this.palette,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final ReaderChromePalette palette;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: label,
      toggled: value,
      onTap: () => onChanged(!value),
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => onChanged(!value),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: palette.textColor,
                      ),
                    ),
                  ),
                  CupertinoSwitch(
                    value: value,
                    onChanged: onChanged,
                    activeTrackColor: palette.accentColor,
                    inactiveTrackColor: palette.borderColor,
                    thumbColor: palette.onAccentColor,
                    inactiveThumbColor: palette.elevatedSurfaceColor,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 设置区块
class _ReaderControlGrid extends StatelessWidget {
  const _ReaderControlGrid({required this.minWidth, required this.children});

  final double minWidth;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    const gap = 4.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final capacity = ((constraints.maxWidth + gap) / (minWidth + gap))
            .floor()
            .clamp(1, children.length);
        // Four actions should form one row or a balanced 2×2 grid.
        final columns = children.length == 4 && capacity == 3 ? 2 : capacity;
        final width = (constraints.maxWidth - gap * (columns - 1)) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final child in children) SizedBox(width: width, child: child),
          ],
        );
      },
    );
  }
}

class _SettingsSeparator extends StatelessWidget {
  const _SettingsSeparator({required this.palette});

  final ReaderChromePalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: SizedBox(
        height: 0.5,
        width: double.infinity,
        child: ColoredBox(color: palette.borderColor),
      ),
    );
  }
}

/// 滑块行
class _SliderRow extends StatelessWidget {
  final String label;
  final double value;
  final double min;
  final double max;
  final Color? accentColor;
  final Color? textColor;
  final Color? secondaryTextColor;
  final ValueChanged<double> onChanged;

  const _SliderRow({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    this.accentColor,
    this.textColor,
    this.secondaryTextColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final resolvedTextColor =
        textColor ?? CupertinoColors.label.resolveFrom(context);
    final resolvedSecondaryTextColor =
        secondaryTextColor ??
        CupertinoColors.secondaryLabel.resolveFrom(context);

    return LayoutBuilder(
      builder: (context, constraints) {
        final labelWidth = (constraints.maxWidth * 0.18).clamp(44.0, 72.0);
        final valueWidth = (constraints.maxWidth * 0.16).clamp(40.0, 56.0);
        Widget adjust(int direction) {
          final step = max == 1 ? 0.05 : 0.1;
          final next = ((value + direction * step) * 100).round() / 100;
          final increase = direction > 0;
          return IconButton(
            tooltip: '${increase ? '增大' : '减小'}$label',
            iconSize: 16,
            color: accentColor,
            icon: Icon(increase ? CupertinoIcons.plus : CupertinoIcons.minus),
            onPressed: (increase ? value < max : value > min)
                ? () => onChanged(next.clamp(min, max))
                : null,
          );
        }

        return Row(
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: labelWidth,
                maxWidth: labelWidth,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: resolvedTextColor),
              ),
            ),
            adjust(-1),
            Expanded(
              child: Semantics(
                label: label,
                child: Slider(
                  value: value.clamp(min, max),
                  min: min,
                  max: max,
                  activeColor: accentColor,
                  onChanged: onChanged,
                ),
              ),
            ),
            adjust(1),
            ConstrainedBox(
              constraints: BoxConstraints(
                minWidth: valueWidth,
                maxWidth: valueWidth,
              ),
              child: Text(
                max == 1
                    ? '${(value * 100).round()}%'
                    : value.toStringAsFixed(1),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: resolvedSecondaryTextColor,
                ),
                textAlign: TextAlign.right,
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Unfilled icon; the outline appears only while navigating via keyboard.
class _ReaderFloatingAction extends StatelessWidget {
  const _ReaderFloatingAction({
    super.key,
    required this.icon,
    required this.action,
    required this.palette,
    required this.onPressed,
    this.status,
    this.selected,
  });

  final IconData icon;
  final String action;
  final ReaderChromePalette palette;
  final VoidCallback? onPressed;
  final String? status;
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final ink = enabled ? palette.textColor : palette.secondaryTextColor;

    void activate() {
      HapticUtils.light();
      onPressed?.call();
    }

    return Semantics(
      button: true,
      enabled: enabled,
      toggled: selected,
      label: action,
      value: status,
      onTap: enabled ? activate : null,
      excludeSemantics: true,
      child: Tooltip(
        message: action,
        excludeFromSemantics: true,
        child: SizedBox.square(
          dimension: _floatingActionSize,
          child: CupertinoButton(
            padding: EdgeInsets.zero,
            minimumSize: const Size.square(_floatingActionSize),
            borderRadius: BorderRadius.circular(8),
            focusColor: palette.accentColor,
            onPressed: enabled ? activate : null,
            // 仅柔化图标背后的正文，避免笔画重叠，保留透明的触控区域。
            child: ClipOval(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                child: SizedBox.square(
                  dimension: 36,
                  child: Icon(icon, size: 22, color: ink),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PageBookmarkShortcut extends StatefulWidget {
  const _PageBookmarkShortcut({
    required super.key,
    required this.provider,
    required this.palette,
    required this.onAdd,
  });

  final ReadBookProvider provider;
  final ReaderChromePalette palette;
  final FutureOr<void> Function() onAdd;

  @override
  State<_PageBookmarkShortcut> createState() => _PageBookmarkShortcutState();
}

class _PageBookmarkShortcutState extends State<_PageBookmarkShortcut> {
  late Future<Bookmark?> _lookup = widget.provider.findCurrentPageBookmark();
  bool _updating = false;

  Future<void> _changeBookmark(
    Bookmark? bookmark, {
    required bool Function() stillOnPage,
  }) async {
    if (_updating || !stillOnPage()) return;
    setState(() => _updating = true);
    try {
      if (bookmark?.hasContent == true) {
        final confirmed = await showCupertinoDialog<bool>(
          context: context,
          builder: (context) => CupertinoAlertDialog(
            title: const Text('移除本页书签？'),
            content: const Text('这枚书签含有备注，移除后备注也会删除。'),
            actions: [
              CupertinoDialogAction(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('保留'),
              ),
              CupertinoDialogAction(
                isDestructiveAction: true,
                onPressed: () => Navigator.of(context).pop(true),
                child: const Text('移除'),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true || !stillOnPage()) return;
      }
      await widget.provider.changePageBookmark(bookmark, widget.onAdd);
    } finally {
      if (mounted) {
        setState(() {
          _lookup = widget.provider.findCurrentPageBookmark();
          _updating = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final lookup = _lookup;
    final provider = widget.provider;
    final bookUrl = provider.currentBook?.bookUrl;
    final chapterIndex = provider.currentChapterIndex;
    final textStart = provider.currentPage?.textStart;
    bool stillOnPage() =>
        identical(lookup, _lookup) &&
        bookUrl == provider.currentBook?.bookUrl &&
        chapterIndex == provider.currentChapterIndex &&
        textStart == provider.currentPage?.textStart;
    return FutureBuilder<Bookmark?>(
      future: lookup,
      builder: (context, snapshot) {
        final bookmark = snapshot.data;
        final exact = bookmark == null || bookmark.bookUrl == bookUrl;
        final hasPage =
            bookUrl != null &&
            provider.currentChapter != null &&
            textStart != null;
        final ready =
            snapshot.connectionState == ConnectionState.done &&
            !snapshot.hasError &&
            !_updating &&
            hasPage &&
            exact;
        final action = !hasPage
            ? '本页暂不可添加书签'
            : _updating
            ? '正在更新本页书签'
            : snapshot.hasError
            ? '无法获取本页书签状态'
            : snapshot.connectionState != ConnectionState.done
            ? '正在检查本页书签'
            : !exact
            ? '旧书签请在全部书签中管理'
            : bookmark == null
            ? '添加本页书签'
            : '移除本页书签';
        return _ReaderFloatingAction(
          key: const ValueKey('reader-menu-action-bookmark'),
          icon: bookmark == null
              ? CupertinoIcons.bookmark
              : CupertinoIcons.bookmark_solid,
          action: action,
          status: bookmark != null ? '本页已加书签' : null,
          selected:
              hasPage &&
                  !snapshot.hasError &&
                  (bookmark != null ||
                      snapshot.connectionState == ConnectionState.done)
              ? bookmark != null
              : null,
          palette: widget.palette,
          onPressed: ready
              ? () => _changeBookmark(bookmark, stillOnPage: stillOnPage)
              : null,
        );
      },
    );
  }
}

/// A ruled list that separates related commands without another card layer.
class _ReaderPanelList extends StatelessWidget {
  const _ReaderPanelList({required this.palette, required this.rows});
  final ReaderChromePalette palette;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var index = 0; index < rows.length; index++) ...[
          Divider(
            height: 1,
            indent: index == 0 ? 8 : 40,
            endIndent: 8,
            color: _chromeHairline(palette),
          ),
          rows[index],
        ],
      ],
    );
  }
}

class _ReaderPanelRow extends StatelessWidget {
  const _ReaderPanelRow({
    super.key,
    this.focusNode,
    required this.icon,
    required this.label,
    required this.palette,
    required this.onPressed,
    this.detail,
    this.navigates = false,
    this.destructive = false,
  });

  final FocusNode? focusNode;
  final IconData icon;
  final String label;
  final String? detail;
  final ReaderChromePalette palette;
  final VoidCallback? onPressed;
  final bool navigates;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final labelColor = destructive
        ? palette.destructiveColor
        : enabled
        ? palette.textColor
        : palette.secondaryTextColor;
    return CupertinoButton(
      focusNode: focusNode,
      alignment: Alignment.centerLeft,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      onPressed: !enabled
          ? null
          : () {
              HapticUtils.light();
              onPressed!();
            },
      child: Row(
        children: [
          ExcludeSemantics(
            child: SizedBox(
              width: 34,
              child: destructive
                  ? Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: palette.destructiveSoftColor,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        icon,
                        size: 17,
                        color: palette.onDestructiveSoftColor,
                      ),
                    )
                  : Icon(icon, size: 18, color: palette.secondaryTextColor),
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (detail != null) ...[
                  const SizedBox(height: 3),
                  Text(
                    detail!,
                    style: TextStyle(
                      color: palette.secondaryTextColor,
                      fontSize: 12,
                      height: 1.25,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ],
            ),
          ),
          if (navigates)
            ExcludeSemantics(
              child: Icon(
                CupertinoIcons.chevron_forward,
                size: 14,
                color: palette.secondaryTextColor,
              ),
            ),
        ],
      ),
    );
  }
}

/// 步进器行
class _StepperRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onDecrement;
  final VoidCallback onIncrement;
  final ReaderChromePalette palette;
  final ValueKey<String>? decrementKey;
  final ValueKey<String>? incrementKey;

  const _StepperRow({
    super.key,
    required this.label,
    required this.value,
    required this.onDecrement,
    required this.onIncrement,
    required this.palette,
    this.decrementKey,
    this.incrementKey,
  });

  @override
  Widget build(BuildContext context) {
    Widget control(
      Key? key,
      String action,
      IconData icon,
      VoidCallback onTap,
    ) => Semantics(
      key: key,
      label: '$action$label',
      child: CupertinoButton(
        minimumSize: const Size.square(48),
        padding: EdgeInsets.zero,
        onPressed: () {
          HapticUtils.light();
          onTap();
        },
        child: Icon(icon, size: 18, color: palette.accentColor),
      ),
    );

    return _SettingsControlRow(
      label: label,
      palette: palette,
      children: [
        control(decrementKey, '减小', CupertinoIcons.minus, onDecrement),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 40),
            child: Semantics(
              label: '$label $value',
              excludeSemantics: true,
              child: Text(
                value,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: palette.accentColor,
                ),
              ),
            ),
          ),
        ),
        control(incrementKey, '增大', CupertinoIcons.plus, onIncrement),
      ],
    );
  }
}

/// Keep the controls together. At larger text sizes the group can flow below
/// its label, rather than truncating a value or shrinking the hit targets.
class _SettingsControlRow extends StatelessWidget {
  const _SettingsControlRow({
    super.key,
    required this.label,
    required this.palette,
    required this.children,
  });

  final String label;
  final ReaderChromePalette palette;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: palette.textColor,
            ),
          ),
          DecoratedBox(
            decoration: BoxDecoration(
              color: palette.mutedFillColor,
              borderRadius: BorderRadius.circular(12),
              border: MediaQuery.highContrastOf(context)
                  ? Border.all(color: palette.borderColor)
                  : null,
            ),
            child: Row(mainAxisSize: MainAxisSize.min, children: children),
          ),
        ],
      ),
    );
  }
}

class _TinyActionButton extends StatelessWidget {
  final FocusNode? focusNode;
  final String label;
  final String? semanticLabel;
  final VoidCallback onTap;
  final ReaderChromePalette? palette;
  final bool isActive;

  const _TinyActionButton({
    super.key,
    this.focusNode,
    required this.label,
    this.semanticLabel,
    required this.onTap,
    this.palette,
    this.isActive = false,
  });

  @override
  Widget build(BuildContext context) {
    final bgColor = palette != null
        ? (isActive ? palette!.accentColor : palette!.mutedFillColor)
        : CupertinoColors.systemGrey6.resolveFrom(context);
    final fgColor = palette != null
        ? (isActive ? palette!.onAccentColor : palette!.textColor)
        : CupertinoColors.label.resolveFrom(context);

    return Semantics(
      button: true,
      label: semanticLabel ?? label,
      selected: isActive,
      excludeSemantics: true,
      onTap: onTap,
      child: CupertinoButton(
        focusNode: focusNode,
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        minimumSize: const Size(48, 48),
        borderRadius: BorderRadius.circular(12),
        color: bgColor,
        onPressed: onTap,
        child: Text(
          label,
          textAlign: TextAlign.center,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 13,
            color: fgColor,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
