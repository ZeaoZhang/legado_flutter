import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/services/reading/auto_scroll_service.dart';
import 'package:legado_ios/providers/reader/reader_state_provider.dart';
import 'package:provider/provider.dart';

/// 自动滚动控制面板
///
/// 提供自动翻页控制功能，支持：
/// - 播放/暂停/停止
/// - 速度调节
/// - 自动下一章开关
///
/// UI 特点：
/// - 跟随阅读背景色
/// - 圆角卡片设计
/// - 流畅的动画效果
class AutoScrollControl extends StatelessWidget {
  /// 关闭回调
  final VoidCallback? onClose;

  const AutoScrollControl({super.key, this.onClose});

  @override
  Widget build(BuildContext context) {
    final readerProvider = context.watch<ReaderStateProvider>();
    final config = readerProvider.readConfig;

    // 跟随阅读背景色
    final bgColor = config.backgroundColor;
    final textColor = config.textColor;
    final accentColor = CupertinoColors.activeBlue;

    return Consumer<AutoScrollService>(
      builder: (context, service, child) {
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

                // 标题栏
                _buildHeader(context, service, textColor, accentColor),

                // 进度条
                if (service.isRunning || service.isPaused)
                  _buildProgress(service, textColor, accentColor),

                // 速度控制
                _buildSpeedControl(service, textColor, accentColor),

                // 控制按钮
                _buildControls(service, textColor, accentColor),

                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  /// 构建拖动指示器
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

  /// 构建标题栏
  Widget _buildHeader(
    BuildContext context,
    AutoScrollService service,
    Color textColor,
    Color accentColor,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(CupertinoIcons.timer, size: 20, color: textColor),
              const SizedBox(width: 8),
              Text(
                '自动滚动',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: textColor,
                ),
              ),
              const SizedBox(width: 10),
              // 状态指示
              _StateIndicator(state: service.state, textColor: textColor),
            ],
          ),
          _HeaderButton(
            icon: CupertinoIcons.xmark,
            textColor: textColor,
            onTap: onClose ?? () {},
          ),
        ],
      ),
    );
  }

  /// 构建进度条
  Widget _buildProgress(
    AutoScrollService service,
    Color textColor,
    Color accentColor,
  ) {
    final stateColor = _getStateColor(service.state, accentColor);

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Column(
        children: [
          // 自定义进度条
          Container(
            height: 4,
            decoration: BoxDecoration(
              color: textColor.withAlpha(20),
              borderRadius: BorderRadius.circular(2),
            ),
            child: LayoutBuilder(
              builder: (context, constraints) {
                return Stack(
                  children: [
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 200),
                      width: constraints.maxWidth * service.progress,
                      decoration: BoxDecoration(
                        color: stateColor,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),

          const SizedBox(height: 8),

          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '剩余 ${service.remainingTime.toStringAsFixed(1)} 秒',
                style: TextStyle(fontSize: 12, color: textColor.withAlpha(120)),
              ),
              Text(
                '${(service.progress * 100).toStringAsFixed(0)}%',
                style: TextStyle(fontSize: 12, color: textColor.withAlpha(120)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// 构建速度控制
  Widget _buildSpeedControl(
    AutoScrollService service,
    Color textColor,
    Color accentColor,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: textColor.withAlpha(8),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Icon(
                      CupertinoIcons.speedometer,
                      size: 16,
                      color: textColor.withAlpha(150),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '速度',
                      style: TextStyle(
                        fontSize: 14,
                        color: textColor.withAlpha(180),
                      ),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: accentColor.withAlpha(20),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${service.speed.toStringAsFixed(1)} 秒/页',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: accentColor,
                    ),
                  ),
                ),
              ],
            ),

            const SizedBox(height: 12),

            Row(
              children: [
                Text(
                  '快',
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withAlpha(100),
                  ),
                ),

                Expanded(
                  child: _CustomSlider(
                    value: service.speed,
                    min: 1.0,
                    max: 30.0,
                    textColor: textColor,
                    accentColor: accentColor,
                    onChanged: (value) {
                      service.configure(speed: value);
                    },
                  ),
                ),

                Text(
                  '慢',
                  style: TextStyle(
                    fontSize: 12,
                    color: textColor.withAlpha(100),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// 构建控制按钮
  Widget _buildControls(
    AutoScrollService service,
    Color textColor,
    Color accentColor,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          // 停止按钮
          if (service.isRunning || service.isPaused)
            _ControlButton(
              icon: CupertinoIcons.stop_fill,
              size: 50,
              iconSize: 24,
              color: CupertinoColors.systemRed,
              textColor: textColor,
              onTap: service.stop,
            ),

          // 播放/暂停按钮
          _ControlButton(
            icon: service.isRunning
                ? CupertinoIcons.pause_fill
                : CupertinoIcons.play_fill,
            size: 64,
            iconSize: 30,
            color: accentColor,
            textColor: textColor,
            isPrimary: true,
            onTap: () {
              if (service.isStopped) {
                service.start();
              } else {
                service.toggle();
              }
            },
          ),

          // 自动下一章开关
          _AutoNextSwitch(
            value: service.autoNextChapter,
            textColor: textColor,
            accentColor: accentColor,
            onChanged: (value) {
              service.configure(autoNextChapter: value);
            },
          ),
        ],
      ),
    );
  }

  /// 获取状态颜色
  Color _getStateColor(AutoScrollState state, Color accentColor) {
    switch (state) {
      case AutoScrollState.stopped:
        return CupertinoColors.systemGrey;
      case AutoScrollState.running:
        return CupertinoColors.systemGreen;
      case AutoScrollState.paused:
        return CupertinoColors.systemOrange;
    }
  }
}

/// 状态指示器
class _StateIndicator extends StatelessWidget {
  final AutoScrollState state;
  final Color textColor;

  const _StateIndicator({required this.state, required this.textColor});

  @override
  Widget build(BuildContext context) {
    final stateColor = _getStateColor();
    final stateText = _getStateText();

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: stateColor.withAlpha(25),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: stateColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            stateText,
            style: TextStyle(
              fontSize: 12,
              color: stateColor,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  String _getStateText() {
    switch (state) {
      case AutoScrollState.stopped:
        return '已停止';
      case AutoScrollState.running:
        return '运行中';
      case AutoScrollState.paused:
        return '已暂停';
    }
  }

  Color _getStateColor() {
    switch (state) {
      case AutoScrollState.stopped:
        return CupertinoColors.systemGrey;
      case AutoScrollState.running:
        return CupertinoColors.systemGreen;
      case AutoScrollState.paused:
        return CupertinoColors.systemOrange;
    }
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

/// 自定义滑块
class _CustomSlider extends StatelessWidget {
  final double value;
  final double min;
  final double max;
  final Color textColor;
  final Color accentColor;
  final ValueChanged<double> onChanged;

  const _CustomSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.textColor,
    required this.accentColor,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        trackHeight: 4,
        activeTrackColor: accentColor,
        inactiveTrackColor: textColor.withAlpha(30),
        thumbColor: accentColor,
        overlayColor: accentColor.withAlpha(30),
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 8),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
      ),
      child: Slider(value: value, min: min, max: max, onChanged: onChanged),
    );
  }
}

/// 控制按钮
class _ControlButton extends StatefulWidget {
  final IconData icon;
  final double size;
  final double iconSize;
  final Color color;
  final Color textColor;
  final bool isPrimary;
  final VoidCallback onTap;

  const _ControlButton({
    required this.icon,
    required this.size,
    required this.iconSize,
    required this.color,
    required this.textColor,
    this.isPrimary = false,
    required this.onTap,
  });

  @override
  State<_ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<_ControlButton> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isPressed ? 0.92 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          width: widget.size,
          height: widget.size,
          decoration: BoxDecoration(
            color: widget.isPrimary ? widget.color : widget.color.withAlpha(20),
            shape: BoxShape.circle,
            boxShadow: widget.isPrimary
                ? [
                    BoxShadow(
                      color: widget.color.withAlpha(60),
                      blurRadius: 12,
                      offset: const Offset(0, 4),
                    ),
                  ]
                : null,
          ),
          child: Icon(
            widget.icon,
            size: widget.iconSize,
            color: widget.isPrimary ? Colors.white : widget.color,
          ),
        ),
      ),
    );
  }
}

