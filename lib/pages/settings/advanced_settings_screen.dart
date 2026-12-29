import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_save_feedback.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/pages/settings/widgets/setting_action_tile.dart';
import 'package:legado_ios/pages/settings/widgets/setting_confirm_dialog.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/setting_switch.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/fix_book_encoding.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';

class AdvancedSettingsScreen extends StatelessWidget {
  const AdvancedSettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final settings = context.watch<SettingsProvider>();
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          settingsNavigationBar(context, '高级设置'),
          SettingsContentSliver(
            child: Column(
              children: [
                const SizedBox(height: 16),
                SettingSection(
                  title: '运行日志',
                  children: [
                    SettingSwitch(
                      title: '启用日志记录',
                      subtitle: '将错误信息保存在本机，方便排查问题',
                      leading: const SettingRowIcon(CupertinoIcons.doc_text),
                      value: settings.privacy.recordLog,
                      onChanged: (value) => saveSettingResult(
                        context,
                        settings.updatePrivacyResult(
                          (latest) => latest.copyWith(recordLog: value),
                        ),
                      ),
                    ),
                    if (settings.privacy.recordLog)
                      SettingActionTile(
                        title: '查看日志',
                        leading: const SettingRowIcon(CupertinoIcons.eye),
                        onTap: context.goToLogsViewer,
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                SettingSection(
                  title: '本地书籍',
                  children: [
                    SettingActionTile(
                      title: '修复书籍编码',
                      subtitle: '重新检测本地 TXT 文件的编码，尝试修复乱码',
                      leading: const SettingRowIcon(CupertinoIcons.wrench),
                      showChevron: false,
                      onTap: () => _fixBooksEncoding(context),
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

  Future<void> _fixBooksEncoding(BuildContext context) async {
    final confirmed = await SettingConfirmDialog.show(
      context,
      title: '修复书籍编码',
      content: '将重新检测所有本地 TXT 书籍的编码。书籍较多时可能需要一些时间，确定继续吗？',
      confirmText: '确定',
    );

    if (!confirmed || !context.mounted) return;

    showCupertinoDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => const PopScope(
        canPop: false,
        child: CupertinoAlertDialog(
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CupertinoActivityIndicator(radius: 14),
              SizedBox(height: 16),
              Text('正在修复编码…'),
            ],
          ),
        ),
      ),
    );

    try {
      final databaseService = context.read<DatabaseService>();
      final bookRepository = BookRepository(databaseService: databaseService);
      final fixer = BookEncodingFixer(bookRepository: bookRepository);

      final fixedCount = await fixer.fixAllLocalBooks();

      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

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
      if (!context.mounted) return;

      Navigator.of(context, rootNavigator: true).pop();

      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text('修复失败: $e')));
    }
  }
}
