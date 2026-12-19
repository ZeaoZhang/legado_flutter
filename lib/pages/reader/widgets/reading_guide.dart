import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';

Future<void> showReadingGuide(
  BuildContext context,
  ReadConfig config, {
  required bool scroll,
}) => showDialog<void>(
  context: context,
  builder: (dialog) => ReaderPanelTheme(
    palette: ReaderChromePalette.fromConfig(config),
    child: AlertDialog(
      scrollable: true,
      title: Text(scroll ? '滚动阅读手势' : '翻页阅读手势'),
      content: Text(
        '轻点屏幕正中央，打开阅读菜单。\n\n'
        '${scroll ? '上下滑动阅读，也可点上半屏往回滚、下半屏往下滚。' : '向左滑或点右侧、中下方看下一页；向右滑或点左侧、中上方看上一页。'}\n\n'
        '可在阅读设置中回看手势。',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('跳过'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialog),
          child: const Text('开始阅读'),
        ),
      ],
    ),
  ),
);
