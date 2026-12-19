import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/widgets/app_restart.dart';

/// 全局致命错误展示页（替代默认红屏）
///
/// 目标：
/// - 让用户在发生 UI 异常时仍然“可操作”（返回/重启）
/// - 提供基础的错误信息复制能力，便于排查
class AppFatalErrorView extends StatelessWidget {
  final FlutterErrorDetails details;

  const AppFatalErrorView({super.key, required this.details});

  @override
  Widget build(BuildContext context) {
    final exceptionText = details.exceptionAsString();
    final stackText = details.stack?.toString() ?? '';
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Material(
      color: colors.surface,
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Icon(Icons.error_outline, size: 32, color: colors.error),
              const SizedBox(height: 12),
              Text(
                '应用发生错误',
                textAlign: TextAlign.center,
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: SelectableText(
                      exceptionText,
                      textAlign: TextAlign.left,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  if (kDebugMode && stackText.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainer,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: SelectableText(
                        stackText,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: () async {
                      try {
                        await Clipboard.setData(
                          ClipboardData(
                            text: stackText.isEmpty
                                ? exceptionText
                                : '$exceptionText\n\n$stackText',
                          ),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('错误信息已复制')),
                          );
                        }
                      } catch (e) {
                        AppLogger.instance.debug(
                          '[AppFatalErrorView] 复制失败: $e',
                        );
                      }
                    },
                    child: const Text('复制错误'),
                  ),
                  OutlinedButton(
                    onPressed: () async {
                      final navigator = Navigator.maybeOf(context);
                      final popped = await navigator?.maybePop() ?? false;
                      if (!popped) {
                        AppRestart.restart(reason: 'fatal_error_back_fallback');
                      }
                    },
                    child: const Text('返回'),
                  ),
                  FilledButton(
                    onPressed: () {
                      AppRestart.restart(reason: 'fatal_error_restart');
                    },
                    child: const Text('重启应用'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
