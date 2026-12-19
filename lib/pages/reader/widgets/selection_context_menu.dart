import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/reader/reader_state_provider.dart';

/// 文本选择上下文菜单
///
/// 提供复制、搜索、分享等操作
///
/// UI 特点：
/// - 跟随阅读背景色
/// - 圆角卡片设计
/// - 流畅的动画效果
class SelectionContextMenu extends StatelessWidget {
  /// 选中的文本
  final String selectedText;

  /// 菜单显示位置（可选，用于智能定位）
  final Offset? position;

  /// 复制回调
  final VoidCallback? onCopy;

  /// 搜索回调
  final VoidCallback? onSearch;

  /// 分享回调
  final VoidCallback? onShare;

  /// 朗读回调
  final VoidCallback? onSpeak;

  /// 添加书签回调
  final VoidCallback? onAddBookmark;

  /// 取消回调
  final VoidCallback? onCancel;

  const SelectionContextMenu({
    super.key,
    required this.selectedText,
    this.position,
    this.onCopy,
    this.onSearch,
    this.onShare,
    this.onSpeak,
    this.onAddBookmark,
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<ReaderStateProvider>();
    final config = provider.readConfig;

    // 跟随阅读背景色
    final bgColor = config.backgroundColor;
    final textColor = config.textColor;
    final accentColor = CupertinoColors.activeBlue;

    return Container(
      decoration: BoxDecoration(
        color: bgColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(25),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 拖动指示器
            _buildDragHandle(textColor),

            // 标题栏（显示选中文本预览）
            _buildHeader(context, textColor),

            // 菜单项
            _buildMenuGrid(context, textColor, accentColor),

            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Widget _buildDragHandle(Color textColor) {
    return Container(
      margin: const EdgeInsets.only(top: 8, bottom: 4),
      width: 36,
      height: 4,
      decoration: BoxDecoration(
        color: textColor.withAlpha(40),
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildHeader(BuildContext context, Color textColor) {
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;
    final closeButton = _HeaderButton(
      icon: CupertinoIcons.xmark,
      textColor: textColor,
      onTap: onCancel ?? () {},
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact = constraints.maxWidth < 320 || textScaleFactor > 1.1;
          final preview = Text(
            _getPreviewText(),
            style: TextStyle(fontSize: 14, color: textColor.withAlpha(180)),
            maxLines: isCompact ? 3 : 2,
            overflow: TextOverflow.ellipsis,
          );

          if (isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.text_quote,
                      size: 18,
                      color: textColor.withAlpha(150),
                    ),
                    const Spacer(),
                    closeButton,
                  ],
                ),
                const SizedBox(height: 8),
                preview,
              ],
            );
          }

          return Row(
            children: [
              Icon(
                CupertinoIcons.text_quote,
                size: 18,
                color: textColor.withAlpha(150),
              ),
              const SizedBox(width: 8),
              Expanded(child: preview),
              closeButton,
            ],
          );
        },
      ),
    );
  }

  Widget _buildMenuGrid(
    BuildContext context,
    Color textColor,
    Color accentColor,
  ) {
    final items = <_MenuItem>[];

    if (onCopy != null) {
      items.add(
        _MenuItem(icon: CupertinoIcons.doc_on_doc, label: '复制', onTap: onCopy!),
      );
    }
    if (onSearch != null) {
      items.add(
        _MenuItem(icon: CupertinoIcons.search, label: '搜索', onTap: onSearch!),
      );
    }
    if (onShare != null) {
      items.add(
        _MenuItem(icon: CupertinoIcons.share, label: '分享', onTap: onShare!),
      );
    }
    if (onSpeak != null) {
      items.add(
        _MenuItem(icon: CupertinoIcons.speaker_2, label: '朗读', onTap: onSpeak!),
      );
    }
    if (onAddBookmark != null) {
      items.add(
        _MenuItem(
          icon: CupertinoIcons.bookmark,
          label: '书签',
          onTap: onAddBookmark!,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.center,
        children: items.map((item) {
          return _MenuItemCard(
            icon: item.icon,
            label: item.label,
            textColor: textColor,
            accentColor: accentColor,
            onTap: item.onTap,
          );
        }).toList(),
      ),
    );
  }

  /// 获取预览文本（最多50个字符）
  String _getPreviewText() {
    if (selectedText.length <= 50) {
      return selectedText;
    }
    return '${selectedText.substring(0, 50)}...';
  }

  /// 显示上下文菜单（静态方法）
  static Future<void> show(
    BuildContext context, {
    required String selectedText,
    Offset? position,
    VoidCallback? onCopy,
    VoidCallback? onSearch,
    VoidCallback? onShare,
    VoidCallback? onSpeak,
    VoidCallback? onAddBookmark,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return SelectionContextMenu(
          selectedText: selectedText,
          position: position,
          onCopy: onCopy,
          onSearch: onSearch,
          onShare: onShare,
          onSpeak: onSpeak,
          onAddBookmark: onAddBookmark,
          onCancel: () => Navigator.of(context).pop(),
        );
      },
    );
  }
}

/// 菜单项数据
class _MenuItem {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  _MenuItem({required this.icon, required this.label, required this.onTap});
}

/// 标题栏按钮
class _HeaderButton extends StatefulWidget {
  final IconData icon;
  final Color textColor;
  final VoidCallback onTap;

  const _HeaderButton({
    required this.icon,
    required this.textColor,
    required this.onTap,
  });

  @override
  State<_HeaderButton> createState() => _HeaderButtonState();
}

class _HeaderButtonState extends State<_HeaderButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: _isPressed
              ? widget.textColor.withAlpha(20)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Icon(
          widget.icon,
          size: 20,
          color: widget.textColor.withAlpha(180),
        ),
      ),
    );
  }
}

/// 菜单项卡片
class _MenuItemCard extends StatefulWidget {
  final IconData icon;
  final String label;
  final Color textColor;
  final Color accentColor;
  final VoidCallback onTap;

  const _MenuItemCard({
    required this.icon,
    required this.label,
    required this.textColor,
    required this.accentColor,
    required this.onTap,
  });

  @override
  State<_MenuItemCard> createState() => _MenuItemCardState();
}

class _MenuItemCardState extends State<_MenuItemCard> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isPressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          constraints: const BoxConstraints(minWidth: 72, maxWidth: 92),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          decoration: BoxDecoration(
            color: widget.textColor.withAlpha(10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: widget.textColor.withAlpha(25),
              width: 0.5,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: widget.accentColor.withAlpha(20),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(widget.icon, size: 22, color: widget.accentColor),
              ),
              const SizedBox(height: 8),
              Text(
                widget.label,
                style: TextStyle(
                  fontSize: 12,
                  color: widget.textColor.withAlpha(200),
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
