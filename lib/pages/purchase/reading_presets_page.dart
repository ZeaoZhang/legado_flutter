import 'dart:async';

import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/models/reading/reader_typography_preset.dart';
import 'package:legado_ios/repositories/config_repository.dart';
import 'package:legado_ios/services/purchase/pro_store.dart';
import 'package:legado_ios/services/purchase/reading_presets.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opens the reader's preset picker for the current in-memory typography.
Future<ReadingPreset?> showReaderPresets(
  BuildContext context,
  ReadConfig current,
) => Navigator.of(context).push<ReadingPreset>(
  CupertinoPageRoute(builder: (_) => ReadingPresetsPage(current: current)),
);

class ReadingPresetsPage extends StatefulWidget {
  const ReadingPresetsPage({super.key, this.repository, this.current});

  final ConfigRepository? repository;
  final ReadConfig? current;

  @override
  State<ReadingPresetsPage> createState() => _ReadingPresetsPageState();
}

class _ReadingPresetsPageState extends State<ReadingPresetsPage>
    with WidgetsBindingObserver {
  final _store = const ProStore();
  late final _presets = ReadingPresets(widget.repository ?? ConfigRepository());
  late final StreamSubscription<void> _storeUpdates;
  ProStoreStatus? _status;
  List<ReadingPreset>? _saved;
  bool _checking = false;
  bool _refreshOnCompletion = false;
  bool _working = false;
  bool _loadFailed = false;
  bool get _canManage => !_checking && !_working && _status?.isOwned == true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _storeUpdates = _store.entitlementChanges.listen((_) => _refresh());
    unawaited(_check(_store.status));
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_storeUpdates.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && !_checking) _refresh();
  }

  void _refresh() {
    if (_checking) {
      _refreshOnCompletion = true;
    } else {
      unawaited(_check(_store.status));
    }
  }

  Future<void> _check(Future<ProStoreStatus> Function() request) async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      do {
        _refreshOnCompletion = false;
        final status = await request();
        if (!mounted) return;
        if (!_refreshOnCompletion) setState(() => _status = status);
        request = _store.status;
      } while (_refreshOnCompletion);
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _load() async {
    setState(() => _loadFailed = false);
    try {
      final saved = await _presets.load();
      if (mounted) setState(() => _saved = saved);
    } catch (_) {
      if (mounted) setState(() => _loadFailed = true);
    }
  }

  Future<ReadConfigManager> _manager() async => ReadConfigManager(
    sharedPreferences: await SharedPreferences.getInstance(),
  );

  Future<ReadConfig> _currentConfig() async =>
      widget.current ?? await (await _manager()).loadReadConfig();

  void _notice(String text) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _change(
    Future<void> Function() action, {
    void Function(String)? onError,
  }) async {
    final reportError = onError ?? _notice;
    if (!_canManage) {
      reportError('暂时无法验证 Pro 权益，请刷新后重试。');
      return;
    }
    setState(() => _working = true);
    try {
      await _check(_store.status);
      if (!mounted || ModalRoute.of(context)?.isActive != true) {
        onError?.call('预设页面已关闭。');
        return;
      }
      if (_checking || _status?.isOwned != true) {
        reportError('暂时无法验证 Pro 权益，请刷新后重试。');
        return;
      }
      await action();
    } on ReadingPresetNameConflict {
      if (mounted) reportError('此名称已存在');
    } catch (_) {
      if (mounted) reportError('未能保存更改，请重试。');
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _save() async {
    final saved = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      barrierDismissible: false,
      builder: (_) => _PresetNameDialog(
        names: _saved!.map((p) => p.name).toSet(),
        onSave: (name) async {
          String? error;
          await _change(() async {
            final saved = await _presets.save(name, await _currentConfig());
            if (mounted) setState(() => _saved = saved);
          }, onError: (message) => error = message);
          return error;
        },
      ),
    );
    if (mounted && saved == true) _notice('已保存当前排版。');
  }

  Future<void> _delete(ReadingPreset preset) async {
    final confirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('删除预设？'),
        content: Text('将删除「${preset.name}」，不会改变当前阅读排版。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _change(() async {
      final saved = await _presets.delete(preset.name);
      if (mounted) setState(() => _saved = saved);
    });
  }

  Future<void> _apply(ReadingPreset preset) => _change(() async {
    if (widget.current != null) {
      if (ModalRoute.of(context)?.isCurrent == true) {
        Navigator.of(context).pop<ReadingPreset>(preset);
      }
      return;
    }
    final manager = await _manager();
    final updated = preset.applyTo(await manager.loadReadConfig());
    if (!await manager.saveReadConfig(updated)) throw StateError('Save failed');
    if (mounted) _notice('已切换排版，重新打开阅读器后生效。');
  });

  Future<void> _preview(
    String name,
    ReadConfig Function(ReadConfig) style, {
    ReadingPreset? preset,
  }) async {
    try {
      final config = style(await _currentConfig());
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final apply = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: Text('$name · 排版预览'),
          content: SizedBox(width: 360, child: _PresetSample(config: config)),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('关闭'),
            ),
            if (preset != null && _canManage)
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: Text(widget.current == null ? '切换至此预设' : '应用此方案'),
              ),
          ],
        ),
      );
      if (mounted && apply == true && preset != null) await _apply(preset);
    } catch (_) {
      if (mounted) _notice('无法读取阅读排版，请重试。');
    }
  }

  String get _storeMessage {
    if (_checking) return '正在核验 App Store 状态…';
    return switch (_status?.state) {
      ProStoreState.owned => '已验证 Pro 权益',
      ProStoreState.available =>
        _status?.price == null ? '无法获取价格，请刷新重试。' : '一次买断，无订阅',
      ProStoreState.busy => 'App Store 仍在处理上次请求，请稍后刷新。',
      ProStoreState.pending => '交易待确认，确认后请刷新。',
      ProStoreState.cancelled => '操作已取消，未解锁 Pro。',
      ProStoreState.revoked => 'Pro 权益已撤销；本机预设仍保留。',
      ProStoreState.unsupported => '购买和恢复需要 iOS 15 或更高版本，仍可免费预览。',
      ProStoreState.unavailable || null => '暂时无法核验权益，请检查网络后重试。',
    };
  }

  @override
  Widget build(BuildContext context) {
    final price = _status?.price;
    final saved = _saved;
    return Scaffold(
      appBar: AppBar(title: const Text('阅读排版预设')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text('阅读排版 Pro', style: Theme.of(context).textTheme.headlineSmall),
            const Text('一次买断，保存多套命名排版并随时切换。基础排版设置继续免费。'),
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(_storeMessage)),
            if (_checking) const LinearProgressIndicator(),
            if (_status?.state != ProStoreState.unsupported)
              Wrap(
                spacing: 8,
                children: [
                  if (price != null &&
                      (_status?.state == ProStoreState.available ||
                          _status?.state == ProStoreState.cancelled ||
                          _status?.state == ProStoreState.revoked))
                    FilledButton(
                      onPressed: _checking || _working
                          ? null
                          : () => _check(_store.purchase),
                      child: Text('买断 Pro · $price'),
                    ),
                  OutlinedButton(
                    onPressed: _checking || _working
                        ? null
                        : () => _check(_store.restore),
                    child: const Text('恢复购买'),
                  ),
                  TextButton(
                    onPressed: _checking || _working
                        ? null
                        : () => _check(_store.status),
                    child: const Text('刷新权益'),
                  ),
                ],
              ),
            if (_status?.state != ProStoreState.unsupported)
              const Text('恢复购买仅恢复 Pro 权益。本机保存的方案不会从 App Store 恢复。'),
            const Divider(),
            Text('免费预览', style: Theme.of(context).textTheme.titleMedium),
            Wrap(
              spacing: 8,
              children: [
                if (widget.current != null)
                  OutlinedButton(
                    onPressed: () => _preview('当前排版', (config) => config),
                    child: const Text('预览当前排版'),
                  ),
                for (final preset in ReaderTypographyPreset.values)
                  OutlinedButton(
                    onPressed: () => _preview(preset.label, (config) {
                      final v = preset.presetValues;
                      return config.copyWith(
                        textSize: v.textSize,
                        lineSpacing: v.lineSpacing,
                        letterSpacing: v.letterSpacing,
                        paragraphSpacing: v.paragraphSpacing,
                        paddingLeft: v.paddingHorizontal,
                        paddingRight: v.paddingHorizontal,
                        paddingTop: v.paddingTop,
                        paddingBottom: v.paddingBottom,
                      );
                    }),
                    child: Text(preset.label),
                  ),
              ],
            ),
            const Divider(),
            Text('我的预设', style: Theme.of(context).textTheme.titleMedium),
            if (!_canManage) const Text('已保存的排版可预览；保存、切换和删除需验证 Pro 权益。'),
            if (_loadFailed)
              TextButton(onPressed: _load, child: const Text('预设读取失败，重试'))
            else if (saved == null)
              const LinearProgressIndicator()
            else ...[
              if (saved.isEmpty) const Text('还没有保存的预设。'),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: FilledButton.tonal(
                  onPressed: _canManage ? _save : null,
                  child: Text(widget.current == null ? '保存当前排版' : '保存为我的方案'),
                ),
              ),
              for (final preset in saved)
                ListTile(
                  title: Text(preset.name),
                  subtitle: const Text('点按预览'),
                  onTap: () =>
                      _preview(preset.name, preset.applyTo, preset: preset),
                  trailing: IconButton(
                    tooltip: '删除 ${preset.name}',
                    onPressed: _canManage ? () => _delete(preset) : null,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _PresetSample extends StatelessWidget {
  const _PresetSample({required this.config});

  final ReadConfig config;

  @override
  Widget build(BuildContext context) {
    final style = config.textStyle.copyWith(
      color: config.textColor,
      height: config.lineSpacing,
    );
    final padding = config.pagePadding;
    return ColoredBox(
      color: config.backgroundColor,
      child: Padding(
        // Leave space for the sample even in a narrow dialog.
        padding: EdgeInsets.fromLTRB(
          padding.left.clamp(0.0, 40.0).toDouble(),
          padding.top.clamp(0.0, 48.0).toDouble(),
          padding.right.clamp(0.0, 40.0).toDouble(),
          padding.bottom.clamp(0.0, 48.0).toDouble(),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '清晨的光落在书页上，窗外的树影随风轻轻摇动。',
              style: style,
              textAlign: config.textAlign,
            ),
            SizedBox(
              height: config.paragraphSpacing.clamp(0.0, 64.0).toDouble(),
            ),
            Text('翻过一页，故事又向前走了一小步。', style: style, textAlign: config.textAlign),
          ],
        ),
      ),
    );
  }
}

class _PresetNameDialog extends StatefulWidget {
  const _PresetNameDialog({required this.names, required this.onSave});

  final Set<String> names;
  final Future<String?> Function(String) onSave;

  @override
  State<_PresetNameDialog> createState() => _PresetNameDialogState();
}

class _PresetNameDialogState extends State<_PresetNameDialog> {
  final _formKey = GlobalKey<FormState>();
  final _controller = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(_controller.text.trim());
    if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('保存当前排版', style: Theme.of(context).textTheme.titleLarge),
              TextFormField(
                controller: _controller,
                autofocus: true,
                readOnly: _saving,
                textInputAction: TextInputAction.done,
                maxLength: ReadingPresets.maxNameLength,
                decoration: const InputDecoration(labelText: '预设名称'),
                validator: (value) {
                  final name = (value ?? '').trim();
                  if (name.isEmpty) return '请输入预设名称';
                  if (name.length > ReadingPresets.maxNameLength) {
                    return '预设名称过长';
                  }
                  if (widget.names.contains(name)) return '此名称已存在';
                  return null;
                },
                onFieldSubmitted: (_) => _submit(),
              ),
              if (_error case final error?)
                Semantics(liveRegion: true, child: Text(error)),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 8,
                  children: [
                    TextButton(
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: Text(_saving ? '正在保存…' : '保存'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
