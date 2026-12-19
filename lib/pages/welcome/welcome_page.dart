import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/constants/welcome_strings.dart';
import 'package:legado_ios/pages/welcome/first_read_actions.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:shared_preferences/shared_preferences.dart';

class WelcomePage extends StatefulWidget {
  const WelcomePage({super.key});

  @override
  State<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends State<WelcomePage> {
  bool _busy = false;

  Future<void> _start(_FirstReadTask task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final sample = task == _FirstReadTask.sample
          ? await prepareLocalReadingSample(context)
          : null;
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      if (!await prefs.setBool('onboarding_completed', true)) {
        throw StateError('Could not save onboarding completion');
      }
      if (!mounted) return;

      if (task != _FirstReadTask.skip) {
        final router = GoRouter.of(context);
        final delegate = router.routerDelegate;
        // A push captures its base route immediately. Wait for the home stack
        // before pushing so Back never returns to the completed welcome page.
        void openTask() {
          if (delegate.currentConfiguration.uri.path != AppRouter.home) return;
          delegate.removeListener(openTask);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            final home = router.routerDelegate.navigatorKey.currentContext;
            if (home == null || !home.mounted) return;
            switch (task) {
              case _FirstReadTask.sample:
                home.goToMediaReader(sample!);
              case _FirstReadTask.file:
                importAndReadBook(home);
              case _FirstReadTask.sources:
                home.goToSourceImportExport();
              case _FirstReadTask.manageSources:
                home.goToSourceList();
              case _FirstReadTask.search:
                home.goToSearch();
              case _FirstReadTask.backup:
                home.goToSettingsBackup();
              case _FirstReadTask.skip:
                break;
            }
          });
        }

        delegate.addListener(openTask);
      }
      context.goHome(mainTabIndex: 0);
    } catch (error, stack) {
      AppLogger.instance.error('无法启动首读任务', error, stack);
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('暂时无法继续，请重试')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      onPressed: _busy
                          ? null
                          : () => _start(_FirstReadTask.skip),
                      child: const Text(WelcomeStrings.skip),
                    ),
                  ),
                  Text('开始第一段阅读', style: theme.textTheme.headlineMedium),
                  const SizedBox(height: 8),
                  Text(
                    '选一种方式，把第一本书放进书架。',
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 24),
                  FilledButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _start(_FirstReadTask.sample),
                    icon: const Icon(Icons.auto_stories_outlined),
                    label: const Text('试读《${LocalReadingSample.title}》'),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '原创短篇，无需联网即可阅读。',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  OutlinedButton.icon(
                    onPressed: _busy ? null : () => _start(_FirstReadTask.file),
                    icon: const Icon(Icons.upload_file_outlined),
                    label: const Text('从文件导入'),
                  ),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _start(_FirstReadTask.backup),
                    icon: const Icon(Icons.restore_outlined),
                    label: const Text('恢复备份'),
                  ),
                  const Divider(height: 32),
                  Text('在线阅读', style: theme.textTheme.titleMedium),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _start(_FirstReadTask.sources),
                    icon: const Icon(Icons.list_alt_outlined),
                    label: const Text('已有书源'),
                  ),
                  const Text('从可信渠道获取并导入规则。规则不附带图书，请仅用于有权访问的网站。导入页提供格式教程。'),
                  TextButton(
                    onPressed: _busy
                        ? null
                        : () => _start(_FirstReadTask.manageSources),
                    child: const Text('查找已导入的书源'),
                  ),
                  TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _start(_FirstReadTask.search),
                    icon: const Icon(Icons.search),
                    label: const Text('按书名或作者搜书'),
                  ),

                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _FirstReadTask {
  sample,
  file,
  sources,
  manageSources,
  search,
  backup,
  skip,
}
