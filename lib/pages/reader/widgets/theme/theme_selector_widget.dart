import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/reading/theme/reader_theme.dart';
import 'package:legado_ios/services/reading/theme/theme_service.dart';

/// 主题选择器 Widget
///
/// 展示所有可用主题，支持切换和预览
class ThemeSelectorWidget extends StatelessWidget {
  const ThemeSelectorWidget({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ThemeService>(
      builder:
          (BuildContext context, ThemeService themeService, Widget? child) {
            final textScaleFactor =
                MediaQuery.textScalerOf(context).scale(12) / 12;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // 跟随系统开关
                SwitchListTile(
                  title: const Text('跟随系统'),
                  subtitle: const Text('自动切换日间/夜间模式'),
                  value: themeService.followSystem,
                  onChanged: (bool value) async {
                    if (value) {
                      await themeService.enableFollowSystem();
                      if (!context.mounted) return;
                      // 立即根据系统亮度更新
                      final Brightness brightness = MediaQuery.of(
                        context,
                      ).platformBrightness;
                      themeService.updateThemeBySystemBrightness(brightness);
                    } else {
                      await themeService.disableFollowSystem();
                    }
                  },
                ),
                const Divider(),

                // 主题网格
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final crossAxisCount =
                          constraints.maxWidth < 360 || textScaleFactor > 1.15
                          ? 2
                          : constraints.maxWidth > 720
                          ? 4
                          : 3;
                      final childAspectRatio = crossAxisCount == 2
                          ? 1.02
                          : 1.18;

                      return GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: crossAxisCount,
                          crossAxisSpacing: 12,
                          mainAxisSpacing: 12,
                          childAspectRatio: childAspectRatio,
                        ),
                        itemCount: themeService.allThemes.length,
                        itemBuilder: (BuildContext context, int index) {
                          final ReaderTheme theme =
                              themeService.allThemes[index];
                          final bool isSelected =
                              theme.id == themeService.currentTheme.id;

                          return GestureDetector(
                            onTap: () => themeService.setTheme(theme),
                            child: _ThemePreviewCard(
                              theme: theme,
                              isSelected: isSelected,
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            );
          },
    );
  }
}

/// 主题预览卡片
class _ThemePreviewCard extends StatelessWidget {
  final ReaderTheme theme;
  final bool isSelected;

  const _ThemePreviewCard({required this.theme, required this.isSelected});

  @override
  Widget build(BuildContext context) {
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(12) / 12;

    // 使用系统主题的 primary 颜色作为选中指示，确保在任何背景下都可见
    final primaryColor = Theme.of(context).colorScheme.primary;

    // 计算与背景色的对比色，用于选中边框
    // 如果背景色亮度高，使用深色边框；反之使用浅色边框
    final bgLuminance = theme.backgroundColor.computeLuminance();
    final fallbackBorderColor = bgLuminance > 0.5
        ? const Color(0xFF1976D2) // 深蓝色
        : const Color(0xFF64B5F6); // 浅蓝色

    // 选中边框颜色：优先使用系统 primary，但确保与背景有足够对比
    final selectedBorderColor =
        _hasGoodContrast(primaryColor, theme.backgroundColor)
        ? primaryColor
        : fallbackBorderColor;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact =
            constraints.maxWidth < 120 ||
            constraints.maxHeight < 96 ||
            textScaleFactor > 1.1;

        return Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 6 : 8,
            vertical: compact ? 8 : 10,
          ),
          decoration: BoxDecoration(
            color: theme.backgroundColor,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: isSelected ? selectedBorderColor : theme.dividerColor,
              width: isSelected ? 3 : 1,
            ),
            boxShadow: isSelected
                ? <BoxShadow>[
                    BoxShadow(
                      color: selectedBorderColor.withValues(alpha: 0.4),
                      blurRadius: 10,
                      spreadRadius: 1,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                '文',
                style: TextStyle(
                  color: theme.textColor,
                  fontSize: compact ? 28 : 32,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                theme.name,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: theme.textColor,
                  fontSize: compact ? 11 : 12,
                ),
                maxLines: compact ? 2 : 1,
                overflow: TextOverflow.ellipsis,
              ),
              if (isSelected)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Icon(
                    Icons.check_circle,
                    color: selectedBorderColor,
                    size: 16,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// 检查两个颜色之间是否有足够的对比度
  bool _hasGoodContrast(Color foreground, Color background) {
    final fgLuminance = foreground.computeLuminance();
    final bgLuminance = background.computeLuminance();
    final lighter = fgLuminance > bgLuminance ? fgLuminance : bgLuminance;
    final darker = fgLuminance > bgLuminance ? bgLuminance : fgLuminance;
    // WCAG 建议的对比度至少 3:1
    final contrastRatio = (lighter + 0.05) / (darker + 0.05);
    return contrastRatio >= 3.0;
  }
}
