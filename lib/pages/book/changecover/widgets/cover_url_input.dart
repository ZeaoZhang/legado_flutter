import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/change_cover_provider.dart';

/// 自定义URL输入组件
/// 提供URL输入框、验证和预览功能
class CoverUrlInput extends StatefulWidget {
  const CoverUrlInput({super.key});

  @override
  State<CoverUrlInput> createState() => _CoverUrlInputState();
}

class _CoverUrlInputState extends State<CoverUrlInput> {
  final TextEditingController _urlController = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void dispose() {
    _urlController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Consumer<ChangeCoverProvider>(
      builder: (context, provider, child) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '自定义封面URL',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 12),

            // URL输入框
            TextField(
              controller: _urlController,
              focusNode: _focusNode,
              decoration: InputDecoration(
                hintText: '请输入图片URL',
                prefixIcon: const Icon(Icons.link),
                suffixIcon: _urlController.text.isNotEmpty
                    ? IconButton(
                        tooltip: '清空封面链接',
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _urlController.clear();
                          provider.setCustomUrl('');
                        },
                      )
                    : null,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                errorText: provider.errorMessage,
              ),
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              onChanged: (value) {
                provider.setCustomUrl(value);
              },
              onSubmitted: (value) async {
                if (value.isNotEmpty) {
                  await provider.validateImageUrl(value);
                }
              },
            ),
            const SizedBox(height: 12),

            // 验证按钮
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed:
                        provider.isLoading || _urlController.text.trim().isEmpty
                        ? null
                        : () async {
                            await provider.validateImageUrl(
                              _urlController.text.trim(),
                            );
                          },
                    icon: provider.isLoading
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.check_circle_outline),
                    label: Text(provider.isLoading ? '验证中...' : '验证URL'),
                  ),
                ),
                const SizedBox(width: 12),

                // 粘贴按钮
                ElevatedButton.icon(
                  onPressed: () => _pasteFromClipboard(provider),
                  icon: const Icon(Icons.content_paste),
                  label: const Text('粘贴'),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // 帮助提示
            Builder(
              builder: (context) {
                final primaryColor = Theme.of(context).colorScheme.primary;
                return Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: primaryColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: primaryColor.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.info_outline, color: primaryColor, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '请输入有效的图片URL，支持jpg、png、webp等格式',
                          style: TextStyle(fontSize: 12, color: primaryColor),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
            const SizedBox(height: 16),

            // 预览区域
            if (provider.newCoverUrl != null && provider.canSave)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    '封面预览',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 280,
                    width: double.infinity,
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.network(
                        provider.newCoverUrl!,
                        fit: BoxFit.contain,
                        loadingBuilder: (context, child, loadingProgress) {
                          if (loadingProgress == null) return child;

                          return Center(
                            child: CircularProgressIndicator(
                              value: loadingProgress.expectedTotalBytes != null
                                  ? loadingProgress.cumulativeBytesLoaded /
                                        loadingProgress.expectedTotalBytes!
                                  : null,
                            ),
                          );
                        },
                        errorBuilder: (context, error, stackTrace) {
                          return Center(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.broken_image,
                                  size: 64,
                                  color: colors.onSurfaceVariant,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  '加载失败',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                    fontSize: 14,
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ],
              ),
          ],
        );
      },
    );
  }

  /// 从剪贴板粘贴
  Future<void> _pasteFromClipboard(ChangeCoverProvider provider) async {
    // Flutter 3.x 使用 Clipboard.getData
    try {
      final clipboardData = await Clipboard.getData(Clipboard.kTextPlain);
      if (clipboardData != null && clipboardData.text != null) {
        _urlController.text = clipboardData.text!;
        provider.setCustomUrl(clipboardData.text!);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('粘贴失败')));
      }
    }
  }
}
