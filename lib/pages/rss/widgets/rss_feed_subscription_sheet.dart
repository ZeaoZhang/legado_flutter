import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/rss_source.dart';
import 'package:legado_ios/providers/rss_management_provider.dart';
import 'package:legado_ios/services/import/rss_import_preview_service.dart';

enum RssFeedSheetAction { open, import, manual }

typedef RssFeedSheetResult = ({RssFeedSheetAction action, RssSource? source});

class RssFeedSubscriptionSheet extends StatefulWidget {
  const RssFeedSubscriptionSheet({super.key, required this.provider});

  final RSSManagementProvider provider;

  static Future<RssFeedSheetResult?> show(
    BuildContext context,
    RSSManagementProvider provider,
  ) => showModalBottomSheet<RssFeedSheetResult>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    enableDrag: false,
    isDismissible: false,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => RssFeedSubscriptionSheet(provider: provider),
  );

  @override
  State<RssFeedSubscriptionSheet> createState() =>
      _RssFeedSubscriptionSheetState();
}

class _RssFeedSubscriptionSheetState extends State<RssFeedSubscriptionSheet> {
  final _address = TextEditingController();
  CancelToken? _request;
  RssFeedPreview? _preview;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _request?.cancel();
    _address.dispose();
    super.dispose();
  }

  void _reset() {
    _request?.cancel();
    setState(() {
      _request = null;
      _preview = null;
      _error = null;
    });
  }

  Future<void> _validate() async {
    if (_request != null || _saving) return;
    final url = parseRssFeedAddress(_address.text);
    if (url == null) {
      setState(() => _error = '请输入完整的 HTTP 或 HTTPS 订阅地址。');
      return;
    }
    FocusScope.of(context).unfocus();
    final request = CancelToken();
    setState(() {
      _preview = null;
      _error = null;
      _request = request;
    });
    try {
      final preview = await widget.provider.previewStandardFeed(
        url.toString(),
        request,
      );
      if (mounted && _request == request) {
        setState(() => _preview = preview);
      }
    } on ImportPreviewError catch (error) {
      if (mounted && _request == request) {
        setState(() => _error = error.message);
      }
    } catch (_) {
      if (mounted && _request == request) {
        setState(() => _error = '无法读取订阅地址，请检查网络后重试。');
      }
    } finally {
      if (mounted && _request == request) {
        setState(() => _request = null);
      }
    }
  }

  void _finish(RssFeedSheetAction action, [RssSource? source]) {
    Navigator.of(context).pop((action: action, source: source));
  }

  Future<void> _subscribe(RssFeedPreview preview) async {
    if (_saving) return;
    if (preview.existing case final existing?) {
      _finish(RssFeedSheetAction.open, existing);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final source = await widget.provider.subscribeToStandardFeed(preview);
      if (mounted) _finish(RssFeedSheetAction.open, source);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '未能保存订阅，请重试。';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final preview = _preview;
    final primaryAction = FilledButton(
      onPressed: _request != null || _saving
          ? null
          : preview == null
          ? _validate
          : () => _subscribe(preview),
      child: Text(
        _request != null
            ? '正在验证…'
            : _saving
            ? '正在订阅…'
            : preview == null
            ? '验证并预览'
            : preview.existing != null
            ? '查看订阅'
            : '订阅并阅读',
        textAlign: TextAlign.center,
      ),
    );
    return PopScope(
      canPop: !_saving,
      child: AnimatedPadding(
        duration: const Duration(milliseconds: 160),
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Semantics(
                              header: true,
                              child: Text(
                                preview == null ? '添加订阅' : '订阅预览',
                                style: theme.textTheme.titleLarge,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: '关闭',
                            onPressed: _saving
                                ? null
                                : () => Navigator.of(context).pop(),
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ],
                      ),
                      if (preview == null) ...[
                        Text(
                          '粘贴 RSS 或 Atom 地址，先预览文章，再确认订阅。',
                          style: theme.textTheme.bodyMedium,
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          key: const ValueKey('rss-feed-address'),
                          controller: _address,
                          enabled: !_saving,
                          onChanged: (_) => _reset(),
                          onSubmitted: (_) => _validate(),
                          autocorrect: false,
                          enableSuggestions: false,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.go,
                          decoration: const InputDecoration(
                            labelText: '订阅地址',
                            hintText: 'https://example.com/feed',
                            prefixIcon: Icon(Icons.link_rounded),
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      if (_error case final error?)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(
                              error,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        ),
                      if (_request != null)
                        const Padding(
                          padding: EdgeInsets.only(top: 12),
                          child: LinearProgressIndicator(
                            semanticsLabel: '正在验证订阅',
                          ),
                        ),
                      if (preview != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          preview.existing?.sourceName ??
                              preview.source.sourceName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          preview.source.sourceUrl,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        if (preview.existing != null)
                          const Text('已订阅，不会覆盖原有设置。')
                        else if (preview.articles.isEmpty)
                          const Text('订阅有效，当前没有可预览的文章。')
                        else ...[
                          Text('文章预览', style: theme.textTheme.labelLarge),
                          for (final article in preview.articles.take(3))
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                article.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            onPressed: _saving ? null : _reset,
                            child: const Text('更改地址'),
                          ),
                        ),
                      ],
                      const SizedBox(height: 16),
                      if (preview == null) primaryAction,
                      if (preview == null && _request == null)
                        Wrap(
                          children: [
                            TextButton(
                              onPressed: () =>
                                  _finish(RssFeedSheetAction.import),
                              child: const Text('导入源配置'),
                            ),
                            TextButton(
                              onPressed: () =>
                                  _finish(RssFeedSheetAction.manual),
                              child: const Text('手动填写规则'),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
              if (preview != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: primaryAction,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
