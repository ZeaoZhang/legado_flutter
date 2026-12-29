import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/theme/theme_scheduler_service.dart';
import 'package:provider/provider.dart';

class ThemeSchedulePage extends StatefulWidget {
  const ThemeSchedulePage({super.key});

  @override
  State<ThemeSchedulePage> createState() => _ThemeSchedulePageState();
}

class _ThemeSchedulePageState extends State<ThemeSchedulePage> {
  bool _saving = false;

  Future<void> _save(ThemeScheduleConfig value) async {
    if (!mounted || _saving) return;
    if (!value.valid) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('浅色和深色的开始时间不能相同')));
      return;
    }
    setState(() => _saving = true);
    try {
      await saveSetting(
        context,
        context.read<ThemeProvider>().updateSchedule(value),
        label: '定时切换',
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _time(TimeOfDay value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final theme = context.watch<ThemeProvider>();
    final scheduler = theme.schedulerService;
    final config = scheduler.config;
    final next = scheduler.nextChange;
    final enabled = config.enableAutoSwitch;
    final solar = config.mode == ThemeScheduleMode.sunset;
    final dark = theme.isDarkMode;
    final description = !enabled
        ? '可先设置切换时间，开启后生效。'
        : next != null
        ? '下一次将在 ${_time(TimeOfDay.fromDateTime(next))} 切换为${dark ? "浅色" : "深色"}。'
        : config.mode == ThemeScheduleMode.system
        ? '外观随系统明暗变化。'
        : '今天没有日出或日落，已按当地日照调整外观。';
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '定时切换'),
          SettingsContentSliver(
            child: AbsorbPointer(
              absorbing: _saving,
              child: Column(
                children: [
                  const SizedBox(height: 16),
                  SettingSection(
                    title: '外观',
                    subtitle: description,
                    children: [
                      SettingSwitch(
                        title: '启用自动切换',
                        leading: const SettingRowIcon(CupertinoIcons.clock),
                        value: enabled,
                        onChanged: (value) =>
                            _save(config.copyWith(enableAutoSwitch: value)),
                      ),
                      SettingDropdown<ThemeScheduleMode>(
                        title: '切换方式',
                        leading: const SettingRowIcon(
                          CupertinoIcons.circle_lefthalf_fill,
                        ),
                        value: config.mode,
                        items: const [
                          DropdownMenuItem(
                            value: ThemeScheduleMode.timeSchedule,
                            child: Text('指定时间'),
                          ),
                          DropdownMenuItem(
                            value: ThemeScheduleMode.sunset,
                            child: Text('日出日落'),
                          ),
                          DropdownMenuItem(
                            value: ThemeScheduleMode.system,
                            child: Text('跟随系统'),
                          ),
                        ],
                        onChanged: (mode) {
                          if (mode == null || mode == config.mode) return;
                          if (mode == ThemeScheduleMode.sunset) {
                            _editLocation(config);
                          } else {
                            _save(config.copyWith(mode: mode));
                          }
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (config.mode == ThemeScheduleMode.timeSchedule)
                    SettingSection(
                      title: '每天',
                      subtitle: '使用设备本地时间。关闭定时切换会恢复原来的外观设置。',
                      children: [
                        SettingActionTile(
                          title: '浅色开始时间',
                          leading: const SettingRowIcon(CupertinoIcons.sun_max),
                          trailing: Text(_time(config.lightModeStartTime!)),
                          onTap: () => _pickTime(config, light: true),
                        ),
                        SettingActionTile(
                          title: '深色开始时间',
                          leading: const SettingRowIcon(CupertinoIcons.moon),
                          trailing: Text(_time(config.darkModeStartTime!)),
                          onTap: () => _pickTime(config, light: false),
                        ),
                      ],
                    ),
                  if (solar)
                    SettingSection(
                      title: '日出日落',
                      subtitle:
                          '按坐标和设备时区估算，日出时切到浅色，日落时切到深色。坐标仅保存在本机，换用其他方式会清除。',
                      children: [
                        SettingActionTile(
                          title: '参考位置',
                          leading: const SettingRowIcon(
                            CupertinoIcons.location,
                          ),
                          subtitle: '${config.latitude}, ${config.longitude}',
                          onTap: () => _editLocation(config),
                        ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickTime(
    ThemeScheduleConfig config, {
    required bool light,
  }) async {
    var selected = (light
        ? config.lightModeStartTime
        : config.darkModeStartTime)!;
    final time = await showCupertinoModalPopup<TimeOfDay>(
      context: context,
      builder: (dialog) => Material(
        color: Theme.of(dialog).colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  CupertinoButton(
                    onPressed: () => Navigator.pop(dialog),
                    child: const Text('取消'),
                  ),
                  Flexible(
                    child: Text(
                      light ? '浅色开始时间' : '深色开始时间',
                      textAlign: TextAlign.center,
                    ),
                  ),
                  CupertinoButton(
                    onPressed: () => Navigator.pop(dialog, selected),
                    child: const Text('完成'),
                  ),
                ],
              ),
              Flexible(
                child: SizedBox(
                  height: 216,
                  child: CupertinoDatePicker(
                    mode: CupertinoDatePickerMode.time,
                    use24hFormat: true,
                    initialDateTime: DateTime(
                      2000,
                      1,
                      1,
                      selected.hour,
                      selected.minute,
                    ),
                    onDateTimeChanged: (value) =>
                        selected = TimeOfDay.fromDateTime(value),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || time == null) return;
    await _save(
      light
          ? config.copyWith(lightModeStartTime: time)
          : config.copyWith(darkModeStartTime: time),
    );
  }

  Future<void> _editLocation(ThemeScheduleConfig config) async {
    final field = GlobalKey<FormFieldState<String>>();
    ThemeScheduleConfig? parse(String? input) {
      final parts = input?.trim().split(RegExp(r'[,，\s]+'));
      if (parts == null || parts.length != 2) return null;
      final latitude = double.tryParse(parts[0]);
      final longitude = double.tryParse(parts[1]);
      if (latitude == null || longitude == null) return null;
      final next = config.copyWith(
        mode: ThemeScheduleMode.sunset,
        latitude: latitude,
        longitude: longitude,
      );
      return next.valid ? next : null;
    }

    final next = await showDialog<ThemeScheduleConfig>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (field.currentState!.validate()) {
            Navigator.pop(dialog, parse(field.currentState!.value));
          }
        }

        return AlertDialog(
          scrollable: true,
          title: const Text('参考位置'),
          content: TextFormField(
            key: field,
            initialValue: config.hasLocation
                ? '${config.latitude}, ${config.longitude}'
                : '',
            autofocus: true,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(
              labelText: '纬度，经度',
              helperText: '输入大致坐标即可。南纬、西经使用负数。',
              helperMaxLines: 3,
              errorMaxLines: 3,
            ),
            validator: (text) => parse(text) == null
                ? '纬度须在 -90 到 90 之间，经度须在 -180 到 180 之间'
                : null,
            onFieldSubmitted: (_) => submit(),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('取消'),
            ),
            FilledButton(onPressed: submit, child: const Text('保存')),
          ],
        );
      },
    );
    if (mounted && next != null) await _save(next);
  }
}
