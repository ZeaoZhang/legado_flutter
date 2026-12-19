import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/utils/fix_book_encoding.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_slider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_dropdown.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

/// 高级设置页面
/// iOS 原生风格设计
class AdvancedSettingsScreen extends StatefulWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  State<AdvancedSettingsScreen> createState() => _AdvancedSettingsScreenState();
}

class _AdvancedSettingsScreenState extends State<AdvancedSettingsScreen> {
  SharedPreferences? _prefs;
  PackageInfo? _packageInfo;
  bool _isLoading = true;

  // Settings values
  bool _enableDebugMode = false;
  String _logLevel = 'INFO';

  @override
  void initState() {
    super.initState();
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      _prefs = await SharedPreferences.getInstance();
      _packageInfo = await PackageInfo.fromPlatform();
      _loadSettings();

      setState(() {
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  void _loadSettings() {
    if (_prefs == null) return;

    setState(() {
      _enableDebugMode = _prefs!.getBool('enable_debug_mode') ?? false;
      _logLevel = _prefs!.getString('log_level') ?? 'INFO';
    });
  }

  Future<void> _saveSetting(String key, dynamic value) async {
    if (_prefs == null) return;

    if (value is bool) {
      await _prefs!.setBool(key, value);
    } else if (value is int) {
      await _prefs!.setInt(key, value);
    } else if (value is String) {
      await _prefs!.setString(key, value);
    }
  }

  @override
  Widget build(BuildContext context) {
    final backgroundColor = Theme.of(context).scaffoldBackgroundColor;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: backgroundColor,
        body: CustomScrollView(
          slivers: [
            CupertinoSliverNavigationBar(
              largeTitle: const Text('高级设置'),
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
            const SliverFillRemaining(
              child: Center(child: CupertinoActivityIndicator(radius: 14)),
            ),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: backgroundColor,
      body: CustomScrollView(
        slivers: [
          // iOS 风格导航栏
          CupertinoSliverNavigationBar(
            largeTitle: const Text('高级设置'),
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
          SliverToBoxAdapter(
            child: Column(
              children: [
                const SizedBox(height: 16),

                // 搜索设置
                Consumer<SettingsProvider>(
                  builder: (context, settingsProvider, child) {
                    final searchResultBatchSize =
                        settingsProvider.source.searchResultBatchSize;
                    return SettingSection(
                      title: '搜索设置',
                      children: [
                        SettingSlider(
                          title: '每批加载结果数量',
                          subtitle: '$searchResultBatchSize 条',
                          leading: const SettingRowIcon(CupertinoIcons.search),
                          value: searchResultBatchSize.toDouble(),
                          min: 5,
                          max: 50,
                          divisions: 9,
                          onChanged: (value) {
                            settingsProvider.updateSource(
                              (latest) => latest.copyWith(
                                searchResultBatchSize: value.round(),
                              ),
                            );
                          },
                        ),
                        IOSListTile(
                          leading: const SettingRowIcon(
                            CupertinoIcons.info_circle,
                          ),
                          title: '提示',
                          subtitle: '搜索和换源时，每加载指定数量的有效结果后会暂停，点击"加载更多"继续',
                          showChevron: false,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),

                // 日志设置
                Consumer<SettingsProvider>(
                  builder: (context, settingsProvider, child) {
                    final enableLogging = settingsProvider.privacy.recordLog;
                    return SettingSection(
                      title: '日志设置',
                      children: [
                        SettingSwitch(
                          title: '启用日志记录',
                          subtitle: '记录应用运行日志',
                          leading: const SettingRowIcon(
                            CupertinoIcons.doc_text,
                          ),
                          value: enableLogging,
                          onChanged: (value) {
                            settingsProvider.updatePrivacy(
                              (latest) => latest.copyWith(
                                recordLog: value,
                              ),
                            );
                          },
                        ),
                        SettingDropdown<String>(
                          title: '日志级别',
                          subtitle: _logLevel,
                          leading: const SettingRowIcon(CupertinoIcons.layers),
                          value: _logLevel,
                          items: ['DEBUG', 'INFO', 'WARN', 'ERROR']
                              .map(
                                (level) => DropdownMenuItem(
                                  value: level,
                                  child: Text(level),
                                ),
                              )
                              .toList(),
                          onChanged: enableLogging
                              ? (String? value) {
                                  if (value != null) {
                                    setState(() {
                                      _logLevel = value;
                                    });
                                    _saveSetting('log_level', value);
                                  }
                                }
                              : null,
                        ),
                        SettingActionTile(
                          title: '查看日志',
                          subtitle: enableLogging ? '查看应用运行日志' : '请先启用日志记录',
                          leading: const SettingRowIcon(CupertinoIcons.eye),
                          onTap: enableLogging ? () => _showLogs() : null,
                        ),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 24),

                // 界面设置
                SettingSection(
                  title: '界面设置',
                  children: [
                    SettingActionTile(
                      title: 'TTS设置',
                      subtitle: '朗读功能配置',
                      leading: const SettingRowIcon(CupertinoIcons.speaker_2),
                      onTap: () => context.goToTtsConfig(),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // 系统设置
                SettingSection(
                  title: '系统设置',
                  children: [
                    SettingActionTile(
                      title: '修复书籍编码',
                      subtitle: '修复导入书籍的编码问题（解决乱码）',
                      leading: const SettingRowIcon(CupertinoIcons.wrench),
                      onTap: () => _fixBooksEncoding(),
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // 开发者选项
                SettingSection(
                  title: '开发者选项',
                  children: [
                    SettingSwitch(
                      title: '调试模式',
                      subtitle: '启用调试功能和详细日志',
                      leading: const SettingRowIcon(CupertinoIcons.ant),
                      value: _enableDebugMode,
                      onChanged: (value) {
                        setState(() {
                          _enableDebugMode = value;
                        });
                        _saveSetting('enable_debug_mode', value);
                      },
                    ),
                    SettingActionTile(
                      title: '性能监控',
                      subtitle: '查看应用性能数据',
                      leading: const SettingRowIcon(CupertinoIcons.speedometer),
                      onTap: _enableDebugMode
                          ? () => _showPerformanceMonitor()
                          : null,
                    ),
                  ],
                ),
                const SizedBox(height: 24),

                // 关于应用
                SettingSection(
                  title: '关于应用',
                  children: [
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.app),
                      title: '应用版本',
                      subtitle: _packageInfo?.version ?? 'Unknown',
                      showChevron: false,
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.number),
                      title: '构建号',
                      subtitle: _packageInfo?.buildNumber ?? 'Unknown',
                      showChevron: false,
                    ),
                    IOSListTile(
                      leading: const SettingRowIcon(CupertinoIcons.cube_box),
                      title: '包名',
                      subtitle: _packageInfo?.packageName ?? 'Unknown',
                      showChevron: false,
                    ),
                    SettingActionTile(
                      title: '开源许可',
                      subtitle: '查看开源许可证',
                      leading: const SettingRowIcon(
                        CupertinoIcons.doc_plaintext,
                      ),
                      onTap: () => _showLicenses(),
                    ),
                    SettingActionTile(
                      title: '隐私与安全',
                      subtitle: '查看联网说明与隐私政策',
                      leading: const SettingRowIcon(CupertinoIcons.shield),
                      onTap: () => context.pushNamed('settingsPrivacy'),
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

  void _showLogs() {
    context.goToLogsViewer();
  }

  Future<void> _fixBooksEncoding() async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '修复书籍编码',
      content:
          '此操作将重新检测所有本地TXT书籍的编码，可能需要一些时间。\n\n如果您的书籍显示乱码，可以尝试此操作来修复。\n\n确定要继续吗？',
      confirmText: '确定',
    );

    if (!confirmed || !mounted) return;

    showCupertinoDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const CupertinoAlertDialog(
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CupertinoActivityIndicator(radius: 14),
            SizedBox(height: 16),
            Text('正在修复编码...'),
          ],
        ),
      ),
    );

    try {
      final databaseService = context.read<DatabaseService>();
      final bookRepository = BookRepository(databaseService: databaseService);
      final fixer = BookEncodingFixer(bookRepository: bookRepository);

      final fixedCount = await fixer.fixAllLocalBooks();

      if (!mounted) return;

      Navigator.pop(context);

      showCupertinoDialog(
        context: context,
        builder: (context) => CupertinoAlertDialog(
          title: const Text('修复完成'),
          content: Padding(
            padding: const EdgeInsets.only(top: 16),
            child: Text('成功修复了 $fixedCount 本书籍的编码\n\n请重新打开书籍查看效果'),
          ),
          actions: [
            CupertinoDialogAction(
              onPressed: () => Navigator.pop(context),
              child: const Text('确定'),
            ),
          ],
        ),
      );
    } catch (e) {
      if (!mounted) return;

      Navigator.pop(context);

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('修复失败: $e')));
    }
  }

  void _showPerformanceMonitor() {
    context.goToPerformanceMonitor();
  }

  void _showLicenses() {
    showLicensePage(context: context);
  }
}
