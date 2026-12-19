import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/providers/font_manager_provider.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';

/// 字体导入对话框
class FontImportDialog extends StatefulWidget {
  const FontImportDialog({super.key});

  @override
  State<FontImportDialog> createState() => _FontImportDialogState();
}

class _FontImportDialogState extends State<FontImportDialog> {
  bool _isImporting = false;
  String _statusMessage = '点击下方按钮选择字体文件';
  double _progress = 0.0;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final double dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.58,
      minHeight: 280,
      maxHeight: 420,
      verticalMargin: 24,
    );

    return AlertDialog(
      scrollable: true,
      title: const Text('导入字体'),
      content: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 320, maxHeight: dialogHeight),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // 状态图标
              _buildStatusIcon(),
              const SizedBox(height: 16),

              // 状态信息
              Text(
                _statusMessage,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),

              // 进度条（导入时显示）
              if (_isImporting)
                Column(
                  children: <Widget>[
                    LinearProgressIndicator(
                      value: _progress > 0 ? _progress : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _progress > 0
                          ? '${(_progress * 100).toInt()}%'
                          : '正在处理...',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ),

              // 支持的格式说明
              if (!_isImporting)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.primaryColor.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: <Widget>[
                          Icon(
                            Icons.info_outline,
                            size: 16,
                            color: theme.primaryColor,
                          ),
                          Text(
                            '支持的格式',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: theme.primaryColor,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      const Text('• TrueType 字体 (.ttf)'),
                      const Text('• OpenType 字体 (.otf)'),
                      const Text('• TrueType Collection (.ttc)'),
                      const SizedBox(height: 8),
                      Text(
                        '文件大小不超过 50MB',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.textTheme.bodySmall?.color?.withValues(
                            alpha: 0.6,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        // 取消按钮
        TextButton(
          onPressed: _isImporting
              ? null
              : () => Navigator.of(context).pop(false),
          child: const Text('取消'),
        ),

        // 选择文件按钮
        if (!_isImporting)
          ElevatedButton.icon(
            onPressed: _pickAndImportFont,
            icon: const Icon(Icons.folder_open),
            label: const Text('选择文件'),
          ),
      ],
    );
  }

  /// 构建状态图标
  Widget _buildStatusIcon() {
    if (_isImporting) {
      return const SizedBox(
        width: 48,
        height: 48,
        child: CircularProgressIndicator(),
      );
    }

    return Icon(
      Icons.cloud_upload,
      size: 48,
      color: Theme.of(context).primaryColor,
    );
  }

  /// 选择并导入字体
  Future<void> _pickAndImportFont() async {
    try {
      // 打开文件选择器
      final FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: <String>['ttf', 'otf', 'ttc'],
        dialogTitle: '选择字体文件',
      );

      if (result == null || result.files.single.path == null) {
        return;
      }

      final String filePath = result.files.single.path!;
      final String fileName = result.files.single.name;

      setState(() {
        _isImporting = true;
        _statusMessage = '正在导入 $fileName...';
        _progress = 0.0;
      });

      // 模拟进度更新
      _simulateProgress();

      // 导入字体
      if (!mounted) {
        return;
      }

      final FontManagerProvider provider = context.read<FontManagerProvider>();
      final bool success = await provider.importFont(filePath);

      if (!mounted) {
        return;
      }

      setState(() {
        _isImporting = false;
        _progress = 1.0;
        _statusMessage = success ? '导入成功!' : '导入失败，请检查字体文件';
      });

      // 延迟关闭对话框
      await Future<void>.delayed(const Duration(seconds: 1));

      if (!mounted) {
        return;
      }

      Navigator.of(context).pop(success);
    } catch (e) {
      if (!mounted) {
        return;
      }

      setState(() {
        _isImporting = false;
        _statusMessage = '导入失败: ${e.toString()}';
      });

      // 延迟后允许重试
      await Future<void>.delayed(const Duration(seconds: 2));

      if (!mounted) {
        return;
      }

      setState(() {
        _statusMessage = '点击下方按钮选择字体文件';
      });
    }
  }

  /// 模拟进度更新
  Future<void> _simulateProgress() async {
    for (int i = 1; i <= 10; i++) {
      if (!_isImporting || !mounted) {
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
      if (mounted) {
        setState(() {
          _progress = i / 10;
        });
      }
    }
  }
}
