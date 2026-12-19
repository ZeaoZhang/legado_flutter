import 'package:flutter/material.dart';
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
        appBar: AppBar(title: const Text('Siri 快捷指令设置')),
        body: ValueListenableBuilder<bool>(
          valueListenable: SiriShortcutService.instance.isEditing,
          builder: (context, isEditing, _) {
            final enabled = SiriShortcutService.isSupported && !isEditing;
            return ListView(
              children: [
                for (final action in SiriShortcutAction.values)
                  ListTile(
                    title: Text(action.title),
                    subtitle: Text('“${action.invocationPhrase}”'),
                    trailing: const Icon(Icons.chevron_right),
                    enabled: enabled,
                    onTap: enabled ? () => _edit(context, action) : null,
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
