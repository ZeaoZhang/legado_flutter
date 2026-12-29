import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/change_cover_provider.dart';

/// 封面来源选择器组件
/// 提供三种封面来源选择：相册、自定义URL、恢复默认
class CoverSourceSelector extends StatelessWidget {
  const CoverSourceSelector({super.key});

  @override
  Widget build(BuildContext context) {
    return Consumer<ChangeCoverProvider>(
      builder: (context, provider, child) {
        return Column(
          children: [
            // 第一行：相册选择和自定义URL
            Row(
              children: [
                Expanded(
                  child: _buildSourceButton(
                    context: context,
                    icon: Icons.photo_library,
                    label: '从相册选择',
                    source: CoverSource.gallery,
                    currentSource: provider.currentSource,
                    onTap: () => _handleGalleryTap(context, provider),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _buildSourceButton(
                    context: context,
                    icon: Icons.link,
                    label: '自定义URL',
                    source: CoverSource.customUrl,
                    currentSource: provider.currentSource,
                    onTap: () => provider.switchSource(CoverSource.customUrl),
                  ),
                ),
              ],
            ),
            if (provider.book.customCoverUrl?.trim().isNotEmpty == true) ...[
              const SizedBox(height: 12),
              _buildSourceButton(
                context: context,
                icon: Icons.restore,
                label: '恢复默认封面',
                source: CoverSource.useDefault,
                currentSource: provider.currentSource,
                fullWidth: true,
                onTap: () => _handleRestoreDefault(context, provider),
              ),
            ],
          ],
        );
      },
    );
  }

  /// 构建来源选择按钮
  Widget _buildSourceButton({
    required BuildContext context,
    required IconData icon,
    required String label,
    required CoverSource source,
    required CoverSource currentSource,
    required VoidCallback onTap,
    bool fullWidth = false,
  }) {
    final bool isSelected = currentSource == source;
    final ColorScheme colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      selected: isSelected,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: fullWidth ? double.infinity : null,
          constraints: const BoxConstraints(minHeight: 80),
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            color: isSelected
                ? colorScheme.primaryContainer
                : colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? colorScheme.primary : Colors.transparent,
              width: 2,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 32,
                color: isSelected
                    ? colorScheme.onPrimaryContainer
                    : colorScheme.onSurfaceVariant,
              ),
              const SizedBox(height: 4),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected
                      ? colorScheme.onPrimaryContainer
                      : colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 处理相册选择点击
  Future<void> _handleGalleryTap(
    BuildContext context,
    ChangeCoverProvider provider,
  ) async {
    provider.switchSource(CoverSource.gallery);
    await provider.pickFromGallery();

    if (provider.errorMessage != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(provider.errorMessage!),
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  /// 处理恢复默认封面点击
  Future<void> _handleRestoreDefault(
    BuildContext context,
    ChangeCoverProvider provider,
  ) async {
    // 显示确认对话框
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('恢复默认封面'),
        content: const Text('确定要清除自定义封面并恢复使用默认封面吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      provider.switchSource(CoverSource.useDefault);
    }
  }
}
