import 'dart:convert';
import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:provider/provider.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'package:legado_ios/apis/network/theme_download_api.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/models/theme_preset.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_slider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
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
          settingsNavigationBar(context, '主题设置'),
          // 内容
          SettingsContentSliver(
            child: Consumer2<ThemeProvider, SettingsProvider>(
              builder: (context, themeProvider, settingsProvider, child) {
                final interfaceSettings = settingsProvider.interface;
                final visible = themeProvider.themeForBrightness(isDark);
                final colors = visible.colors;
                final card =
                    colors.cardBackground ??
                    Theme.of(context).cardTheme.color ??
                    colors.surface;
                final scheduled =
                    themeProvider.schedulerService.config.enableAutoSwitch;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 主题模式
                    SettingSection(
                      title: '外观与配色',
                      children: [
                        SettingDropdown<ThemeMode>(
                          title: '外观',
                          subtitle: scheduled ? '手动选择外观会关闭定时切换' : null,
                          leading: const SettingRowIcon(
                            CupertinoIcons.circle_lefthalf_fill,
                          ),
                          value: themeProvider.themeMode,
                          items: const [
                            DropdownMenuItem(
                              value: ThemeMode.system,
                              child: Text('跟随系统'),
                            ),
                            DropdownMenuItem(
                              value: ThemeMode.light,
                              child: Text('浅色'),
                            ),
                            DropdownMenuItem(
                              value: ThemeMode.dark,
                              child: Text('深色'),
                            ),
                          ],
                          onChanged: (mode) {
                            if (mode != null) {
                              saveSetting(
                                context,
                                themeProvider.setThemeMode(mode),
                                label: '外观',
                              );
                            }
                          },
                        ),
                        SettingActionTile(
                          title: '定时切换',
                          subtitle: scheduled ? '已开启' : '已关闭',
                          leading: const SettingRowIcon(CupertinoIcons.clock),
                          onTap: context.goToThemeSchedule,
                        ),
                        SettingActionTile(
                          title: '主题',
                          subtitle: visible.name,
                          leading: const SettingRowIcon(
                            CupertinoIcons.paintbrush,
                          ),
                          trailing: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: colors.background,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(
                                color: Theme.of(
                                  context,
                                ).colorScheme.outlineVariant,
                              ),
                            ),
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primary,
                                shape: BoxShape.circle,
                              ),
                              child: const SizedBox.square(dimension: 12),
                            ),
                          ),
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
                                color: colors.background,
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
                              colors.background,
                              (color) {
                                saveSetting(
                                  this.context,
                                  themeProvider.updateColors(
                                    isDark,
                                    (colors) =>
                                        colors.copyWith(background: color),
                                  ),
                                  label: '主题',
                                );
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
                                color: card,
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
                                _showColorPicker(context, '卡片色', card, (color) {
                                  saveSetting(
                                    this.context,
                                    themeProvider.updateColors(
                                      isDark,
                                      (colors) => colors.copyWith(
                                        surface: color,
                                        cardBackground: color,
                                      ),
                                    ),
                                    label: '主题',
                                  );
                                }),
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
                                color: colors.primary,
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
                            labelBuilder: (value) =>
                                '${(value * 100).round()}%',
                            onChanged: (value) {
                              final updatedTheme = themeProvider.currentTheme!
                                  .copyWith(
                                    typography: themeProvider
                                        .currentTheme!
                                        .typography
                                        .copyWith(fontScale: value),
                                  );
                              saveSetting(
                                this.context,
                                themeProvider.applyTheme(updatedTheme),
                                label: '主题',
                              );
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
                            saveSetting(
                              context,
                              settingsProvider.updateInterface(
                                (latest) => latest.copyWith(
                                  transparentStatusBar: value,
                                ),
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
                            saveSetting(
                              context,
                              settingsProvider.updateInterface(
                                (latest) =>
                                    latest.copyWith(immNavigationBar: value),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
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
                                    errorBuilder: (_, _, _) =>
                                        const Icon(CupertinoIcons.photo),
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
                                saveSetting(
                                  this.context,
                                  themeProvider.applyTheme(updatedTheme),
                                  label: '主题',
                                );
                              },
                            ),
                            SettingSlider(
                              title: '阅读壁纸不透明度',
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
                              labelBuilder: (value) =>
                                  '${(value * 100).round()}%',
                              onChanged: (value) {
                                final updatedEffects = themeProvider
                                    .currentTheme!
                                    .effects
                                    .copyWith(backgroundOpacity: value);
                                final updatedTheme = themeProvider.currentTheme!
                                    .copyWith(effects: updatedEffects);
                                saveSetting(
                                  this.context,
                                  themeProvider.applyTheme(updatedTheme),
                                  label: '主题',
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    const SizedBox(height: 16),
                    // 高级选项
                    SettingSection(
                      title: '主题管理',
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
                          showChevron: false,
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
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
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
                        themeProvider.themeForBrightness(isDark).id == theme.id;

                    return GestureDetector(
                      onTap: () {
                        Navigator.pop(context);
                        saveSetting(
                          this.context,
                          themeProvider.applyTheme(theme, stopSchedule: true),
                          label: '主题',
                        );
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
      builder: (sheet) => CupertinoActionSheet(
        title: const Text('导入主题'),
        message: const Text('选择导入方式'),
        actions: [
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(sheet);
              _importFromClipboard(context, themeProvider);
            },
            child: const Text('从剪贴板导入'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(sheet);
              _importFromUrl(context, themeProvider);
            },
            child: const Text('从网络链接导入'),
          ),
          CupertinoActionSheetAction(
            onPressed: () {
              Navigator.pop(sheet);
              _importFromFile(context, themeProvider);
            },
            child: const Text('从文件导入'),
          ),
        ],
        cancelButton: CupertinoActionSheetAction(
          isDefaultAction: true,
          onPressed: () => Navigator.pop(sheet),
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
    var url = '';

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('输入主题链接'),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: CupertinoTextField(
            onChanged: (value) => url = value,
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
            onPressed: () => Navigator.pop(context, url),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (!context.mounted || result == null || result.trim().isEmpty) return;
    try {
      _showToast('正在下载主题…');
      final text = await ThemeDownloadApi.download(result);
      if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        await _parseAndImportThemes(context, themeProvider, text);
      }
    } on FormatException catch (error) {
      _showToast(error.message);
    } catch (_) {
      _showToast('主题下载失败，请检查链接和网络');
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
        withData: true,
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.single;
      final bytes = file.bytes;
      final text = bytes != null
          ? utf8.decode(bytes)
          : await File(file.path!).readAsString();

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
      final themes = themeProvider.parseThemes(jsonText);
      if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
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
    var saving = false;
    String? failure;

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
                        onPressed: saving || !selectedThemes.contains(true)
                            ? null
                            : () async {
                                setState(() {
                                  saving = true;
                                  failure = null;
                                });
                                try {
                                  final count = await themeProvider
                                      .importThemes([
                                        for (var i = 0; i < themes.length; i++)
                                          if (selectedThemes[i]) themes[i],
                                      ]);
                                  if (!dialogContext.mounted) return;
                                  Navigator.pop(dialogContext);
                                  _showToast('成功导入 $count 个主题');
                                } catch (error) {
                                  if (!dialogContext.mounted) return;
                                  setState(() {
                                    saving = false;
                                    failure = error is FormatException
                                        ? error.message
                                        : '主题未保存，请重试';
                                  });
                                }
                              },
                        child: const Text(
                          '导入',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
                if (failure case final message?)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 4,
                    ),
                    child: Text(
                      message,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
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
                        onPressed: saving
                            ? null
                            : () {
                                final allSelected = selectedThemes.every(
                                  (e) => e,
                                );
                                setState(() {
                                  for (
                                    int i = 0;
                                    i < selectedThemes.length;
                                    i++
                                  ) {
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
                      final existing =
                          themeProvider.allThemes.any(
                            (t) => t.name == theme.name.trim(),
                          ) ||
                          themes
                              .take(index)
                              .any(
                                (item) => item.name.trim() == theme.name.trim(),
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
                                ? '同名主题将另存为副本'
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
                              onChanged: saving
                                  ? null
                                  : (value) {
                                      setState(
                                        () => selectedThemes[index] = value,
                                      );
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
      builder: (sheet) => CupertinoActionSheet(
        title: const Text('导出主题'),
        message: const Text('选择导出内容'),
        actions: [
          if (themeProvider.currentTheme != null)
            CupertinoActionSheetAction(
              onPressed: () {
                Navigator.pop(sheet);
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
                Navigator.pop(sheet);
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
          onPressed: () => Navigator.pop(sheet),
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
              try {
                await Clipboard.setData(ClipboardData(text: jsonString));
                _showToast('已复制到剪贴板');
              } catch (_) {
                _showToast('无法写入剪贴板，请重试');
              }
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
    final currentColor = themeProvider
        .themeForBrightness(isDark)
        .colors
        .primary;
    final defaultAccent =
        (isDark ? ThemePresets.defaultDark : ThemePresets.defaultLight).colors;

    void applyAccent(BuildContext dialogContext, Color color, Color onPrimary) {
      saveSetting(
        context,
        themeProvider.updateColors(
          isDark,
          (colors) => colors.copyWith(primary: color, onPrimary: onPrimary),
        ),
        label: '主题',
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
            onPressed: () async {
              Navigator.pop(context);
              final saved = await themeProvider.resetToDefault();
              _showToast(saved ? '已重置为默认主题' : '重置失败，请重试');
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
      final saved = await themeProvider.applyTheme(updatedTheme);
      if (!saved) {
        await File(savedPath).delete();
        _showToast('背景图片未保存，请重试');
        return;
      }
      _showToast('背景图片已设置');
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
          child: Image.file(
            File(backgroundPath),
            fit: BoxFit.contain,
            errorBuilder: (_, _, _) => const Text('找不到这张图片，可移除后重新选择。'),
          ),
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
                final updatedEffects = themeProvider.currentTheme!.effects
                    .copyWith(backgroundImage: null, backgroundBlur: 0.0);
                final updatedTheme = themeProvider.currentTheme!.copyWith(
                  effects: updatedEffects,
                );
                final saved = await themeProvider.applyTheme(updatedTheme);
                if (context.mounted) Navigator.pop(context);
                if (!saved) {
                  _showToast('背景图片未移除，请重试');
                  return;
                }
                // Imported themes can refer to files outside the managed folder.
                final directory = await getApplicationDocumentsDirectory();
                final file = File(backgroundPath);
                final shared = themeProvider.customThemes.any(
                  (theme) => theme.effects.backgroundImage == backgroundPath,
                );
                if (!shared &&
                    file.parent.path == '${directory.path}/backgrounds' &&
                    RegExp(
                      r'^background_[0-9]+\.jpg$',
                    ).hasMatch(file.uri.pathSegments.last) &&
                    await file.exists()) {
                  await file.delete();
                }
                _showToast('背景图片已移除');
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
}
