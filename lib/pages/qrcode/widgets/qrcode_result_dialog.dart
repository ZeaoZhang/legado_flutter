import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/services/qrcode/qrcode_service.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';

/// QR code result dialog
/// Shows the scanned QR code content and provides import/copy actions
class QRCodeResultDialog extends StatelessWidget {
  final QRCodeResult result;
  final VoidCallback onImport;
  final VoidCallback onCancel;

  const QRCodeResultDialog({
    super.key,
    required this.result,
    required this.onImport,
    required this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final colorTokens = AppColorTokens.of(context);
    return AlertDialog(
      scrollable: true,
      title: LayoutBuilder(
        builder: (context, constraints) {
          final titleIcon = Icon(
            result.typeIcon,
            color: result.isValid ? colorTokens.success : colorTokens.error,
          );
          final titleText = Text(
            result.isValid ? '扫描成功' : '扫描失败',
            style: const TextStyle(fontSize: 18),
          );

          if (constraints.maxWidth < 280) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [titleIcon, const SizedBox(height: 12), titleText],
            );
          }

          return Row(
            children: [
              titleIcon,
              const SizedBox(width: 12),
              Expanded(child: titleText),
            ],
          );
        },
      ),
      content: SingleChildScrollView(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Type info
              _buildInfoRow(
                context,
                '类型',
                result.typeDisplayName,
                icon: result.typeIcon,
              ),

              const SizedBox(height: 12),

              // Content preview
              if (result.isValid) ...[
                _buildInfoRow(
                  context,
                  '内容',
                  _getContentPreview(result),
                  icon: Icons.description,
                ),
              ],

              // Error message
              if (!result.isValid && result.errorMessage != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorTokens.errorLight,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: colorTokens.error.withValues(alpha: 0.3),
                    ),
                  ),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final errorIcon = Icon(
                        Icons.error_outline,
                        color: colorTokens.error,
                        size: 20,
                      );
                      final errorText = Text(
                        result.errorMessage!,
                        style: TextStyle(
                          color: colorTokens.error,
                          fontSize: 12,
                        ),
                      );

                      if (constraints.maxWidth < 260) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            errorIcon,
                            const SizedBox(height: 8),
                            errorText,
                          ],
                        );
                      }

                      return Row(
                        children: [
                          errorIcon,
                          const SizedBox(width: 8),
                          Expanded(child: errorText),
                        ],
                      );
                    },
                  ),
                ),
              ],

              // Source URL (for legado:// URLs)
              if (result.sourceUrl != null) ...[
                const SizedBox(height: 12),
                _buildInfoRow(
                  context,
                  '来源',
                  result.sourceUrl!,
                  icon: Icons.link,
                ),
              ],

              // Batch info
              if (result.isBatch) ...[
                const SizedBox(height: 12),
                Builder(
                  builder: (context) {
                    final primaryColor = Theme.of(context).colorScheme.primary;
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: primaryColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: primaryColor.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Wrap(
                        spacing: 4,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Icon(
                            Icons.collections,
                            size: 16,
                            color: primaryColor,
                          ),
                          Text(
                            '批量导入',
                            style: TextStyle(color: primaryColor, fontSize: 12),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        // Copy button (always available)
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: result.content));
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text('已复制到剪贴板')));
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制'),
        ),

        // Cancel button
        TextButton(onPressed: onCancel, child: const Text('取消')),

        // Import button (only for importable types)
        if (result.canImport)
          FilledButton(onPressed: onImport, child: const Text('导入')),
      ],
    );
  }

  /// Build info row
  Widget _buildInfoRow(
    BuildContext context,
    String label,
    String value, {
    IconData? icon,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 4,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 16,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surfaceContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            value,
            style: const TextStyle(fontSize: 13, fontFamily: 'monospace'),
            maxLines: 5,
          ),
        ),
      ],
    );
  }

  /// Get content preview
  String _getContentPreview(QRCodeResult result) {
    final content = result.content;

    // For JSON data, show pretty-printed preview
    if (result.jsonData != null) {
      if (result.jsonData is Map) {
        final map = result.jsonData as Map<String, dynamic>;
        if (result.type == QRCodeType.bookSource) {
          return map['bookSourceName'] ?? '未命名书源';
        } else if (result.type == QRCodeType.rssSource) {
          return map['sourceName'] ?? '未命名订阅源';
        } else if (result.type == QRCodeType.replaceRule) {
          return map['name'] ?? '未命名规则';
        }
      } else if (result.jsonData is List) {
        final list = result.jsonData as List;
        return '共 ${list.length} 项';
      }
    }

    // For URLs, show full URL
    if (result.type == QRCodeType.url || result.sourceUrl != null) {
      return result.sourceUrl ?? content;
    }

    // For text, show first 200 characters
    if (content.length > 200) {
      return '${content.substring(0, 200)}...';
    }

    return content;
  }
}
