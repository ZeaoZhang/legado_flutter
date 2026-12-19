import 'package:flutter/material.dart';
import 'package:legado_ios/models/custom_theme.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// Dialog for previewing a theme before applying
class ThemePreviewDialog extends StatelessWidget {
  final CustomTheme theme;
  final VoidCallback? onApply;

  const ThemePreviewDialog({super.key, required this.theme, this.onApply});

  @override
  Widget build(BuildContext context) {
    final themeData = ThemeBuilderService.buildThemeData(theme);

    return Dialog(
      child: Theme(
        data: themeData,
        child: Container(
          constraints: BoxConstraints(
            maxWidth: 400,
            maxHeight: ResponsiveUtils.resolvePanelHeight(
              context,
              factor: 0.72,
              minHeight: 320,
              maxHeight: 600,
            ),
          ),
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              // Preview header
              Container(
                color: theme.colors.primary,
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.palette, color: theme.colors.onPrimary),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            theme.name,
                            style: TextStyle(
                              color: theme.colors.onPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          if (theme.description != null)
                            Text(
                              theme.description!,
                              style: TextStyle(
                                color: theme.colors.onPrimary,
                                fontSize: 12,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: '关闭主题预览',
                      icon: Icon(Icons.close, color: theme.colors.onPrimary),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),

              Container(
                color: theme.colors.background,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Sample card
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '示例卡片',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: theme.colors.onSurface,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '这是一段示例文本，用于展示主题的文本颜色和排版效果。',
                              style: TextStyle(color: theme.colors.onSurface),
                            ),
                          ],
                        ),
                      ),
                    ),

                    const SizedBox(height: 16),

                    // Color palette
                    Text(
                      '色彩预览',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: theme.colors.onBackground,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _buildColorChip(themeData, '主色', theme.colors.primary),
                        _buildColorChip(
                          themeData,
                          '辅助色',
                          theme.colors.secondary,
                        ),
                        _buildColorChip(
                          themeData,
                          '背景',
                          theme.colors.background,
                        ),
                        _buildColorChip(themeData, '表面', theme.colors.surface),
                        _buildColorChip(themeData, '错误', theme.colors.error),
                      ],
                    ),

                    const SizedBox(height: 16),

                    // Theme details
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _buildDetailRow('分类', theme.category.displayName),
                            _buildDetailRow('模式', theme.isDark ? '深色' : '浅色'),
                            _buildDetailRow(
                              '字体缩放',
                              '${theme.typography.fontScale}x',
                            ),
                            _buildDetailRow(
                              '圆角半径',
                              '${theme.spacing.borderRadius}px',
                            ),
                            if (theme.author != null)
                              _buildDetailRow('作者', theme.author!),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // Action buttons
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: theme.colors.surface,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.1),
                      blurRadius: 4,
                      offset: const Offset(0, -2),
                    ),
                  ],
                ),
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(onApply == null ? '继续编辑' : '取消'),
                    ),
                    if (onApply != null)
                      ElevatedButton(
                        onPressed: onApply,
                        child: const Text('应用主题'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildColorChip(ThemeData themeData, String label, Color color) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: Colors.grey.shade300),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: themeData.textTheme.labelSmall?.copyWith(
            color: theme.colors.onBackground,
          ),
          textAlign: TextAlign.center,
        ),
      ],
    );
  }

  Widget _buildDetailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(child: Text(value, textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}
