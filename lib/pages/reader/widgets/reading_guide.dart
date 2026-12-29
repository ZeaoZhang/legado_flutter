import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

Future<void> showReadingGuide(
  BuildContext context,
  ReadConfig config, {
  required bool scroll,
  bool review = false,
}) => showDialog<void>(
  context: context,
  builder: (dialog) => ReaderPanelTheme(
    palette: ReaderChromePalette.fromConfig(config),
    child: AlertDialog(
      scrollable: true,
      title: Text(scroll ? '滚动阅读手势' : '翻页阅读手势'),
      content: Text(
        [
          '轻点屏幕正中央，打开阅读菜单。',
          scroll
              ? '上下滑动阅读，也可轻点上半屏往回滚、下半屏往下滚。'
              : '向左滑或轻点右侧、中下方看下一页。向右滑或轻点左侧、中上方看上一页。',
          if (!review) '可在「我的 → 阅读偏好」中回看手势。',
        ].join('\n\n'),
      ),
      actions: [
        if (!review)
          TextButton(
            onPressed: () => Navigator.pop(dialog),
            child: const Text('跳过'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: Text(review ? '知道了' : '开始阅读'),
        ),
      ],
    ),
  ),
);
