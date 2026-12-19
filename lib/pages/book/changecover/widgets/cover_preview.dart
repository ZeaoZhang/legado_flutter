import 'dart:io';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/change_cover_provider.dart';

/// 封面预览组件
/// 显示新选择的封面预览，支持网络图片和本地图片
class CoverPreview extends StatelessWidget {
  const CoverPreview({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Consumer<ChangeCoverProvider>(
      builder: (context, provider, child) {
        if (provider.newCoverUrl == null) {
          return const SizedBox.shrink();
        }

        return Column(
          children: [
            // 封面预览容器
            LayoutBuilder(
              builder: (context, constraints) {
                final previewHeight = (constraints.maxWidth * 1.1).clamp(
                  180.0,
                  280.0,
                );

                return SizedBox(
                  width: double.infinity,
                  height: previewHeight,
                  child: Container(
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: colors.outlineVariant),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: _buildCoverImage(provider, colors),
                    ),
                  ),
                );
              },
            ),
            const SizedBox(height: 8),

            // 加载指示器
            if (provider.isLoading)
              const Padding(
                padding: EdgeInsets.all(8.0),
                child: CircularProgressIndicator(),
              ),

            // 错误提示
            if (provider.errorMessage != null)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Text(
                  provider.errorMessage!,
                  style: TextStyle(color: colors.error, fontSize: 12),
                  textAlign: TextAlign.center,
                ),
              ),

            // 封面信息
            if (provider.newCoverUrl != null && !provider.isLoading)
              Padding(
                padding: const EdgeInsets.all(8.0),
                child: Text(
                  _getCoverSourceInfo(provider),
                  style: TextStyle(fontSize: 12, color: colors.onSurfaceVariant),
                  textAlign: TextAlign.center,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        );
      },
    );
  }

  /// 构建封面图片
  Widget _buildCoverImage(ChangeCoverProvider provider, ColorScheme colors) {
    final String coverUrl = provider.newCoverUrl!;

    // 判断是本地文件还是网络URL
    if (coverUrl.startsWith('http://') || coverUrl.startsWith('https://')) {
      // 网络图片
      return Image.network(
        coverUrl,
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
          return _buildErrorPlaceholder('加载失败', colors);
        },
      );
    } else {
      // 本地文件
      final File imageFile = File(coverUrl);
      if (imageFile.existsSync()) {
        return Image.file(
          imageFile,
          fit: BoxFit.contain,
          errorBuilder: (context, error, stackTrace) {
            return _buildErrorPlaceholder('加载失败', colors);
          },
        );
      } else {
        return _buildErrorPlaceholder('文件不存在', colors);
      }
    }
  }

  /// 构建错误占位符
  Widget _buildErrorPlaceholder(String message, ColorScheme colors) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.broken_image, size: 64, color: colors.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(
            message,
            style: TextStyle(color: colors.onSurfaceVariant, fontSize: 14),
          ),
        ],
      ),
    );
  }

  /// 获取封面来源信息
  String _getCoverSourceInfo(ChangeCoverProvider provider) {
    final String coverUrl = provider.newCoverUrl!;

    switch (provider.currentSource) {
      case CoverSource.gallery:
        return '来源：相册';
      case CoverSource.customUrl:
        return '来源：自定义URL\n$coverUrl';
      case CoverSource.useDefault:
        return '使用默认封面';
    }
  }
}
