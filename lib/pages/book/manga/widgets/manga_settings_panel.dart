import 'package:flutter/material.dart';
import 'package:legado_ios/pages/book/manga/config/manga_config.dart';

/// 漫画阅读设置面板
class MangaSettingsPanel extends StatelessWidget {
  const MangaSettingsPanel({
    required this.config,
    required this.onConfigChanged,
    super.key,
  });

  final MangaConfig config;
  final ValueChanged<MangaConfig> onConfigChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            _buildHandle(),
            const SizedBox(height: 8),
            _buildTitle(context),
            const Divider(),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: <Widget>[
                  _buildDirectionSetting(context),
                  _buildScaleModeSetting(context),
                  _buildPreloadCountSetting(context),
                  const Divider(),
                  _buildSwitchSetting(
                    context,
                    title: '启用双击缩放',
                    value: config.enableDoubleTapZoom,
                    onChanged: (bool value) {
                      onConfigChanged(
                        config.copyWith(enableDoubleTapZoom: value),
                      );
                    },
                  ),
                  _buildSwitchSetting(
                    context,
                    title: '启用捏合缩放',
                    value: config.enablePinchZoom,
                    onChanged: (bool value) {
                      onConfigChanged(config.copyWith(enablePinchZoom: value));
                    },
                  ),
                  _buildSwitchSetting(
                    context,
                    title: '禁用点击翻页',
                    value: config.disableClickScroll,
                    onChanged: (bool value) {
                      onConfigChanged(
                        config.copyWith(disableClickScroll: value),
                      );
                    },
                  ),
                  const Divider(),
                  _buildSwitchSetting(
                    context,
                    title: '显示页码指示器',
                    value: config.showPageIndicator,
                    onChanged: (bool value) {
                      onConfigChanged(
                        config.copyWith(showPageIndicator: value),
                      );
                    },
                  ),
                  _buildSwitchSetting(
                    context,
                    title: '显示章节名称',
                    value: config.showChapterName,
                    onChanged: (bool value) {
                      onConfigChanged(config.copyWith(showChapterName: value));
                    },
                  ),
                  _buildSwitchSetting(
                    context,
                    title: '显示进度百分比',
                    value: config.showProgressRatio,
                    onChanged: (bool value) {
                      onConfigChanged(
                        config.copyWith(showProgressRatio: value),
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHandle() {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      width: 40,
      height: 4,
      decoration: BoxDecoration(
        color: Colors.grey[300],
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }

  Widget _buildTitle(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Text('漫画阅读设置', style: Theme.of(context).textTheme.titleLarge),
    );
  }

  Widget _buildDirectionSetting(BuildContext context) {
    final directionButton = SegmentedButton<MangaDirection>(
      segments: const <ButtonSegment<MangaDirection>>[
        ButtonSegment<MangaDirection>(
          value: MangaDirection.horizontal,
          label: Text('水平'),
        ),
        ButtonSegment<MangaDirection>(
          value: MangaDirection.vertical,
          label: Text('垂直'),
        ),
      ],
      selected: <MangaDirection>{config.direction},
      onSelectionChanged: (Set<MangaDirection> selected) {
        onConfigChanged(config.copyWith(direction: selected.first));
      },
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('阅读方向'),
                const SizedBox(height: 8),
                directionButton,
              ],
            ),
          );
        }

        return ListTile(title: const Text('阅读方向'), trailing: directionButton);
      },
    );
  }

  Widget _buildScaleModeSetting(BuildContext context) {
    final dropdown = DropdownButton<MangaScaleMode>(
      value: config.scaleMode,
      onChanged: (MangaScaleMode? value) {
        if (value != null) {
          onConfigChanged(config.copyWith(scaleMode: value));
        }
      },
      items: const <DropdownMenuItem<MangaScaleMode>>[
        DropdownMenuItem<MangaScaleMode>(
          value: MangaScaleMode.fitWidth,
          child: Text('适应宽度'),
        ),
        DropdownMenuItem<MangaScaleMode>(
          value: MangaScaleMode.fitHeight,
          child: Text('适应高度'),
        ),
        DropdownMenuItem<MangaScaleMode>(
          value: MangaScaleMode.free,
          child: Text('自由缩放'),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('缩放模式'),
                const SizedBox(height: 8),
                dropdown,
              ],
            ),
          );
        }

        return ListTile(title: const Text('缩放模式'), trailing: dropdown);
      },
    );
  }

  Widget _buildPreloadCountSetting(BuildContext context) {
    final counter = Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      children: <Widget>[
        IconButton(
          tooltip: '减少预加载页数',
          style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          icon: const Icon(Icons.remove),
          onPressed: config.preloadCount > 1
              ? () {
                  onConfigChanged(
                    config.copyWith(preloadCount: config.preloadCount - 1),
                  );
                }
              : null,
        ),
        Text('${config.preloadCount}'),
        IconButton(
          tooltip: '增加预加载页数',
          style: IconButton.styleFrom(minimumSize: const Size.square(48)),
          icon: const Icon(Icons.add),
          onPressed: config.preloadCount < 10
              ? () {
                  onConfigChanged(
                    config.copyWith(preloadCount: config.preloadCount + 1),
                  );
                }
              : null,
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 360 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text('预加载页数'),
                const SizedBox(height: 8),
                counter,
              ],
            ),
          );
        }

        return ListTile(
          title: const Text('预加载页数'),
          trailing: SizedBox(width: 132, child: counter),
        );
      },
    );
  }

  Widget _buildSwitchSetting(
    BuildContext context, {
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return SwitchListTile(
      title: Text(title),
      value: value,
      onChanged: onChanged,
    );
  }
}
