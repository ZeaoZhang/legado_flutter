import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/pages/settings/widgets/setting_row_icon.dart';
import 'package:legado_ios/pages/settings/widgets/setting_section.dart';
import 'package:legado_ios/pages/settings/widgets/settings_content_sliver.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/services/siri_shortcut_service.dart';
import 'package:siri_shortcuts/siri_shortcuts.dart';

class SiriShortcutsSettingsPage extends StatelessWidget {
  const SiriShortcutsSettingsPage({super.key});

  Future<void> _edit(BuildContext context, SiriShortcutAction action) async {
    final service = SiriShortcutService.instance;
    if (!SiriShortcutService.isSupported || service.isEditing.value) return;

    String? message;
    try {
      final result = await service.editShortcut(action);
      final error = result.errorMessage;
      message = error != null
          ? '无法编辑 Siri 快捷指令：$error'
          : switch (result.status) {
              CreateShortcutStatus.cancelled => null,
              CreateShortcutStatus.added => '已添加 Siri 快捷指令',
              CreateShortcutStatus.updated => '已更新 Siri 快捷指令',
              CreateShortcutStatus.deleted => '已删除 Siri 快捷指令',
            };
    } on PlatformException catch (error) {
      message = '无法编辑 Siri 快捷指令：${error.message ?? error.code}';
    }

    if (message == null ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    return ScaffoldMessenger(
      child: Scaffold(
        body: CustomScrollView(
          slivers: [
            settingsNavigationBar(context, 'Siri 快捷指令'),
            SettingsContentSliver(
              child: ValueListenableBuilder<bool>(
                valueListenable: SiriShortcutService.instance.isEditing,
                builder: (context, isEditing, _) {
                  final enabled = SiriShortcutService.isSupported && !isEditing;
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: SettingSection(
                      title: '语音操作',
                      subtitle: '轻点一项，在系统中添加或编辑快捷指令。',
                      children: [
                        for (final action in SiriShortcutAction.values)
                          IOSListTile(
                            leading: SettingRowIcon(switch (action) {
                              SiriShortcutAction.continueReading =>
                                CupertinoIcons.book,
                              SiriShortcutAction.readAloud =>
                                CupertinoIcons.speaker_2,
                              SiriShortcutAction.openBookshelf =>
                                CupertinoIcons.square_grid_2x2,
                              SiriShortcutAction.searchBook =>
                                CupertinoIcons.search,
                            }),
                            title: action.title,
                            onTap: enabled
                                ? () => _edit(context, action)
                                : null,
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
