import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/ui/theme/app_spacing.dart';
import 'package:legado_ios/ui/components/scale_tap_widget.dart';

/// 空状态组件
/// 用于显示列表为空时的友好提示
class EmptyStateWidget extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final List<EmptyStateAction>? actions;

  const EmptyStateWidget({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actions,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Semantics(
      label: '$title${message != null ? ', $message' : ''}',
      container: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.xl),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              // 图标 - 装饰性元素，对屏幕阅读器隐藏
              ExcludeSemantics(
                child: Icon(
                  icon,
                  size: 32,
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // 标题
              Text(
                title,
                style: theme.textTheme.titleLarge,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),

              // 描述信息
              if (message != null) ...[
                const SizedBox(height: AppSpacing.sm),
                Text(
                  message!,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: colorScheme.onSurfaceVariant,
                  ),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ],

              // 操作按钮
              if (actions != null && actions!.isNotEmpty) ...[
                const SizedBox(height: AppSpacing.xl),
                Semantics(
                  container: true,
                  label: '快速操作',
                  child: Wrap(
                    spacing: AppSpacing.md,
                    runSpacing: AppSpacing.sm,
                    alignment: WrapAlignment.center,
                    children: actions!.map((action) {
                      if (action.isPrimary) {
                        return ScaleTapWidget(
                          onTap: action.onPressed,
                          child: Semantics(
                            button: true,
                            label: action.label,
                            hint: action.icon != null ? '主要操作' : null,
                            child: CupertinoButton.filled(
                              onPressed: action.onPressed,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (action.icon != null) ...[
                                    ExcludeSemantics(
                                      child: Icon(action.icon, size: 20),
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                  ],
                                  Flexible(
                                    child: Text(
                                      action.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      } else {
                        return ScaleTapWidget(
                          onTap: action.onPressed,
                          child: Semantics(
                            button: true,
                            label: action.label,
                            child: CupertinoButton(
                              onPressed: action.onPressed,
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpacing.lg,
                                vertical: AppSpacing.sm,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (action.icon != null) ...[
                                    ExcludeSemantics(
                                      child: Icon(action.icon, size: 20),
                                    ),
                                    const SizedBox(width: AppSpacing.xs),
                                  ],
                                  Flexible(
                                    child: Text(
                                      action.label,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }
                    }).toList(),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 空状态操作按钮
class EmptyStateAction {
  final String label;
  final IconData? icon;
  final VoidCallback onPressed;
  final bool isPrimary;

  const EmptyStateAction({
    required this.label,
    this.icon,
    required this.onPressed,
    this.isPrimary = false,
  });
}
