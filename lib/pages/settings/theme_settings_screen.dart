import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_slider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';

/// 主题与外观设置页面
/// iOS 原生风格设计
class ThemeSettingsScreen extends StatefulWidget {
  const ThemeSettingsScreen({super.key});

  @override
  State<ThemeSettingsScreen> createState() => _ThemeSettingsScreenState();
}

class _ThemeSettingsScreenState extends State<ThemeSettingsScreen> {
  final ImagePicker _imagePicker = ImagePicker();

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('主题与外观'),
            backgroundColor: backgroundColor,
            border: null,
            leading: Navigator.canPop(context)
                ? CupertinoButton(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size.square(44),
                    onPressed: () => Navigator.of(context).maybePop(),
                    child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
                  )
                : null,
          ),
          // 内容
          SettingsContentSliver(
            child: Consumer2<ThemeProvider, SettingsProvider>(
              builder: (context, themeProvider, settingsProvider, child) {
                final interfaceSettings = settingsProvider.interface;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 主题模式
                    SettingSection(
                      title: '主题模式',
                      children: [
                        SettingSwitch(
                          title: '深色模式',
                          subtitle: themeProvider.isDarkMode
                              ? '当前使用深色主题'
                              : '当前使用浅色主题',
                          leading: SettingRowIcon(
                            themeProvider.isDarkMode
                                ? CupertinoIcons.moon_fill
                                : CupertinoIcons.sun_max_fill,
                          ),
                          value: themeProvider.isDarkMode,
                          onChanged: (value) => themeProvider.toggleDarkMode(),
                        ),
                        SettingSwitch(
                          title: '跟随系统',
                          subtitle: '自动跟随系统的明暗主题设置',
                          leading: const SettingRowIcon(
                            CupertinoIcons.circle_lefthalf_fill,
                          ),
                          value: themeProvider.followSystemBrightness,
                          onChanged: (value) =>
                              themeProvider.setFollowSystemBrightness(value),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 主题颜色
                    SettingSection(
                      title: '主题颜色',
                      children: [
                        SettingActionTile(
                          title: '主题',
                          subtitle: themeProvider.currentTheme?.name ?? '默认浅色',
                          leading: const SettingRowIcon(
                            CupertinoIcons.paintbrush,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // 当前主题双色预览：背景色 + 卡片色
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color:
                                      themeProvider
                                          .currentTheme
                                          ?.colors
                                          .background ??
                                      CupertinoColors.systemGroupedBackground,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(
                                    color: isDark
                                        ? Colors.white24
                                        : CupertinoColors.systemGrey4,
                                  ),
                                ),
                                child: Center(
                                  child: Container(
                                    width: 12,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color:
                                          themeProvider
                                              .currentTheme
                                              ?.colors
                                              .surface ??
                                          Colors.white,
                                      borderRadius: BorderRadius.circular(3),
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 16,
                                color: isDark
                                    ? Colors.white24
                                    : CupertinoColors.systemGrey3,
                              ),
                            ],
                          ),
                          showChevron: false,
                          onTap: () =>
                              _showThemeSelector(context, themeProvider),
                        ),
                        // 背景色配置
                        if (themeProvider.currentTheme != null)
                          SettingActionTile(
                            title: '背景色',
                            subtitle: '页面背景颜色',
                            leading: const SettingRowIcon(
                              CupertinoIcons.rectangle_fill,
                            ),
                            trailing: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: themeProvider
                                    .currentTheme!
                                    .colors
                                    .background,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white24
                                      : CupertinoColors.systemGrey4,
                                ),
                              ),
                            ),
                            showChevron: false,
                            onTap: () => _showColorPicker(
                              context,
                              '背景色',
                              themeProvider.currentTheme!.colors.background,
                              (color) {
                                final updatedTheme = themeProvider.currentTheme!
                                    .copyWith(
                                      colors: themeProvider.currentTheme!.colors
                                          .copyWith(background: color),
                                    );
                                themeProvider.applyTheme(updatedTheme);
                              },
                            ),
                          ),
                        // 卡片色配置
                        if (themeProvider.currentTheme != null)
                          SettingActionTile(
                            title: '卡片色',
                            subtitle: '卡片和列表项背景颜色',
                            leading: const SettingRowIcon(
                              CupertinoIcons.square_fill,
                            ),
                            trailing: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color:
                                    themeProvider.currentTheme!.colors.surface,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white24
                                      : CupertinoColors.systemGrey4,
                                ),
                              ),
                            ),
                            showChevron: false,
                            onTap: () => _showColorPicker(
                              context,
                              '卡片色',
                              themeProvider.currentTheme!.colors.surface,
                              (color) {
                                final updatedTheme = themeProvider.currentTheme!
                                    .copyWith(
                                      colors: themeProvider.currentTheme!.colors
                                          .copyWith(surface: color),
                                    );
                                themeProvider.applyTheme(updatedTheme);
                              },
                            ),
                          ),
                        // 主色/强调色配置
                        if (themeProvider.currentTheme != null)
                          SettingActionTile(
                            title: '强调色',
                            subtitle: '控件和按钮的主色调',
                            leading: const SettingRowIcon(
                              CupertinoIcons.paintbrush_fill,
                            ),
                            trailing: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color:
                                    themeProvider.currentTheme!.colors.primary,
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white24
                                      : CupertinoColors.systemGrey4,
                                ),
                              ),
                            ),
                            showChevron: false,
                            onTap: () =>
                                _showAccentColorPicker(context, themeProvider),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 字体与文字
                    if (themeProvider.currentTheme != null)
                      SettingSection(
                        title: '字体与文字',
                        children: [
                          SettingSlider(
                            title: '字体缩放',
                            subtitle: '调整全局字体大小比例',
                            leading: const SettingRowIcon(
                              CupertinoIcons.textformat_size,
                            ),
                            value: themeProvider
                                .currentTheme!
                                .typography
                                .fontScale,
                            min: 0.5,
                            max: 2.0,
                            divisions: 30,
                            onChanged: (value) {
                              final updatedTheme = themeProvider.currentTheme!
                                  .copyWith(
                                    typography: themeProvider
                                        .currentTheme!
                                        .typography
                                        .copyWith(fontScale: value),
                                  );
                              themeProvider.applyTheme(updatedTheme);
                            },
                          ),
                        ],
                      ),
                    const SizedBox(height: 16),
                    // 状态栏与导航栏
                    SettingSection(
                      title: '状态栏与导航栏',
                      children: [
                        SettingSwitch(
                          title: '透明状态栏',
                          subtitle: '使状态栏背景透明并与内容融合',
                          leading: const SettingRowIcon(
                            CupertinoIcons.device_phone_portrait,
                          ),
                          value: interfaceSettings.transparentStatusBar,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) => latest.copyWith(
                                transparentStatusBar: value,
                              ),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '沉浸式导航栏',
                          subtitle: '全屏模式下导航栏与内容融合',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_up_left_arrow_down_right,
                          ),
                          value: interfaceSettings.immNavigationBar,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) => latest.copyWith(
                                immNavigationBar: value,
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 界面定制
                    SettingSection(
                      title: '界面定制',
                      children: [
                        SettingSwitch(
                          title: '使用默认封面',
                          subtitle: '书籍无封面时使用默认封面图',
                          leading: const SettingRowIcon(CupertinoIcons.photo),
                          value: interfaceSettings.useDefaultCover,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) => latest.copyWith(
                                useDefaultCover: value,
                              ),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '仅WiFi加载封面',
                          subtitle: '仅在WiFi网络下加载书籍封面',
                          leading: const SettingRowIcon(CupertinoIcons.wifi),
                          value: interfaceSettings.loadCoverOnlyWifi,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) => latest.copyWith(
                                loadCoverOnlyWifi: value,
                              ),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '优化渲染',
                          subtitle: '使用Canvas Recorder优化渲染性能',
                          leading: const SettingRowIcon(
                            CupertinoIcons.speedometer,
                          ),
                          value: interfaceSettings.optimizeRender,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) =>
                                  latest.copyWith(optimizeRender: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '漫画模式UI',
                          subtitle: '启用漫画阅读专用界面',
                          leading: const SettingRowIcon(
                            CupertinoIcons.photo_on_rectangle,
                          ),
                          value: interfaceSettings.showMangaUi,
                          onChanged: (value) {
                            settingsProvider.updateInterface(
                              (latest) => latest.copyWith(showMangaUi: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    // 背景设置
                    if (themeProvider.currentTheme != null)
                      SettingSection(
                        title: '背景设置',
                        children: [
                          SettingActionTile(
                            title: '选择背景图片',
                            subtitle:
                                themeProvider
                                        .currentTheme!
                                        .effects
                                        .backgroundImage !=
                                    null
                                ? '已设置背景图片'
                                : '点击选择背景图片',
                            leading: const SettingRowIcon(
                              CupertinoIcons.photo_fill_on_rectangle_fill,
                            ),
                            onTap: () =>
                                _pickBackgroundImage(context, themeProvider),
                          ),
                          if (themeProvider
                                  .currentTheme!
                                  .effects
                                  .backgroundImage !=
                              null) ...[
                            IOSListTile(
                              leading: const SettingRowIcon(
                                CupertinoIcons.photo,
                              ),
                              title: '背景图片预览',
                              subtitle: '点击查看或删除',
                              trailing: SizedBox(
                                width: 40,
                                height: 40,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: Image.file(
                                    File(
                                      themeProvider
                                          .currentTheme!
                                          .effects
                                          .backgroundImage!,
                                    ),
                                    fit: BoxFit.cover,
                                  ),
                                ),
                              ),
                              onTap: () => _previewBackgroundImage(
                                context,
                                themeProvider,
                              ),
                            ),
                            SettingSlider(
                              title: '背景模糊度',
                              subtitle: '调整背景图片的模糊程度',
                              leading: const SettingRowIcon(
                                CupertinoIcons.circle_grid_hex,
                              ),
                              value: themeProvider
                                  .currentTheme!
                                  .effects
                                  .backgroundBlur,
                              min: 0,
                              max: 25,
                              divisions: 25,
                              onChanged: (value) {
                                final updatedEffects = themeProvider
                                    .currentTheme!
                                    .effects
                                    .copyWith(backgroundBlur: value);
                                final updatedTheme = themeProvider.currentTheme!
                                    .copyWith(effects: updatedEffects);
                                themeProvider.applyTheme(updatedTheme);
                                _syncReaderWallpaperFromTheme(updatedTheme);
                              },
                            ),
                            SettingSlider(
                              title: '阅读壁纸透明度',
                              subtitle: '调整阅读页背景图片可见程度',
                              leading: const SettingRowIcon(
                                CupertinoIcons.slider_horizontal_3,
                              ),
                              value: themeProvider
                                  .currentTheme!
                                  .effects
                                  .backgroundOpacity,
                              min: 0.1,
                              max: 1,
                              divisions: 9,
                              onChanged: (value) {
                                final updatedEffects = themeProvider
                                    .currentTheme!
                                    .effects
                                    .copyWith(backgroundOpacity: value);
                                final updatedTheme = themeProvider.currentTheme!
                                    .copyWith(effects: updatedEffects);
                                themeProvider.applyTheme(updatedTheme);
                                _syncReaderWallpaperFromTheme(updatedTheme);
                              },
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 16),
                    // 高级选项
                    SettingSection(
                      title: '高级选项',
                      children: [
                        SettingActionTile(
                          title: '导入主题',
                          subtitle: '从文件或URL导入自定义主题',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_down_doc,
                          ),
                          onTap: () => _importTheme(context, themeProvider),
                        ),
                        SettingActionTile(
                          title: '导出主题',
                          subtitle: '导出当前主题为文件',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_up_doc,
                          ),
                          onTap: () => _exportTheme(context, themeProvider),
                        ),
                        SettingActionTile(
                          title: '创建自定义主题',
                          subtitle: '设计专属的主题配色',
                          leading: const SettingRowIcon(
                            CupertinoIcons.paintbrush_fill,
                          ),
                          onTap: () => context.goToThemeEditor(),
                        ),
                        SettingActionTile(
                          title: '重置为默认',
                          subtitle: '恢复到系统默认主题',
                          leading: SettingRowIcon(
                            CupertinoIcons.arrow_counterclockwise,
                            color: CupertinoColors.destructiveRed,
                          ),
                          onTap: () => _resetTheme(context, themeProvider),
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showToast(String message) {
    showCupertinoDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        Future.delayed(const Duration(milliseconds: 1500), () {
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
            child: Text(
              message,
              style: const TextStyle(color: Colors.white, fontSize: 15),
            ),
          ),
        );
      },
    );
  }

  double _resolveBottomSheetHeight(
    BuildContext context, {
    double factor = 0.6,
    double minHeight = 300,
    double maxHeight = 520,
  }) {
    final mediaQuery = MediaQuery.of(context);
    final availableHeight =
        mediaQuery.size.height - mediaQuery.padding.vertical - 12;
    final preferredHeight = availableHeight * factor;
    final resolvedHeight = preferredHeight
        .clamp(minHeight, maxHeight)
        .toDouble();
    return resolvedHeight > availableHeight ? availableHeight : resolvedHeight;
  }

  /// 显示主题选择器
  void _showThemeSelector(BuildContext context, ThemeProvider themeProvider) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final rowColor = isDark
        ? const Color(0xFF2C2C2E)
        : CupertinoColors.systemGrey6;
    final selectionColor = ThemeBuilderService.surfaceForeground(
      Theme.of(context).colorScheme.primary,
      [rowColor, isDark ? const Color(0xFF1C1C1E) : Colors.white],
    );

    showCupertinoModalPopup(
      context: context,
      builder: (context) => SafeArea(
        top: false,
        child: Container(
          height: _resolveBottomSheetHeight(
            context,
            factor: 0.6,
            minHeight: 320,
            maxHeight: 560,
          ),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(12)),
          ),
          child: Column(
            children: [
              // 标题栏
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: isDark
                          ? Colors.white10
                          : CupertinoColors.systemGrey5,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    CupertinoButton(
                      padding: EdgeInsets.zero,
                      onPressed: () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    Text(
                      '选择主题',
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                        color: isDark ? Colors.white : Colors.black,
                      ),
                    ),
                    const SizedBox(width: 60),
                  ],
                ),
              ),
              // 主题列表
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(16),
                  itemCount: themeProvider.allThemes.length,
                  itemBuilder: (context, index) {
                    final theme = themeProvider.allThemes[index];
                    final isSelected =
                        themeProvider.currentTheme?.id == theme.id;

                    return GestureDetector(
                      onTap: () {
                        themeProvider.applyTheme(theme);
                        Navigator.pop(context);
                      },
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 12),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: rowColor,
                          borderRadius: BorderRadius.circular(12),
                          border: isSelected
                              ? Border.all(color: selectionColor, width: 2)
                              : null,
                        ),
                        child: Row(
                          children: [
                            // 双色预览：背景色 + 卡片色
                            Container(
                              width: 44,
                              height: 44,
                              decoration: BoxDecoration(
                                color: theme.colors.background,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isDark
                                      ? Colors.white24
                                      : Colors.black12,
                                  width: 1,
                                ),
                              ),
                              child: Center(
                                child: Container(
                                  width: 24,
                                  height: 24,
                                  decoration: BoxDecoration(
                                    color: theme.colors.surface,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    theme.name,
                                    style: TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.w500,
                                      color: isDark
                                          ? Colors.white
                                          : Colors.black,
                                    ),
                                  ),
                                  if (theme.description != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      theme.description!,
                                      style: TextStyle(
                                        fontSize: 13,
                                        color: isDark
                                            ? Colors.white60
                                            : CupertinoColors.systemGrey,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (isSelected)
                              Icon(
                                CupertinoIcons.checkmark_circle_fill,
                                color: selectionColor,
                              ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 显示导入主题选项
  void _importTheme(BuildContext context, ThemeProvider themeProvider) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('导入主题'),
        message: const Text('选择导入方式'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _importFromClipboard(context, themeProvider);
            },
            child: const Text('从剪贴板导入'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _importFromUrl(context, themeProvider);
            },
            child: const Text('从网络链接导入'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(context);
              _importFromFile(context, themeProvider);
            },
            child: const Text('从文件导入'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  /// 从剪贴板导入主题
  Future<void> _importFromClipboard(
    BuildContext context,
    ThemeProvider themeProvider,
  ) async {
    try {
      final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clipboardData?.text?.trim();

      if (text == null || text.isEmpty) {
        _showToast('剪贴板为空');
        return;
      }

      if (context.mounted) {
        await _parseAndImportThemes(context, themeProvider, text);
      }
    } catch (e) {
      _showToast('导入失败: $e');
    }
  }

  /// 从 URL 导入主题
  Future<void> _importFromUrl(
    BuildContext context,
    ThemeProvider themeProvider,
  ) async {
    final textController = TextEditingController();

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('输入主题链接'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            controller: textController,
            placeholder: 'https://...',
            placeholderStyle: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
            autofocus: true,
            keyboardType: TextInputType.url,
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDefaultAction: true,
            onPressed: () => Navigator.pop(context, textController.text),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (result == null || result.trim().isEmpty) return;

    try {
      _showToast('正在下载主题...');
      final dio = Dio();
      final response = await dio.get(result.trim());
      final text = response.data is String
          ? response.data as String
          : jsonEncode(response.data);

      if (context.mounted) {
        await _parseAndImportThemes(context, themeProvider, text);
      }
    } catch (e) {
      _showToast('下载失败: $e');
    }
  }

  /// 从文件导入主题
  Future<void> _importFromFile(
    BuildContext context,
    ThemeProvider themeProvider,
  ) async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result == null || result.files.isEmpty) return;

      final file = File(result.files.single.path!);
      final text = await file.readAsString();

      if (context.mounted) {
        await _parseAndImportThemes(context, themeProvider, text);
      }
    } catch (e) {
      _showToast('导入失败: $e');
    }
  }

  /// 解析并导入主题
  Future<void> _parseAndImportThemes(
    BuildContext context,
    ThemeProvider themeProvider,
    String jsonText,
  ) async {
    try {
      final decoded = jsonDecode(jsonText);
      final List<CustomTheme> themes = [];

      if (decoded is List) {
        // 主题数组
        for (final item in decoded) {
          if (item is Map<String, dynamic>) {
            themes.add(CustomTheme.fromJson(item));
          }
        }
      } else if (decoded is Map<String, dynamic>) {
        // 单个主题
        themes.add(CustomTheme.fromJson(decoded));
      } else {
        _showToast('无效的主题格式');
        return;
      }

      if (themes.isEmpty) {
        _showToast('没有找到有效的主题');
        return;
      }

      // 显示导入预览对话框
      if (context.mounted) {
        _showImportPreviewDialog(context, themeProvider, themes);
      }
    } catch (e) {
      _showToast('解析失败: 主题格式不正确');
    }
  }

  /// 显示导入预览对话框
  void _showImportPreviewDialog(
    BuildContext context,
    ThemeProvider themeProvider,
    List<CustomTheme> themes,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedThemes = List<bool>.filled(themes.length, true);

    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setState) => SafeArea(
          top: false,
          child: Container(
            height: _resolveBottomSheetHeight(
              context,
              factor: 0.6,
              minHeight: 320,
              maxHeight: 560,
            ),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Column(
              children: [
                // 标题栏
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.1)
                            : Colors.black.withValues(alpha: 0.1),
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('取消'),
                      ),
                      Text(
                        '导入主题 (${themes.length})',
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () async {
                          int importedCount = 0;
                          for (int i = 0; i < themes.length; i++) {
                            if (selectedThemes[i]) {
                              // 生成新 ID 避免冲突
                              final theme = themes[i].copyWith(
                                id: 'imported_${DateTime.now().millisecondsSinceEpoch}_$i',
                                isPreset: false,
                              );
                              await themeProvider.addCustomTheme(theme);
                              importedCount++;
                            }
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext);
                          }
                          _showToast('成功导入 $importedCount 个主题');
                        },
                        child: const Text(
                          '导入',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                // 全选按钮
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () {
                          final allSelected = selectedThemes.every((e) => e);
                          setState(() {
                            for (int i = 0; i < selectedThemes.length; i++) {
                              selectedThemes[i] = !allSelected;
                            }
                          });
                        },
                        child: Text(
                          selectedThemes.every((e) => e) ? '取消全选' : '全选',
                          style: const TextStyle(fontSize: 14),
                        ),
                      ),
                      const Spacer(),
                      Text(
                        '已选 ${selectedThemes.where((e) => e).length}/${themes.length}',
                        style: TextStyle(
                          fontSize: 14,
                          color: isDark ? Colors.white70 : Colors.black54,
                        ),
                      ),
                    ],
                  ),
                ),
                // 主题列表
                Expanded(
                  child: ListView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: themes.length,
                    itemBuilder: (context, index) {
                      final theme = themes[index];
                      final existing = themeProvider.customThemes.any(
                        (t) => t.name == theme.name,
                      );

                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white.withValues(alpha: 0.05)
                              : Colors.black.withValues(alpha: 0.03),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: CupertinoListTile(
                          leading: Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: theme.colors.primary,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              theme.isDark
                                  ? CupertinoIcons.moon_fill
                                  : CupertinoIcons.sun_max_fill,
                              color: theme.colors.onPrimary,
                              size: 20,
                            ),
                          ),
                          title: Text(theme.name),
                          subtitle: Text(
                            existing
                                ? '已存在同名主题（将覆盖）'
                                : theme.category.displayName,
                            style: TextStyle(
                              color: existing
                                  ? CupertinoColors.systemOrange
                                  : null,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Semantics(
                            label: '导入主题 ${theme.name}',
                            child: CupertinoSwitch(
                              value: selectedThemes[index],
                              onChanged: (value) {
                                setState(() => selectedThemes[index] = value);
                              },
                            ),
                          ),
                        ),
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

  /// 显示导出主题选项
  void _exportTheme(BuildContext context, ThemeProvider themeProvider) {
    if (themeProvider.currentTheme == null &&
        themeProvider.customThemes.isEmpty) {
      _showToast('当前没有可导出的主题');
      return;
    }

    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: const Text('导出主题'),
        message: const Text('选择导出内容'),
        actions: [
          if (themeProvider.currentTheme != null)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(context);
                _showExportOptions(
                  context,
                  themeProvider.currentTheme!.name,
                  themeProvider.exportThemeToJson(themeProvider.currentTheme!),
                );
              },
              child: Text('导出当前主题 (${themeProvider.currentTheme!.name})'),
            ),
          if (themeProvider.customThemes.isNotEmpty)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(context);
                _showExportOptions(
                  context,
                  '全部自定义主题',
                  themeProvider.exportAllCustomThemesToJson(),
                );
              },
              child: Text('导出全部自定义主题 (${themeProvider.customThemes.length}个)'),
            ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  /// 显示导出方式选项
  void _showExportOptions(
    BuildContext context,
    String themeName,
    String jsonString,
  ) {
    showCupertinoModalPopup(
      context: context,
      builder: (context) => CupertinoActionSheet(
        title: Text('导出: $themeName'),
        message: const Text('选择导出方式'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(context);
              await Clipboard.setData(ClipboardData(text: jsonString));
              _showToast('已复制到剪贴板');
            },
            child: const Text('复制到剪贴板'),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(context);
              if (!mounted) return;
              await ShareHelper.shareText(
                jsonString,
                subject: '分享主题: $themeName',
                context: this.context,
              );
            },
            child: const Text('分享'),
          ),
          CupertinoActionSheetAction(
            onPressed: () async {
              Navigator.pop(context);
              await _saveToFile(themeName, jsonString);
            },
            child: const Text('保存为文件'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
      ),
    );
  }

  /// 保存主题到文件
  Future<void> _saveToFile(String themeName, String jsonString) async {
    try {
      final appDir = await getApplicationDocumentsDirectory();
      final fileName =
          '${themeName.replaceAll(RegExp(r'[^\w\u4e00-\u9fa5]'), '_')}_${DateTime.now().millisecondsSinceEpoch}.json';
      final file = File('${appDir.path}/$fileName');
      await file.writeAsString(jsonString);

      // 分享文件
      if (!mounted) return;
      await ShareHelper.shareFile(
        file.path,
        context: context,
        subject: '主题: $themeName',
      );
    } catch (e) {
      if (mounted) _showToast('保存失败: $e');
    }
  }

  /// 显示强调色选择器
  void _showAccentColorPicker(
    BuildContext context,
    ThemeProvider themeProvider,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentColor = themeProvider.currentTheme!.colors.primary;
    final defaultAccent =
        (themeProvider.currentTheme!.isDark
                ? ThemePresets.defaultDark
                : ThemePresets.defaultLight)
            .colors;

    void applyAccent(BuildContext dialogContext, Color color, Color onPrimary) {
      final theme = themeProvider.currentTheme!;
      themeProvider.applyTheme(
        theme.copyWith(
          colors: theme.colors.copyWith(primary: color, onPrimary: onPrimary),
        ),
      );
      Navigator.pop(dialogContext);
    }

    // 强调色预设 - iOS 系统颜色 + 常用强调色
    final presetColors = [
      // iOS 系统颜色
      const Color(0xFF007AFF), // iOS Blue
      const Color(0xFF34C759), // iOS Green
      const Color(0xFFFF9500), // iOS Orange
      const Color(0xFFFF3B30), // iOS Red
      const Color(0xFFAF52DE), // iOS Purple
      const Color(0xFFFF2D55), // iOS Pink
      const Color(0xFF5AC8FA), // iOS Teal
      const Color(0xFFFFCC00), // iOS Yellow
      // 更多强调色
      const Color(0xFF5856D6), // Indigo
      const Color(0xFF00C7BE), // Cyan
      const Color(0xFFFF6482), // Coral
      const Color(0xFF30B0C7), // Sky Blue
      // 中性色
      const Color(0xFF8E8E93), // iOS Gray
      const Color(0xFF636366), // Dark Gray
      const Color(0xFF48484A), // Darker Gray
      const Color(0xFF3A3A3C), // Darkest Gray
      // 深色强调色
      const Color(0xFF0A84FF), // iOS Dark Blue
      const Color(0xFF30D158), // iOS Dark Green
    ];

    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        final sheetHeight = _resolveBottomSheetHeight(
          dialogContext,
          factor: 0.58,
          minHeight: 320,
          maxHeight: 440,
        );
        return SafeArea(
          top: false,
          child: Container(
            height: sheetHeight,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Column(
              children: [
                // 标题栏
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? Colors.white10
                            : CupertinoColors.systemGrey5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('取消'),
                      ),
                      Text(
                        '强调色',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black,
                        ),
                      ),
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => applyAccent(
                          dialogContext,
                          defaultAccent.primary,
                          defaultAccent.onPrimary,
                        ),
                        child: const Text('恢复默认'),
                      ),
                    ],
                  ),
                ),
                // 当前颜色预览
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: currentColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? Colors.white24 : Colors.black12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '当前强调色',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: isDark ? Colors.white : Colors.black,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '#${currentColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white60
                                    : CupertinoColors.systemGrey,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // 预设颜色网格
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final textScaleFactor = MediaQuery.textScalerOf(
                          context,
                        ).scale(1.0);
                        final crossAxisCount =
                            constraints.maxWidth < 320 || textScaleFactor > 1.15
                            ? 4
                            : constraints.maxWidth < 420
                            ? 5
                            : 6;

                        return GridView.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: presetColors.length,
                          itemBuilder: (context, index) {
                            final color = presetColors[index];
                            final isSelected =
                                color.toARGB32() == currentColor.toARGB32();
                            return Semantics(
                              label:
                                  '颜色 #${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                              button: true,
                              selected: isSelected,
                              child: GestureDetector(
                                onTap: () => applyAccent(
                                  dialogContext,
                                  color,
                                  _swatchForeground(color),
                                ),
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSelected
                                          ? _swatchForeground(color)
                                          : (isDark
                                                ? Colors.white24
                                                : Colors.black12),
                                      width: isSelected ? 3 : 1,
                                    ),
                                  ),
                                  child: isSelected
                                      ? Icon(
                                          CupertinoIcons.checkmark,
                                          size: 18,
                                          color: _swatchForeground(color),
                                        )
                                      : null,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Color _swatchForeground(Color color) =>
      ThemeBuilderService.contrastingForeground(color);

  /// 显示颜色选择器
  void _showColorPicker(
    BuildContext context,
    String title,
    Color currentColor,
    void Function(Color) onColorSelected,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // 预设颜色列表
    final presetColors = [
      // iOS 系统颜色
      const Color(0xFFF2F2F7), // iOS 浅色分组背景
      const Color(0xFFFFFFFF), // 白色
      const Color(0xFF000000), // 黑色
      const Color(0xFF1C1C1E), // iOS 深色卡片背景
      const Color(0xFF2C2C2E), // iOS 深色次级背景
      const Color(0xFF3A3A3C), // iOS 深色三级背景
      // 护眼/阅读色
      const Color(0xFFFFF8E1), // 米黄色
      const Color(0xFFFFF3E0), // 浅橙
      const Color(0xFFE8F5E9), // 浅绿
      const Color(0xFFE3F2FD), // 浅蓝
      const Color(0xFFFCE4EC), // 浅粉
      const Color(0xFFF3E5F5), // 浅紫
      // 深色阅读背景
      const Color(0xFF1A1A2E), // 深蓝黑
      const Color(0xFF16213E), // 深蓝
      const Color(0xFF1E3D59), // 墨蓝
      const Color(0xFF2D2D2D), // 深灰
      const Color(0xFF121212), // 纯黑
      const Color(0xFF0D1B2A), // 深海蓝
    ];

    showCupertinoModalPopup(
      context: context,
      builder: (dialogContext) {
        final sheetHeight = _resolveBottomSheetHeight(
          dialogContext,
          factor: 0.58,
          minHeight: 320,
          maxHeight: 440,
        );
        return SafeArea(
          top: false,
          child: Container(
            height: sheetHeight,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1C1C1E) : Colors.white,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(12),
              ),
            ),
            child: Column(
              children: [
                // 标题栏
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: isDark
                            ? Colors.white10
                            : CupertinoColors.systemGrey5,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      CupertinoButton(
                        padding: EdgeInsets.zero,
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('取消'),
                      ),
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          color: isDark ? Colors.white : Colors.black,
                        ),
                      ),
                      const SizedBox(width: 60),
                    ],
                  ),
                ),
                // 当前颜色预览
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          color: currentColor,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isDark ? Colors.white24 : Colors.black12,
                          ),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '当前颜色',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w500,
                                color: isDark ? Colors.white : Colors.black,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '#${currentColor.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                              style: TextStyle(
                                fontSize: 13,
                                color: isDark
                                    ? Colors.white60
                                    : CupertinoColors.systemGrey,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                // 预设颜色网格
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final textScaleFactor = MediaQuery.textScalerOf(
                          context,
                        ).scale(1.0);
                        final crossAxisCount =
                            constraints.maxWidth < 320 || textScaleFactor > 1.15
                            ? 4
                            : constraints.maxWidth < 420
                            ? 5
                            : 6;

                        return GridView.builder(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: crossAxisCount,
                                crossAxisSpacing: 12,
                                mainAxisSpacing: 12,
                              ),
                          itemCount: presetColors.length,
                          itemBuilder: (context, index) {
                            final color = presetColors[index];
                            final isSelected =
                                color.toARGB32() == currentColor.toARGB32();
                            return Semantics(
                              label:
                                  '颜色 #${color.toARGB32().toRadixString(16).substring(2).toUpperCase()}',
                              button: true,
                              selected: isSelected,
                              child: GestureDetector(
                                onTap: () {
                                  onColorSelected(color);
                                  Navigator.pop(dialogContext);
                                },
                                child: Container(
                                  decoration: BoxDecoration(
                                    color: color,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: isSelected
                                          ? _swatchForeground(color)
                                          : (isDark
                                                ? Colors.white24
                                                : Colors.black12),
                                      width: isSelected ? 2 : 1,
                                    ),
                                  ),
                                  child: isSelected
                                      ? Icon(
                                          CupertinoIcons.checkmark,
                                          size: 18,
                                          color: _swatchForeground(color),
                                        )
                                      : null,
                                ),
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  void _resetTheme(BuildContext context, ThemeProvider themeProvider) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('重置主题'),
        content: const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('确定要恢复到默认主题吗？'),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () {
              themeProvider.resetToDefault();
              Navigator.pop(context);
              _showToast('已重置为默认主题');
            },
            child: const Text('重置'),
          ),
        ],
      ),
    );
  }

  Future<void> _pickBackgroundImage(
    BuildContext context,
    ThemeProvider themeProvider,
  ) async {
    try {
      final XFile? image = await _imagePicker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 2400,
        maxHeight: 3200,
        imageQuality: 90,
      );

      if (image == null) return;

      final File imageFile = File(image.path);
      final fileSize = await imageFile.length();
      if (fileSize > 10 * 1024 * 1024) {
        if (context.mounted) {
          _showToast('图片大小超过10MB，请选择更小的图片');
        }
        return;
      }

      final appDir = await getApplicationDocumentsDirectory();
      final backgroundsDir = Directory('${appDir.path}/backgrounds');
      if (!await backgroundsDir.exists()) {
        await backgroundsDir.create(recursive: true);
      }

      final fileName =
          'background_${DateTime.now().millisecondsSinceEpoch}.jpg';
      final savedPath = '${backgroundsDir.path}/$fileName';
      await imageFile.copy(savedPath);

      final updatedEffects = themeProvider.currentTheme!.effects.copyWith(
        backgroundImage: savedPath,
      );
      final updatedTheme = themeProvider.currentTheme!.copyWith(
        effects: updatedEffects,
      );
      await themeProvider.applyTheme(updatedTheme);
      await _syncReaderWallpaperFromTheme(updatedTheme);

      if (context.mounted) {
        _showToast('背景图片已设置');
      }
    } catch (e) {
      if (context.mounted) {
        _showToast('设置背景图片失败: $e');
      }
    }
  }

  void _previewBackgroundImage(
    BuildContext context,
    ThemeProvider themeProvider,
  ) {
    final backgroundPath = themeProvider.currentTheme!.effects.backgroundImage;
    if (backgroundPath == null) return;

    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        content: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Image.file(File(backgroundPath), fit: BoxFit.contain),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('关闭'),
          ),
          CupertinoDialogAction(
            isDestructiveAction: true,
            onPressed: () async {
              try {
                final file = File(backgroundPath);
                if (await file.exists()) {
                  await file.delete();
                }

                final updatedEffects = themeProvider.currentTheme!.effects
                    .copyWith(backgroundImage: null, backgroundBlur: 0.0);
                final updatedTheme = themeProvider.currentTheme!.copyWith(
                  effects: updatedEffects,
                );
                await themeProvider.applyTheme(updatedTheme);
                await _syncReaderWallpaperFromTheme(updatedTheme);

                if (context.mounted) {
                  Navigator.pop(context);
                  _showToast('背景图片已删除');
                }
              } catch (e) {
                if (context.mounted) {
                  _showToast('删除失败: $e');
                }
              }
            },
            child: const Text('删除'),
          ),
        ],
      ),
    );
  }

  Future<void> _syncReaderWallpaperFromTheme(CustomTheme theme) async {
    final prefs = await SharedPreferences.getInstance();
    final manager = ReadConfigManager(sharedPreferences: prefs);
    final config = await manager.loadReadConfig();
    final effects = theme.effects;
    await manager.saveReadConfig(
      config.copyWith(
        backgroundImage: effects.backgroundImage,
        backgroundImageBlur: effects.backgroundBlur,
        backgroundImageOpacity: effects.backgroundOpacity,
      ),
    );
  }
}
