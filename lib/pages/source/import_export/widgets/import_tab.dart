import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/apis/source/book_source_import_export_service.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/pages/qrcode/qrcode_scanner_page.dart';
import 'package:legado_ios/services/book_source_change_notifier.dart';
import 'package:legado_ios/services/search/search_candidates.dart';
import 'package:legado_ios/pages/source/import_export/widgets/import_preview.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/import_option_card.dart';
import 'package:provider/provider.dart';

/// 书源导入标签页
class ImportTab extends StatefulWidget {
  const ImportTab({
    super.key,
    required this.previewRequest,
    required this.onReview,
    this.searchOptions,
    this.searchKeyword,
  });

  final int? previewRequest;
  final ValueChanged<int> onReview;

  final BookSearchOptions? searchOptions;
  final String? searchKeyword;

  @override
  State<ImportTab> createState() => _ImportTabState();
}

class _ImportTabState extends State<ImportTab> {
  @override
  Widget build(BuildContext context) {
    return Consumer<BookSourceImportExportProvider>(
      builder: (context, provider, child) {
        if (provider.isLoading) {
          return _buildLoadingState(provider);
        }

        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if ((
                provider.isCurrentPreviewRequest(widget.previewRequest),
                provider.previewResult,
              ) case (true, final preview?))
                ImportPreview(
                  key: ObjectKey(preview),
                  provider: provider,
                  preview: preview,
                )
              else
                _buildImportMethods(provider),
              if (provider.lastResult != null) ...[
                const SizedBox(height: 16),
                _buildLastResultCard(provider.lastResult!),
              ],
              if (provider.importHistory.isNotEmpty) ...[
                const SizedBox(height: 16),
                _buildHistoryCard(provider),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildLoadingState(BookSourceImportExportProvider provider) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);

    return Center(
      child: Container(
        width: 280,
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CupertinoActivityIndicator(radius: 14),
            const SizedBox(height: 14),
            Text(
              provider.progressMessage ?? '处理中...',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            if (provider.importProgress != null) ...[
              const SizedBox(height: 14),
              LinearProgressIndicator(
                value: provider.importProgress!.percentage,
                minHeight: 6,
                borderRadius: BorderRadius.circular(999),
              ),
              const SizedBox(height: 8),
              Text(
                '${provider.importProgress!.current}/${provider.importProgress!.total}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: tokens.subtitleText,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildImportMethods(BookSourceImportExportProvider provider) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('选择导入方式', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text(
          '单个无冲突且无需检查的书源可直接导入。批量书源和需要检查的规则会先显示预览。',
          style: theme.textTheme.bodySmall?.copyWith(
            color: tokens.subtitleText,
          ),
        ),
        const SizedBox(height: 12),
        _buildMethodTile(
          icon: CupertinoIcons.doc_on_clipboard,
          title: '粘贴链接或规则',
          description: '粘贴书源链接、单条 JSON 或 JSON 数组。',
          color: tokens.primary,
          keyName: 'book-source-import-paste',
          onTap: () => _importFromPaste(provider),
        ),
        const Divider(height: 1),
        _buildMethodTile(
          icon: CupertinoIcons.folder,
          title: '选择文件',
          description: '读取本地 JSON 或 TXT 文件。',
          color: tokens.primary,
          keyName: 'book-source-import-file',
          onTap: () => _importFromFile(provider),
        ),
        if (QRCodeScannerPage.supportsCamera) ...[
          const Divider(height: 1),
          _buildMethodTile(
            icon: CupertinoIcons.qrcode_viewfinder,
            title: '扫描书源二维码',
            description: '扫描规则二维码，也可以返回粘贴。',
            color: tokens.primary,
            keyName: 'book-source-import-scan',
            onTap: () => _importFromScan(provider),
          ),
        ],
      ],
    );
  }

  Widget _buildMethodTile({
    required IconData icon,
    required String title,
    required String description,
    required Color color,
    required String keyName,
    required Future<void> Function() onTap,
  }) {
    return Semantics(
      hint: '必要时先检查书源',
      child: KeyedSubtree(
        key: ValueKey(keyName),
        child: ImportOptionCard(
          icon: icon,
          title: title,
          description: description,
          color: color,
          trailingLabel: '导入',
          onTap: () {
            onTap();
          },
        ),
      ),
    );
  }

  Widget _buildHistoryCard(BookSourceImportExportProvider provider) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    final items = provider.importHistory.take(3).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '最近导入',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 12),
        ...items.map(
          (record) => Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  record.success
                      ? CupertinoIcons.checkmark_circle_fill
                      : CupertinoIcons.exclamationmark_circle_fill,
                  color: record.success ? tokens.success : tokens.error,
                  size: 18,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${_sourceTypeLabel(record.sourceType)} · 成功 ${record.successCount}/${record.totalCount}',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _formatHistorySubtitle(record),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.subtitleText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildLastResultCard(ImportExportResult result) {
    final tokens = AppColorTokens.of(context);
    final theme = Theme.of(context);
    final color = result.success ? tokens.success : tokens.error;

    return Semantics(
      liveRegion: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                result.success
                    ? CupertinoIcons.checkmark_circle_fill
                    : CupertinoIcons.exclamationmark_circle_fill,
                color: color,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  result.message,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (result.totalCount > 0 || result.warnings.isNotEmpty) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildResultChip('新增', result.addedCount, tokens.success),
                _buildResultChip('更新', result.updatedCount, tokens.success),
                _buildResultChip(
                  '跳过',
                  result.skippedCount,
                  tokens.subtitleText,
                ),
                _buildResultChip('失败', result.failedCount, tokens.error),
                if (result.warnings.isNotEmpty)
                  _buildResultChip(
                    '警告',
                    result.warnings.length,
                    tokens.warning,
                  ),
              ],
            ),
          ],
          if (result.errors.isNotEmpty)
            ExpansionTile(
              title: const Text('查看失败原因'),
              children: [for (final error in result.errors) ListTile(title: Text(error))],
            ),
          if (result.totalCount > 0)
            _SearchAfterImport(
              key: ObjectKey(result),
              result: result,
              options: widget.searchOptions,
              keyword: widget.searchKeyword,
            ),
        ],
      ),
    );
  }

  Widget _buildResultChip(String label, int value, Color color) {
    return Text(
      '$label $value',
      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: color),
    );
  }

  String _sourceTypeLabel(ImportSourceType type) {
    switch (type) {
      case ImportSourceType.file:
        return '文件';
      case ImportSourceType.url:
        return 'URL';
      case ImportSourceType.qrcode:
        return '二维码';
      case ImportSourceType.clipboard:
        return '剪贴板';
    }
  }

  String _formatHistorySubtitle(ImportHistoryRecord record) {
    final time = DateTime.fromMillisecondsSinceEpoch(record.timestamp);
    final hour = time.hour.toString().padLeft(2, '0');
    final minute = time.minute.toString().padLeft(2, '0');
    final warningText = record.warnings.isNotEmpty
        ? ' · ${record.warnings.length} 条警告'
        : '';

    return '${time.month}/${time.day} $hour:$minute'
        '${record.url != null ? ' · ${record.url}' : ''}'
        '$warningText';
  }

  Future<void> _importFromPaste(BookSourceImportExportProvider provider) async {
    String text = '';

    final result = await showCupertinoDialog<String>(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Text('粘贴链接或规则'),
        content: Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Builder(
            builder: (context) {
              final inputHeight = ResponsiveUtils.resolvePanelHeight(
                context,
                factor: 0.24,
                minHeight: 150,
                maxHeight: 280,
              );

              return SizedBox(
                height: inputHeight,
                child: CupertinoTextField(
                  onChanged: (value) => text = value,
                  maxLines: null,
                  expands: true,
                  placeholder: '书源链接或 JSON',
                  placeholderStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                  textAlignVertical: TextAlignVertical.top,
                ),
              );
            },
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          CupertinoDialogAction(
            onPressed: () => Navigator.pop(context, text.trim()),
            child: const Text('导入书源'),
          ),
        ],
      ),
    );

    if (!mounted || result == null || result.isEmpty) return;
    final request = await provider.previewFromInput(result);
    await _finishImportRequest(provider, request);
  }

  Future<void> _importFromScan(BookSourceImportExportProvider provider) async {
    final content = await Navigator.of(context).push<String>(
      MaterialPageRoute(
        builder: (_) => const QRCodeScannerPage(returnContent: true),
      ),
    );
    if (!mounted || content == null) return;
    final request = await provider.previewFromInput(content, scanned: true);
    await _finishImportRequest(provider, request);
  }

  Future<void> _importFromFile(BookSourceImportExportProvider provider) async {
    try {
      final platform = Theme.of(context).platform;
      final isDesktop =
          platform == TargetPlatform.macOS ||
          platform == TargetPlatform.windows ||
          platform == TargetPlatform.linux;

      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
        allowMultiple: false,
        withData: !isDesktop,
      );

      if (!mounted || result == null || result.files.isEmpty) {
        return;
      }

      final selectedFile = result.files.first;
      final int? request;
      if (selectedFile.path != null) {
        request = await provider.previewFromFile(selectedFile.path!);
      } else if (selectedFile.bytes != null) {
        final content = utf8.decode(selectedFile.bytes!);
        request = await provider.previewFromText(
          content,
          sourceType: ImportSourceType.file,
        );
      } else {
        _showSnackBar('无法读取文件内容', isSuccess: false);
        return;
      }

      await _finishImportRequest(provider, request);
    } catch (e) {
      _showSnackBar('导入失败: $e', isSuccess: false);
    }
  }

  Future<void> _finishImportRequest(
    BookSourceImportExportProvider provider,
    int? request,
  ) async {
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        request == null ||
        !provider.isCurrentPreviewRequest(request)) {
      return;
    }

    final preview = provider.previewResult;
    if (preview != null) {
      if (canImportWithoutReview(preview)) {
        await provider.confirmImport();
      } else {
        provider.preparePreviewForReview(request);
        widget.onReview(request);
        return;
      }
    }

    if (provider.isCurrentPreviewRequest(request)) {
      _showResultSnackBar(provider.lastResult);
    }
  }

  void _showResultSnackBar(ImportExportResult? result) {
    if (result == null) {
      return;
    }

    _showSnackBar(result.message, isSuccess: result.success);
  }

  void _showSnackBar(String message, {bool isSuccess = true}) {
    if (!mounted) {
      return;
    }

    final tokens = AppColorTokens.of(context);
    final background = isSuccess ? tokens.success : tokens.error;
    final foreground =
        ThemeData.estimateBrightnessForColor(background) == Brightness.light
        ? Colors.black
        : Colors.white;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: foreground)),
        backgroundColor: background,
      ),
    );
  }
}

