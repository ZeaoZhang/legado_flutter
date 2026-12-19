import 'package:flutter/material.dart';

import 'package:legado_ios/models/font_info.dart';

/// 字体列表项组件
class FontListItem extends StatelessWidget {
  const FontListItem({
    super.key,
    required this.font,
    this.isSelected = false,
    this.onTap,
    this.onDelete,
    this.onPreview,
  });

  /// 字体信息
  final FontInfo font;

  /// 是否选中
  final bool isSelected;

  /// 点击回调
  final VoidCallback? onTap;

  /// 删除回调（仅自定义字体显示）
  final VoidCallback? onDelete;

  /// 预览回调
  final VoidCallback? onPreview;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      elevation: isSelected ? 4 : 1,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bool useCompactLayout =
                  constraints.maxWidth < 400 && _hasTrailingContent;
              final Widget fontInfo = _buildFontInfo(
                theme,
                allowWrap: useCompactLayout,
              );

              if (useCompactLayout) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        _buildFontIcon(theme),
                        const SizedBox(width: 12),
                        Expanded(child: fontInfo),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: _buildTrailing(theme),
                    ),
                  ],
                );
              }

              return Row(
                children: <Widget>[
                  // 字体图标
                  _buildFontIcon(theme),
                  const SizedBox(width: 12),

                  // 字体信息
                  Expanded(child: fontInfo),
                  const SizedBox(width: 12),

                  // 右侧操作按钮
                  _buildTrailing(theme),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// 是否存在右侧操作内容
  bool get _hasTrailingContent =>
      onPreview != null ||
      (font.type == FontType.custom && onDelete != null) ||
      isSelected;

  /// 构建字体信息
  Widget _buildFontInfo(ThemeData theme, {required bool allowWrap}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // 字体名称（使用该字体显示）
        Text(
          font.name,
          style: TextStyle(
            fontFamily: font.family,
            fontSize: 16,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            color: isSelected ? theme.primaryColor : null,
          ),
          maxLines: allowWrap ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 4),

        // 字体详情
        Text(
          _getSubtitle(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.textTheme.bodySmall?.color?.withValues(alpha: 0.6),
          ),
          maxLines: allowWrap ? 2 : 1,
          overflow: TextOverflow.ellipsis,
        ),
      ],
    );
  }

  /// 构建字体图标
  Widget _buildFontIcon(ThemeData theme) {
    IconData iconData;
    Color iconColor;

    switch (font.type) {
      case FontType.system:
        iconData = Icons.phone_android;
        iconColor = theme.colorScheme.primary;
        break;
      case FontType.builtin:
        iconData = Icons.font_download;
        iconColor = Colors.green;
        break;
      case FontType.custom:
        iconData = Icons.folder;
        iconColor = Colors.orange;
        break;
    }

    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: iconColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(iconData, color: iconColor, size: 24),
    );
  }

  /// 获取副标题文本
  String _getSubtitle() {
    switch (font.type) {
      case FontType.system:
        return '系统字体';
      case FontType.builtin:
        return '内置字体';
      case FontType.custom:
        final String size = font.getFormattedFileSize();
        final String time = font.getFormattedImportTime();
        return '$size · $time';
    }
  }

  /// 构建右侧操作按钮
  Widget _buildTrailing(ThemeData theme) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        // 预览按钮
        if (onPreview != null)
          _buildActionIconButton(
            icon: const Icon(Icons.visibility_outlined),
            tooltip: '预览',
            onPressed: onPreview,
          ),

        // 删除按钮（仅自定义字体）
        if (font.type == FontType.custom && onDelete != null)
          _buildActionIconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: '删除',
            color: Colors.red,
            onPressed: onDelete,
          ),

        // 选中标记
        if (isSelected)
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Icon(
              Icons.check_circle,
              semanticLabel: '已选中',
              color: theme.primaryColor,
              size: 22,
            ),
          )
        else
          const SizedBox(width: 20),
      ],
    );
  }

  /// 构建紧凑操作按钮，避免在窄屏下挤占过多空间
  Widget _buildActionIconButton({
    required Widget icon,
    required String tooltip,
    required VoidCallback? onPressed,
    Color? color,
  }) {
    return IconButton(
      icon: icon,
      iconSize: 20,
      tooltip: tooltip,
      color: color,
      visualDensity: VisualDensity.standard,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      splashRadius: 24,
      onPressed: onPressed,
    );
  }
}
