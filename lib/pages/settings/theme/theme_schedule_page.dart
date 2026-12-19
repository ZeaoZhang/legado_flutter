import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/theme_provider.dart';
import 'package:legado_ios/services/theme/theme_scheduler_service.dart';

/// Theme scheduling configuration page
class ThemeSchedulePage extends StatefulWidget {
  const ThemeSchedulePage({super.key});

  @override
  State<ThemeSchedulePage> createState() => _ThemeSchedulePageState();
}

class _ThemeSchedulePageState extends State<ThemeSchedulePage> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('定时切换')),
      body: Consumer<ThemeProvider>(
        builder: (context, themeProvider, _) {
          final scheduler = themeProvider.schedulerService;
          final config = scheduler.config;

          return ListView(
            children: [
              // Enable auto switch
              SwitchListTile(
                title: const Text('启用自动切换'),
                subtitle: const Text('根据设定的规则自动切换深浅色主题'),
                value: config.enableAutoSwitch,
                onChanged: (value) async {
                  await scheduler.setAutoSwitch(value);
                  setState(() {});
                },
              ),

              const Divider(),

              // Schedule mode selection
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  '切换模式',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),

              RadioGroup<ThemeScheduleMode>(
                groupValue: config.mode,
                onChanged: (value) async {
                  if (!config.enableAutoSwitch) return;
                  if (value == null) return;
                  await scheduler.setScheduleMode(value);
                  if (!mounted) return;
                  setState(() {});
                },
                child: Column(
                  children: ThemeScheduleMode.values.map((mode) {
                    return RadioListTile<ThemeScheduleMode>(
                      title: Text(mode.displayName),
                      subtitle: Text(mode.description),
                      secondary: Icon(mode.icon),
                      value: mode,
                      enabled: config.enableAutoSwitch,
                    );
                  }).toList(),
                ),
              ),

              // Time schedule settings
              if (config.mode == ThemeScheduleMode.timeSchedule) ...[
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '时间设置',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.light_mode),
                  title: const Text('浅色模式开始时间'),
                  subtitle: Text(_formatTime(config.lightModeStartTime)),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: config.enableAutoSwitch,
                  onTap: () => _selectTime(
                    context,
                    '浅色模式开始时间',
                    config.lightModeStartTime ??
                        const TimeOfDay(hour: 7, minute: 0),
                    (time) async {
                      await scheduler.setTimeSchedule(lightModeStartTime: time);
                      setState(() {});
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.dark_mode),
                  title: const Text('深色模式开始时间'),
                  subtitle: Text(_formatTime(config.darkModeStartTime)),
                  trailing: const Icon(Icons.chevron_right),
                  enabled: config.enableAutoSwitch,
                  onTap: () => _selectTime(
                    context,
                    '深色模式开始时间',
                    config.darkModeStartTime ??
                        const TimeOfDay(hour: 19, minute: 0),
                    (time) async {
                      await scheduler.setTimeSchedule(darkModeStartTime: time);
                      setState(() {});
                    },
                  ),
                ),
              ],

              // Current status
              if (config.enableAutoSwitch) ...[
                const Divider(),
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    '当前状态',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Card(
                  margin: const EdgeInsets.symmetric(horizontal: 16),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              scheduler.shouldUseDarkMode()
                                  ? Icons.dark_mode
                                  : Icons.light_mode,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              scheduler.shouldUseDarkMode()
                                  ? '当前: 深色模式'
                                  : '当前: 浅色模式',
                              style: Theme.of(context).textTheme.titleSmall,
                            ),
                          ],
                        ),
                        if (config.mode == ThemeScheduleMode.timeSchedule) ...[
                          const SizedBox(height: 12),
                          Text(
                            scheduler.getNextChangeDescription() ?? '无计划切换',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Help text
              Padding(
                padding: const EdgeInsets.all(16),
                child: Card(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              size: 20,
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '使用提示',
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                  ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          '• 跟随系统: 根据系统亮度设置自动切换\n'
                          '• 定时切换: 在指定时间自动切换主题\n'
                          '• 日出日落: 根据当地日出日落时间切换 (开发中)',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  String _formatTime(TimeOfDay? time) {
    if (time == null) return '未设置';
    return '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
  }

  Future<void> _selectTime(
    BuildContext context,
    String title,
    TimeOfDay initialTime,
    Function(TimeOfDay) onTimeSelected,
  ) async {
    final time = await showTimePicker(
      context: context,
      initialTime: initialTime,
      helpText: title,
    );

    if (time != null) {
      await onTimeSelected(time);
    }
  }
}