class _SearchAfterImport extends StatefulWidget {
  const _SearchAfterImport({
    super.key,
    required this.result,
    this.options,
    this.keyword,
  });

  final ImportExportResult result;
  final BookSearchOptions? options;
  final String? keyword;

  @override
  State<_SearchAfterImport> createState() => _SearchAfterImportState();
}

class _SearchAfterImportState extends State<_SearchAfterImport> {
  late Future<SearchCandidates> _candidates;
  int _revision = -1;
  final _changes = BookSourceChangeNotifier.instance;

  @override
  void initState() {
    super.initState();
    _load();
    _changes.addListener(_changed);
  }

  void _load() {
    _revision = _changes.revision;
    _candidates = SearchCandidates.load(
      widget.options ?? const BookSearchOptions.all(),
    );
  }

  void _changed() {
    if (_revision != _changes.revision && !_leaving) setState(_load);
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  bool _leaving = false;

  int _countMatchingWrites(SearchCandidates candidates) {
    final writtenUrls = widget.result.writtenSourceUrls;
    if (writtenUrls.isEmpty) return 0;
    final candidateUrls = candidates.urls;
    return writtenUrls.where(candidateUrls.contains).length;
  }

  void _openSearch(SearchCandidates? snapshot) {
    if (_leaving) return;
    // The notifier increments synchronously, before its debounced callback.
    if (snapshot != null && !snapshot.isCurrent) {
      _changed();
      return;
    }
    setState(() => _leaving = true);
    if (widget.options != null) {
      Navigator.of(
        context,
      ).pop(widget.keyword?.trim().isNotEmpty == true ? snapshot : null);
    } else {
      context.pushReplacement(AppRouter.search);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyword = widget.keyword?.trim() ?? '';
    return FutureBuilder<SearchCandidates>(
      future: _candidates,
      builder: (context, snapshot) {
        final candidates = snapshot.connectionState == ConnectionState.done
            ? snapshot.data
            : null;
        final hasOriginal = widget.options != null && keyword.isNotEmpty;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (candidates == null)
              Text(snapshot.hasError ? '暂时无法读取搜索范围' : '正在核对搜索范围…')
            else ...[
              Text('本次写入中符合配置 ${_countMatchingWrites(candidates)}'),
              Text(
                '当前范围候选 ${candidates.count}${candidates.count == 0 ? '' : ' · 配置可搜，未验证'}',
              ),
              if (candidates.explanation.isNotEmpty)
                Text(candidates.explanation),
            ],
            if (!hasOriginal || (candidates?.count ?? 0) > 0)
              FilledButton(
                onPressed: _leaving ? null : () => _openSearch(candidates),
                child: Text(
                  hasOriginal ? '用 ${candidates!.count} 个源搜「$keyword」' : '进入搜书',
                ),
              ),
          ],
        );
      },
    );
  }
}
