import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_slider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';

/// 阅读设置页面
/// iOS 原生风格设计
class ReadingSettingsPage extends StatelessWidget {
  const ReadingSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('阅读设置'),
            backgroundColor: backgroundColor,
            border: null,
            leading: CupertinoButton(
              padding: EdgeInsets.zero,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                }
              },
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
          ),
          // 内容
          SettingsContentSliver(
            child: Consumer<SettingsProvider>(
              builder: (context, settingsProvider, child) {
                final settings = settingsProvider.reading;

                return Column(
                  children: [
                    const SizedBox(height: 16),
                    // 文本显示设置
                    SettingSection(
                      title: '文本显示',
                      children: [
                        SettingSwitch(
                          title: '文本可选择',
                          subtitle: '允许选择和复制阅读文本',
                          leading: const SettingRowIcon(
                            CupertinoIcons.text_cursor,
                          ),
                          value: settings.textSelectAble,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(textSelectAble: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '文本两端对齐',
                          subtitle: '文本左右两端对齐显示',
                          leading: const SettingRowIcon(
                            CupertinoIcons.text_alignleft,
                          ),
                          value: settings.textFullJustify,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(textFullJustify: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '文本底部对齐',
                          subtitle: '段落文本底部对齐',
                          leading: const SettingRowIcon(
                            CupertinoIcons.text_aligncenter,
                          ),
                          value: settings.textBottomJustify,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(textBottomJustify: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '使用中文排版',
                          subtitle: '启用中文特有的排版规则',
                          leading: const SettingRowIcon(
                            CupertinoIcons.textformat,
                          ),
                          value: settings.useZhLayout,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) => latest.copyWith(useZhLayout: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '使用抗锯齿',
                          subtitle: '文本渲染抗锯齿效果',
                          leading: const SettingRowIcon(
                            CupertinoIcons.sparkles,
                          ),
                          value: settings.useAntiAlias,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) => latest.copyWith(useAntiAlias: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 阅读界面设置
                    SettingSection(
                      title: '阅读界面',
                      children: [
                        SettingSwitch(
                          title: '隐藏状态栏',
                          subtitle: '阅读时隐藏顶部状态栏',
                          leading: const SettingRowIcon(
                            CupertinoIcons.rectangle,
                          ),
                          value: settings.hideStatusBar,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) => latest.copyWith(hideStatusBar: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '隐藏导航栏',
                          subtitle: '阅读时隐藏底部导航栏',
                          leading: const SettingRowIcon(
                            CupertinoIcons.rectangle_dock,
                          ),
                          value: settings.hideNavigationBar,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(hideNavigationBar: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '显示标题栏附加信息',
                          subtitle: '在标题栏显示章节进度等信息',
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          value: settings.showReadTitleBarAddition,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) => latest.copyWith(
                                showReadTitleBarAddition: value,
                              ),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '阅读栏跟随页面主题',
                          subtitle: '阅读栏样式跟随当前页面主题',
                          leading: const SettingRowIcon(
                            CupertinoIcons.paintbrush,
                          ),
                          value: settings.readBarStyleFollowPage,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(readBarStyleFollowPage: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '适配刘海屏',
                          subtitle: '为刘海屏设备添加内边距',
                          leading: const SettingRowIcon(
                            CupertinoIcons.device_phone_portrait,
                          ),
                          value: settings.paddingDisplayCutouts,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(paddingDisplayCutouts: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 亮度设置
                    SettingSection(
                      title: '亮度调节',
                      children: [
                        SettingSlider(
                          title: '阅读亮度',
                          subtitle: '日间模式阅读亮度（0-255）',
                          leading: const SettingRowIcon(CupertinoIcons.sun_max),
                          value: settings.readBrightness.toDouble(),
                          min: 0,
                          max: 255,
                          divisions: 51,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(readBrightness: value.toInt()),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '夜间亮度',
                          subtitle: '夜间模式阅读亮度（0-255）',
                          leading: const SettingRowIcon(CupertinoIcons.moon),
                          value: settings.nightBrightness.toDouble(),
                          min: 0,
                          max: 255,
                          divisions: 51,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(nightBrightness: value.toInt()),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '亮度控件位置靠右',
                          subtitle: '亮度滑块显示在右侧',
                          leading: const SettingRowIcon(
                            CupertinoIcons.slider_horizontal_3,
                          ),
                          value: settings.brightnessVwPos,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(brightnessVwPos: value),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 翻页设置
                    SettingSection(
                      title: '翻页方式',
                      children: [
                        SettingSwitch(
                          title: '无动画翻页',
                          subtitle: '翻页时不显示动画效果',
                          leading: const SettingRowIcon(
                            CupertinoIcons.square_on_square,
                          ),
                          value: settings.noAnimScrollPage,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(noAnimScrollPage: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '音量键翻页',
                          subtitle: '使用音量键进行翻页',
                          leading: const SettingRowIcon(
                            CupertinoIcons.speaker_2,
                          ),
                          value: settings.volumeKeyPage,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) => latest.copyWith(volumeKeyPage: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '播放时音量键翻页',
                          subtitle: '音频播放时仍可用音量键翻页',
                          leading: const SettingRowIcon(
                            CupertinoIcons.speaker_3,
                          ),
                          value: settings.volumeKeyPageOnPlay,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(volumeKeyPageOnPlay: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '鼠标滚轮翻页',
                          subtitle: '使用鼠标滚轮进行翻页',
                          leading: const SettingRowIcon(
                            CupertinoIcons.arrow_up_arrow_down,
                          ),
                          value: settings.mouseWheelPage,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(mouseWheelPage: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '长按按键翻页',
                          subtitle: '长按物理按键触发翻页',
                          leading: const SettingRowIcon(
                            CupertinoIcons.keyboard,
                          ),
                          value: settings.keyPageOnLongPress,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(keyPageOnLongPress: value),
                            );
                          },
                        ),
                        SettingSlider(
                          title: '翻页触摸阈值',
                          subtitle: '调整翻页手势的灵敏度',
                          leading: const SettingRowIcon(
                            CupertinoIcons.hand_draw,
                          ),
                          value: settings.pageTouchSlop.toDouble(),
                          min: 0,
                          max: 100,
                          divisions: 20,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(pageTouchSlop: value.toInt()),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 自动阅读设置
                    SettingSection(
                      title: '自动阅读',
                      children: [
                        SettingSlider(
                          title: '自动阅读速度',
                          subtitle: '自动翻页的速度（1-10）',
                          leading: const SettingRowIcon(
                            CupertinoIcons.speedometer,
                          ),
                          value: settings.autoReadSpeed.toDouble(),
                          min: 1,
                          max: 10,
                          divisions: 9,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(autoReadSpeed: value.toInt()),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 进度条设置
                    SettingSection(
                      title: '进度显示',
                      children: [
                        SettingDropdown<String>(
                          title: '进度条行为',
                          subtitle: '进度条显示方式',
                          leading: const SettingRowIcon(
                            CupertinoIcons.chart_bar,
                          ),
                          value: settings.progressBarBehavior,
                          items: const [
                            DropdownMenuItem(
                              value: 'page',
                              child: Text('按页显示'),
                            ),
                            DropdownMenuItem(
                              value: 'chapter',
                              child: Text('按章节显示'),
                            ),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              settingsProvider.updateReading(
                                (latest) =>
                                    latest.copyWith(progressBarBehavior: value),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // 其他设置
                    SettingSection(
                      title: '其他设置',
                      children: [
                        SettingSwitch(
                          title: '点击预览图片',
                          subtitle: '点击文中图片时全屏预览',
                          leading: const SettingRowIcon(CupertinoIcons.photo),
                          value: settings.previewImageByClick,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(previewImageByClick: value),
                            );
                          },
                        ),
                        SettingSwitch(
                          title: '浏览器打开链接',
                          subtitle: '在外部浏览器中打开阅读中的链接',
                          leading: const SettingRowIcon(CupertinoIcons.globe),
                          value: settings.readUrlInBrowser,
                          onChanged: (value) {
                            settingsProvider.updateReading(
                              (latest) =>
                                  latest.copyWith(readUrlInBrowser: value),
                            );
                          },
                        ),
                        SettingDropdown<int>(
                          title: '内容选择朗读模式',
                          subtitle: '选择文本时的朗读行为',
                          leading: const SettingRowIcon(CupertinoIcons.mic),
                          value: settings.contentSelectSpeakMod,
                          items: const [
                            DropdownMenuItem(value: 0, child: Text('不朗读')),
                            DropdownMenuItem(value: 1, child: Text('立即朗读')),
                            DropdownMenuItem(value: 2, child: Text('询问是否朗读')),
                          ],
                          onChanged: (value) {
                            if (value != null) {
                              settingsProvider.updateReading(
                                (latest) =>
                                    latest.copyWith(contentSelectSpeakMod: value),
                              );
                            }
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 32),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
