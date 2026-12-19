import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/models/reading/search_result.dart';
import 'package:legado_ios/providers/reader/reader_state_provider.dart';

/// 搜索覆盖层
///
/// 提供搜索输入、结果展示和导航功能
///
/// UI 特点：
/// - 跟随阅读背景色
/// - 圆角设计
/// - 流畅的动画效果
class SearchOverlay extends StatefulWidget {
  /// 搜索回调
  final Function(String query, bool caseSensitive, bool wholeWord) onSearch;

  /// 关闭回调
  final VoidCallback onClose;

  /// 上一个结果回调
  final VoidCallback? onPrevious;

  /// 下一个结果回调
  final VoidCallback? onNext;

  /// 当前搜索会话
  final SearchSession? session;

  const SearchOverlay({
    super.key,
    required this.onSearch,
    required this.onClose,
    this.onPrevious,
    this.onNext,
    this.session,
  });

  @override
  State<SearchOverlay> createState() => _SearchOverlayState();
}

class _SearchOverlayState extends State<SearchOverlay> {
  final TextEditingController _controller = TextEditingController();
  bool _caseSensitive = false;
  bool _wholeWord = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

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
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(20),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: SafeArea(
        bottom: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // 搜索输入栏
            _buildSearchBar(textColor, accentColor),

            // 搜索选项
            _buildSearchOptions(textColor, accentColor),

            // 搜索结果提示
            if (widget.session != null)
              _buildResultInfo(textColor, accentColor),
          ],
        ),
      ),
    );
  }

  /// 构建搜索栏
  Widget _buildSearchBar(Color textColor, Color accentColor) {
    final isDark = textColor.computeLuminance() > 0.5;
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(15) / 15;
    final searchField = Container(
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withAlpha(15) : Colors.black.withAlpha(8),
        borderRadius: BorderRadius.circular(12),
      ),
      child: TextField(
        controller: _controller,
        style: TextStyle(color: textColor, fontSize: 15),
        decoration: InputDecoration(
          hintText: '搜索',
          hintStyle: TextStyle(color: textColor.withAlpha(100)),
          prefixIcon: Icon(
            CupertinoIcons.search,
            color: textColor.withAlpha(120),
            size: 20,
          ),
          suffixIcon: _controller.text.isNotEmpty
              ? GestureDetector(
                  onTap: () {
                    _controller.clear();
                    setState(() {});
                  },
                  child: Icon(
                    CupertinoIcons.clear_circled_solid,
                    color: textColor.withAlpha(100),
                    size: 18,
                  ),
                )
              : null,
          border: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 12,
          ),
        ),
        autofocus: true,
        onChanged: (_) => setState(() {}),
        onSubmitted: _performSearch,
      ),
    );
    final closeButton = _HeaderButton(
      icon: CupertinoIcons.xmark,
      textColor: textColor,
      onTap: widget.onClose,
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isCompact =
              constraints.maxWidth < 340 || textScaleFactor > 1.15;

          if (isCompact) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                searchField,
                const SizedBox(height: 8),
                Align(alignment: Alignment.centerRight, child: closeButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: searchField),
              const SizedBox(width: 8),
              closeButton,
            ],
          );
        },
      ),
    );
  }

  /// 构建搜索选项
  Widget _buildSearchOptions(Color textColor, Color accentColor) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: Wrap(
        spacing: 16,
        runSpacing: 8,
        children: [
          _OptionToggle(
            label: '区分大小写',
            isSelected: _caseSensitive,
            textColor: textColor,
            accentColor: accentColor,
            onTap: () {
              setState(() {
                _caseSensitive = !_caseSensitive;
              });
            },
          ),
          _OptionToggle(
            label: '全字匹配',
            isSelected: _wholeWord,
            textColor: textColor,
            accentColor: accentColor,
            onTap: () {
              setState(() {
                _wholeWord = !_wholeWord;
              });
            },
          ),
        ],
      ),
    );
  }

  /// 构建结果信息
  Widget _buildResultInfo(Color textColor, Color accentColor) {
    final session = widget.session!;
    final textScaleFactor = MediaQuery.textScalerOf(context).scale(14) / 14;
    final resultText = Text(
      session.hasResults ? '找到 ${session.totalCount} 个结果' : '未找到结果',
      style: TextStyle(
        fontSize: 14,
        color: session.hasResults
            ? textColor.withAlpha(180)
            : textColor.withAlpha(120),
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (!session.hasResults) {
            return Align(alignment: Alignment.centerLeft, child: resultText);
          }

          final isCompact = constraints.maxWidth < 360 || textScaleFactor > 1.1;
          final actions = Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: isCompact ? constraints.maxWidth : 160,
                ),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: textColor.withAlpha(15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    session.positionDescription,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                      color: textColor,
                    ),
                  ),
                ),
              ),
              _NavButton(
                icon: CupertinoIcons.chevron_up,
                textColor: textColor,
                accentColor: accentColor,
                enabled: !session.isFirst,
                onTap: widget.onPrevious,
              ),
              _NavButton(
                icon: CupertinoIcons.chevron_down,
                textColor: textColor,
                accentColor: accentColor,
                enabled: !session.isLast,
                onTap: widget.onNext,
              ),
            ],
          );

          if (isCompact) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [resultText, const SizedBox(height: 8), actions],
            );
          }

          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: resultText),
              const SizedBox(width: 12),
              Flexible(
                child: Align(alignment: Alignment.centerRight, child: actions),
              ),
            ],
          );
        },
      ),
    );
  }

  /// 执行搜索
  void _performSearch(String query) {
    if (query.trim().isEmpty) return;
    widget.onSearch(query.trim(), _caseSensitive, _wholeWord);
  }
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

/// 选项切换按钮
class _OptionToggle extends StatelessWidget {
  final String label;
  final bool isSelected;
  final Color textColor;
  final Color accentColor;
  final VoidCallback onTap;

  const _OptionToggle({
    required this.label,
    required this.isSelected,
    required this.textColor,
    required this.accentColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: isSelected ? accentColor : Colors.transparent,
              shape: BoxShape.circle,
              border: Border.all(
                color: isSelected ? accentColor : textColor.withAlpha(80),
                width: 1.5,
              ),
            ),
            child: isSelected
                ? const Icon(
                    CupertinoIcons.checkmark,
                    size: 12,
                    color: Colors.white,
                  )
                : null,
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: TextStyle(
              fontSize: 14,
              color: isSelected ? accentColor : textColor.withAlpha(150),
            ),
          ),
        ],
      ),
    );
  }
}

/// 导航按钮
class _NavButton extends StatefulWidget {
  final IconData icon;
  final Color textColor;
  final Color accentColor;
  final bool enabled;
  final VoidCallback? onTap;

  const _NavButton({
    required this.icon,
    required this.textColor,
    required this.accentColor,
    required this.enabled,
    this.onTap,
  });

  @override
  State<_NavButton> createState() => _NavButtonState();
}

class _NavButtonState extends State<_NavButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: widget.enabled
          ? (_) => setState(() => _isPressed = true)
          : null,
      onTapUp: widget.enabled
          ? (_) => setState(() => _isPressed = false)
          : null,
      onTapCancel: widget.enabled
          ? () => setState(() => _isPressed = false)
          : null,
      onTap: widget.enabled ? widget.onTap : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        padding: const EdgeInsets.all(6),
        decoration: BoxDecoration(
          color: _isPressed
              ? widget.accentColor.withAlpha(20)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Icon(
          widget.icon,
          size: 20,
          color: widget.enabled
              ? widget.accentColor
              : widget.textColor.withAlpha(60),
        ),
      ),
    );
  }
}
