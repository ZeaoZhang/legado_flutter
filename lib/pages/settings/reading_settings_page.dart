import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/pages/reader/widgets/reading_guide.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_number_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:legado_ios/widgets/reading/page_flip_animations.dart';

/// 与阅读器和排版预设读写同一份配置。
class ReadingSettingsPage extends StatefulWidget {
  const ReadingSettingsPage({super.key});

  @override
  State<ReadingSettingsPage> createState() => _ReadingSettingsPageState();
}

class _ReadingSettingsPageState extends State<ReadingSettingsPage> {
  late final ReadConfigManager _manager;
  ReadConfig? _config;
  Future<void> _pendingSave = Future.value();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    _manager = ReadConfigManager(
      sharedPreferences: await SharedPreferences.getInstance(),
    );
    final config = _manager.loadReadConfig();
    if (mounted) setState(() => _config = config);
  }

  void _change(ReadConfig Function(ReadConfig current) update) {
    final next = update(_config!);
    setState(() => _config = next);
    // 先更新界面，再按操作顺序写入，快速切换多个选项时保留每一项。
    _pendingSave = _pendingSave.then((_) async {
      final saved = await _manager.saveReadConfig(next);
      if (saved || !mounted || !identical(_config, next)) return;
      setState(() => _config = _manager.loadReadConfig());
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('阅读偏好未保存，请重试')));
    });
  }

  @override
  Widget build(BuildContext context) {
    final config = _config;
    final isIOS = defaultTargetPlatform == TargetPlatform.iOS;
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '阅读偏好'),
          if (config == null)
            const SliverFillRemaining(
              child: Center(child: CupertinoActivityIndicator()),
            )
          else
            SettingsContentSliver(
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '翻页与朗读',
                    children: [
                      SettingDropdown<int>(
                        title: '翻页动画',
                        leading: const SettingRowIcon(CupertinoIcons.book),
                        value: config.pageAnim,
                        items: [
                          for (final entry in readerAnimationLabels.entries)
                            DropdownMenuItem(
                              value: entry.key.index,
                              child: Text(entry.value),
                            ),
                        ],
                        onChanged: (value) {
                          if (value != null) {
                            _change((it) => it.copyWith(pageAnim: value));
                          }
                        },
                      ),
                      SettingSwitch(
                        title: isIOS ? '随音量变化翻页' : '音量键翻页',
                        subtitle: isIOS
                            ? '输出音量升高翻上一页，降低翻下一页。音量到顶或到底时，可点阅读页上的翻页按钮。朗读时不翻页。'
                            : '音量加翻上一页，音量减翻下一页。朗读时仅调节音量。',
                        leading: const SettingRowIcon(CupertinoIcons.speaker_2),
                        value: config.volumeKeyPage,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(volumeKeyPage: value)),
                      ),
                      SettingNumberTile(
                        title: '自动翻页间隔',
                        icon: CupertinoIcons.timer,
                        value: config.autoScrollInterval.round(),
                        min: 1,
                        max: 60,
                        unit: '秒',
                        description: '在阅读器的「更多」中开启自动翻页。',
                        onChanged: (value) => _change(
                          (it) =>
                              it.copyWith(autoScrollInterval: value.toDouble()),
                        ),
                      ),
                      SettingActionTile(
                        title: '阅读手势',
                        leading: const SettingRowIcon(CupertinoIcons.hand_draw),
                        onTap: () => showReadingGuide(
                          context,
                          config,
                          scroll:
                              config.pageAnim == PageFlipAnimation.scroll.index,
                          review: true,
                        ),
                      ),
                      SettingActionTile(
                        title: '朗读设置',
                        leading: const SettingRowIcon(CupertinoIcons.waveform),
                        onTap: context.goToTtsConfig,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '页面显示',
                    subtitle: '在阅读器的「排版」中可调整字号、间距、纸张颜色和亮度。',
                    children: [
                      SettingSwitch(
                        title: '章标题',
                        leading: const SettingRowIcon(
                          CupertinoIcons.textformat_size,
                        ),
                        value: config.showTitle,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(showTitle: value)),
                      ),
                      SettingSwitch(
                        title: '顶部章节名',
                        leading: const SettingRowIcon(
                          CupertinoIcons.text_aligncenter,
                        ),
                        value: config.showTopTitle,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(showTopTitle: value)),
                      ),
                      SettingSwitch(
                        title: '阅读进度',
                        leading: const SettingRowIcon(CupertinoIcons.chart_bar),
                        value: config.showProgress,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(showProgress: value)),
                      ),
                      SettingSwitch(
                        title: '时间',
                        leading: const SettingRowIcon(CupertinoIcons.clock),
                        value: config.showTime,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(showTime: value)),
                      ),
                      SettingSwitch(
                        title: '电量',
                        leading: const SettingRowIcon(
                          CupertinoIcons.battery_100,
                        ),
                        value: config.showBattery,
                        onChanged: (value) =>
                            _change((it) => it.copyWith(showBattery: value)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
