import 'dart:async';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/source_credential_state.dart';
import 'package:legado_ios/pages/login/universal_login_page.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

enum SourceLoginActionResult { saved, cleared }

/// Shared manual entry point. Credential presence is never an auth probe.
class LoginButtonWidget extends StatefulWidget {
  final BookSource bookSource;
  final FutureOr<void> Function()? onLoginSuccess;
  final FutureOr<void> Function()? onLogout;
  final bool indicatorOnly;
  final bool compact;

  const LoginButtonWidget({
    super.key,
    required this.bookSource,
    this.onLoginSuccess,
    this.onLogout,
    this.indicatorOnly = false,
    this.compact = false,
  });

  static Future<SourceLoginActionResult?> manage(
    BuildContext context,
    BookSource source,
  ) async {
    if (!SourceCredentialStore.canLogin(source)) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('请在书源编辑页配置登录地址')));
      return null;
    }
    final state = await SourceCredentialStore.instance.read(source);
    if (!context.mounted) return null;
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(source.bookSourceName),
              subtitle: Text(_label(state)),
            ),
            ListTile(
              leading: const Icon(Icons.login),
              title: Text(
                state == SourceCredentialState.saved ? '重新登录' : '登录书源',
              ),
              onTap: () => Navigator.pop(sheetContext, 'login'),
            ),
            if (state != SourceCredentialState.none)
              ListTile(
                leading: const Icon(Icons.delete_outline),
                title: const Text('清除登录信息'),
                onTap: () => Navigator.pop(sheetContext, 'clear'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return null;
    if (action == 'clear') {
      return await clear(context, source)
          ? SourceLoginActionResult.cleared
          : null;
    }
    if (action != 'login') return null;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => UniversalLoginPage(bookSource: source)),
    );
    if (saved != true) return null;
    // Persistence broadcasts as well; explicitly reread before notifying callers.
    await SourceCredentialStore.instance.read(source);
    if (context.mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('登录信息已保存，请通过实际访问确认')));
    }
    return SourceLoginActionResult.saved;
  }

  static Future<bool> clear(BuildContext context, BookSource source) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除登录信息'),
        content: const Text('将清除该书源的 Cookie、登录请求头及保存的表单信息，后续访问可能需要重新登录。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return false;
    final result = await SourceLoginFlowHelper.clearSourceCookies(
      source: source,
    );
    await SourceCredentialStore.instance.read(source);
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.success
                ? '已清除登录信息'
                : '部分登录信息未能清除：${result.errors.join('；')}。请重试。',
          ),
        ),
      );
    }
    return result.success;
  }

  static String _label(SourceCredentialState state) => switch (state) {
    SourceCredentialState.none => '无登录信息',
    SourceCredentialState.saved => '已保存登录信息',
    SourceCredentialState.readFailed => '读取登录信息失败',
  };

  @override
  State<LoginButtonWidget> createState() => _LoginButtonWidgetState();
}

class _LoginButtonWidgetState extends State<LoginButtonWidget> {
  SourceCredentialState? _state;
  bool _busy = false;
  int _readGeneration = 0;

  @override
  void initState() {
    super.initState();
    SourceCredentialStore.instance.addListener(_reload);
    _reload();
  }

  @override
  void didUpdateWidget(LoginButtonWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.bookSource != widget.bookSource) _reload();
  }

  Future<void> _reload() async {
    final generation = ++_readGeneration;
    final state = await SourceCredentialStore.instance.read(widget.bookSource);
    if (mounted && generation == _readGeneration) {
      setState(() => _state = state);
    }
  }

  @override
  void dispose() {
    SourceCredentialStore.instance.removeListener(_reload);
    super.dispose();
  }

  Future<void> _manage() async {
    setState(() => _busy = true);
    try {
      final result = await LoginButtonWidget.manage(context, widget.bookSource);
      if (!mounted) return;
      await _reload();
      if (!mounted) return;
      if (result == SourceLoginActionResult.saved) {
        await widget.onLoginSuccess?.call();
      }
      if (result == SourceLoginActionResult.cleared) {
        await widget.onLogout?.call();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!SourceCredentialStore.canLogin(widget.bookSource)) {
      return const SizedBox.shrink();
    }
    final state = _state;
    if (widget.indicatorOnly) {
      return Tooltip(
        message: state == null ? '读取登录信息中' : LoginButtonWidget._label(state),
        child: Icon(
          state == SourceCredentialState.saved
              ? Icons.cookie_outlined
              : Icons.login,
          size: 16,
        ),
      );
    }
    if (widget.compact) {
      return IconButton(
        tooltip: state == null ? '读取登录信息中' : LoginButtonWidget._label(state),
        onPressed: _busy ? null : _manage,
        icon: Icon(
          state == SourceCredentialState.saved
              ? Icons.cookie_outlined
              : Icons.login,
        ),
      );
    }
    return OutlinedButton.icon(
      onPressed: _busy ? null : _manage,
      icon: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.login, size: 18),
      label: Text(
        state == null
            ? '读取登录信息中'
            : state == SourceCredentialState.none
            ? '登录书源'
            : LoginButtonWidget._label(state),
      ),
    );
  }
}

class LoginStatusIndicator extends StatelessWidget {
  final BookSource bookSource;
  const LoginStatusIndicator({super.key, required this.bookSource});

  @override
  Widget build(BuildContext context) =>
      LoginButtonWidget(bookSource: bookSource, indicatorOnly: true);
}
