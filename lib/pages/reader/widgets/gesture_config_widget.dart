import 'package:flutter/cupertino.dart';
import 'package:legado_ios/widgets/common/ios_navigation_back_button.dart';
import 'package:legado_ios/models/reading/gesture_config.dart';
import 'package:legado_ios/services/reading/gesture_config_service.dart';
import 'package:provider/provider.dart';

/// 九宫格手势配置页面
class GestureConfigPage extends StatefulWidget {
  const GestureConfigPage({super.key});

  @override
  State<GestureConfigPage> createState() => _GestureConfigPageState();
}

class _GestureConfigPageState extends State<GestureConfigPage> {
  /// 当前配置模式（true=点击，false=长按）
  bool _isTapMode = true;

  @override
  Widget build(BuildContext context) {
    return CupertinoPageScaffold(
      navigationBar: CupertinoNavigationBar(
        middle: const Text('手势配置'),
        leading: iosNavigationBackButton(context),
        trailing: CupertinoButton(
          padding: EdgeInsets.zero,
          onPressed: _showResetDialog,
          child: const Text('重置'),
        ),
      ),
      child: SafeArea(
        child: ListView(
          children: [
            // 模式切换器
            _buildModeSwitcher(),

            const SizedBox(height: 20),

            // 九宫格配置区域
            Consumer<GestureConfigService>(
              builder: (context, service, child) => _buildGestureGrid(
                _isTapMode ? service.tapConfig : service.longPressConfig,
              ),
            ),

            // 说明文字
            Padding(
              padding: const EdgeInsets.all(16.0),
              child: Text(
                _isTapMode ? '点击九宫格区域以配置点击动作' : '点击九宫格区域以配置长按动作',
                style: const TextStyle(
                  color: CupertinoColors.label,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 构建模式切换器
  Widget _buildModeSwitcher() {
    return Container(
      margin: const EdgeInsets.all(16),
      child: CupertinoSlidingSegmentedControl<bool>(
        groupValue: _isTapMode,
        children: const {
          true: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text('点击'),
          ),
          false: Padding(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 8),
            child: Text('长按'),
          ),
        },
        onValueChanged: (value) {
          if (value != null) {
            setState(() {
              _isTapMode = value;
            });
          }
        },
      ),
    );
  }

  /// 构建九宫格
  Widget _buildGestureGrid(GestureConfig config) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 600),
          decoration: BoxDecoration(
            border: Border.all(color: CupertinoColors.systemGrey4, width: 2),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            children: [
              _buildGridRow([
                ClickArea.topLeft,
                ClickArea.topCenter,
                ClickArea.topRight,
              ], config),
              _buildGridRow([
                ClickArea.middleLeft,
                ClickArea.middleCenter,
                ClickArea.middleRight,
              ], config),
              _buildGridRow([
                ClickArea.bottomLeft,
                ClickArea.bottomCenter,
                ClickArea.bottomRight,
              ], config),
            ],
          ),
        ),
      ),
    );
  }

  /// 构建九宫格的一行
  Widget _buildGridRow(List<ClickArea> areas, GestureConfig config) {
    return Row(
      children: areas.map((area) => _buildGridCell(area, config)).toList(),
    );
  }

  /// 构建单个九宫格单元格
  Widget _buildGridCell(ClickArea area, GestureConfig config) {
    final action = config.getAction(area);

    return Expanded(
      child: CupertinoButton(
        padding: const EdgeInsets.all(4),
        onPressed: () => _showActionPicker(area),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
          decoration: BoxDecoration(
            color: _getActionColor(action).withValues(alpha: 0.1),
            border: Border.all(color: _getActionColor(action), width: 1.5),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(
            children: [
              Icon(
                _getActionIcon(action),
                size: 24,
                color: _getActionColor(action),
              ),
              const SizedBox(height: 4),
              Text(
                area.displayName,
                style: const TextStyle(
                  fontSize: 12,
                  color: CupertinoColors.label,
                ),
              ),
              Text(
                action.displayName,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: CupertinoColors.label,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 显示动作选择器
  void _showActionPicker(ClickArea area) {
    showCupertinoModalPopup<void>(
      context: context,
      builder: (context) => _buildActionPicker(area),
    );
  }

  /// 构建动作选择器
  Widget _buildActionPicker(ClickArea area) {
    final service = context.read<GestureConfigService>();

    return CupertinoActionSheet(
      title: Text('设置${area.displayName}区域${_isTapMode ? "点击" : "长按"}动作'),
      actions: ClickAction.values.map((action) {
        return CupertinoActionSheetAction(
          onPressed: () {
            if (_isTapMode) {
              service.updateTapAction(area, action);
            } else {
              service.updateLongPressAction(area, action);
            }
            Navigator.pop(context);
          },
          child: Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 4,
            children: [
              Icon(_getActionIcon(action), color: _getActionColor(action)),
              Text(action.displayName),
            ],
          ),
        );
      }).toList(),
      cancelButton: CupertinoActionSheetAction(
        isDefaultAction: true,
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
    );
  }

  /// 显示重置确认对话框
  void _showResetDialog() {
    showCupertinoDialog<void>(
      context: context,
      builder: (context) {
        return CupertinoAlertDialog(
          title: const Text('重置手势配置'),
          content: const Text('确定要重置所有手势配置为默认设置吗？'),
          actions: [
            CupertinoDialogAction(
              isDefaultAction: true,
              onPressed: () => Navigator.pop(context),
              child: const Text('取消'),
            ),
            CupertinoDialogAction(
              isDestructiveAction: true,
              onPressed: () {
                context.read<GestureConfigService>().resetToDefault();
                Navigator.pop(context);
              },
              child: const Text('重置'),
            ),
          ],
        );
      },
    );
  }

  /// 获取动作对应的图标
  IconData _getActionIcon(ClickAction action) {
    switch (action) {
      case ClickAction.none:
        return CupertinoIcons.clear_circled;
      case ClickAction.showMenu:
        return CupertinoIcons.bars;
      case ClickAction.nextPage:
        return CupertinoIcons.arrow_right;
      case ClickAction.previousPage:
        return CupertinoIcons.arrow_left;
      case ClickAction.nextChapter:
        return CupertinoIcons.chevron_right_2;
      case ClickAction.previousChapter:
        return CupertinoIcons.chevron_left_2;
      case ClickAction.addBookmark:
        return CupertinoIcons.bookmark;
      case ClickAction.search:
        return CupertinoIcons.search;
      case ClickAction.brightness:
        return CupertinoIcons.sun_max;
      case ClickAction.autoScroll:
        return CupertinoIcons.play;
    }
  }

  /// 获取动作对应的颜色
  Color _getActionColor(ClickAction action) {
    switch (action) {
      case ClickAction.none:
        return CupertinoColors.systemGrey;
      case ClickAction.showMenu:
        return CupertinoColors.systemBlue;
      case ClickAction.nextPage:
      case ClickAction.nextChapter:
        return CupertinoColors.systemGreen;
      case ClickAction.previousPage:
      case ClickAction.previousChapter:
        return CupertinoColors.systemOrange;
      case ClickAction.addBookmark:
        return CupertinoColors.systemRed;
      case ClickAction.search:
        return CupertinoColors.systemPurple;
      case ClickAction.brightness:
        return CupertinoColors.systemYellow;
      case ClickAction.autoScroll:
        return CupertinoColors.systemTeal;
    }
  }
}