/// 自动下一章开关
class _AutoNextSwitch extends StatefulWidget {
  final bool value;
  final Color textColor;
  final Color accentColor;
  final ValueChanged<bool> onChanged;

  const _AutoNextSwitch({
    required this.value,
    required this.textColor,
    required this.accentColor,
    required this.onChanged,
  });

  @override
  State<_AutoNextSwitch> createState() => _AutoNextSwitchState();
}

class _AutoNextSwitchState extends State<_AutoNextSwitch> {
  bool _isPressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTapDown: (_) => setState(() => _isPressed = true),
      onTapUp: (_) => setState(() => _isPressed = false),
      onTapCancel: () => setState(() => _isPressed = false),
      onTap: () => widget.onChanged(!widget.value),
      child: AnimatedScale(
        scale: _isPressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 100),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: widget.value
                ? widget.accentColor.withAlpha(20)
                : widget.textColor.withAlpha(10),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: widget.value
                  ? widget.accentColor.withAlpha(40)
                  : widget.textColor.withAlpha(20),
              width: 1,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // 自定义开关
              _CustomSwitch(
                value: widget.value,
                textColor: widget.textColor,
                accentColor: widget.accentColor,
              ),
              const SizedBox(height: 6),
              Text(
                '自动下一章',
                style: TextStyle(
                  fontSize: 11,
                  color: widget.value
                      ? widget.accentColor
                      : widget.textColor.withAlpha(120),
                  fontWeight: widget.value
                      ? FontWeight.w500
                      : FontWeight.normal,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 自定义开关
class _CustomSwitch extends StatelessWidget {
  final bool value;
  final Color textColor;
  final Color accentColor;

  const _CustomSwitch({
    required this.value,
    required this.textColor,
    required this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      width: 44,
      height: 26,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: value ? accentColor : textColor.withAlpha(40),
        borderRadius: BorderRadius.circular(13),
      ),
      child: AnimatedAlign(
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
        alignment: value ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          width: 22,
          height: 22,
          decoration: const BoxDecoration(
            color: Colors.white,
            shape: BoxShape.circle,
            boxShadow: [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
