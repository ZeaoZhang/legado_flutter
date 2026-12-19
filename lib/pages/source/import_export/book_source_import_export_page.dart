import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/search_options.dart';
import 'package:legado_ios/pages/qrcode/qrcode_scanner_page.dart';
import 'package:legado_ios/pages/source/import_export/widgets/export_tab.dart';
import 'package:legado_ios/pages/source/import_export/widgets/import_tab.dart';
import 'package:legado_ios/providers/book_source_import_export_provider.dart';
import 'package:legado_ios/providers/book_source_provider.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:provider/provider.dart';

/// 书源导入导出页面
class BookSourceImportExportPage extends StatefulWidget {
  final String? initialTab;

  final BookSearchOptions? searchOptions;
  final String? searchKeyword;

  const BookSourceImportExportPage({
    super.key,
    this.initialTab,
    this.searchOptions,
    this.searchKeyword,
  });

  @override
  State<BookSourceImportExportPage> createState() =>
      _BookSourceImportExportPageState();
}

class _BookSourceImportExportPageState
    extends State<BookSourceImportExportPage> {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );
  static const String _e2eSourceFile = String.fromEnvironment(
    'LEGADO_E2E_BOOK_SOURCE_FILE',
  );
  static const String _e2eSourceJsonBase64 = String.fromEnvironment(
    'LEGADO_E2E_BOOK_SOURCE_JSON_BASE64',
  );

  int _selectedSegment = 0;
  int? _previewRequest;
  bool _e2eImportScheduled = false;
  final ScrollController _scrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    if (widget.initialTab == 'export') {
      _selectedSegment = 1;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      context.read<BookSourceImportExportProvider>().initialize();

      final sourceProvider = context.read<BookSourceProvider>();
      if (!sourceProvider.isLoading && sourceProvider.sources.isEmpty) {
        sourceProvider.loadSources();
      }

      _maybeStartE2eImport();
    });
  }

  Future<void> _maybeStartE2eImport() async {
    if (_e2eImportScheduled ||
        !_isE2eMode ||
        (_e2eSourceFile.isEmpty && _e2eSourceJsonBase64.isEmpty)) {
      return;
    }
    final provider = context.read<BookSourceImportExportProvider>();
    if (provider.isLoading) {
      Future<void>.delayed(const Duration(milliseconds: 250), () {
        if (mounted) {
          _maybeStartE2eImport();
        }
      });
      return;
    }

    _e2eImportScheduled = true;
    _selectedSegment = 0;
    if (mounted) {
      setState(() {});
    }

    try {
      final int? request;
      if (_e2eSourceJsonBase64.isNotEmpty) {
        final jsonText = utf8.decode(base64Decode(_e2eSourceJsonBase64));
        request = await provider.previewFromText(jsonText);
      } else {
        request = await provider.previewFromFile(_e2eSourceFile);
      }
      if (!mounted ||
          request == null ||
          !provider.isCurrentPreviewRequest(request) ||
          !provider.hasPreview) {
        return;
      }
      provider.preparePreviewForReview(request);
      _showReview(request);
    } catch (_) {
      // Let the page surface the failure via provider/snackbar state.
    }
  }

  void _showReview(int request) {
    _scrollController.jumpTo(0);
    setState(() => _previewRequest = request);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AppColorTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.listBackground,
      body: CustomScrollView(
        controller: _scrollController,
        slivers: [
          CupertinoSliverNavigationBar(
            largeTitle: const Text('导入/导出'),
            backgroundColor: tokens.listBackground,
            border: null,
            leading: CupertinoButton(
              key: const ValueKey('book-source-import-export-back'),
              padding: EdgeInsets.zero,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(AppRouter.sourceList);
                }
              },
              child: const Icon(CupertinoIcons.back, semanticLabel: '返回'),
            ),
            trailing: CupertinoButton(
              key: const ValueKey('book-source-import-export-help'),
              padding: EdgeInsets.zero,
              onPressed: () => _showHelp(context),
              child: const Icon(CupertinoIcons.question_circle, semanticLabel: '使用帮助'),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
              child: _buildSegmentControl(context),
            ),
          ),
          if (_selectedSegment == 0)
            SliverToBoxAdapter(
              child: ImportTab(
                previewRequest: _previewRequest,
                onReview: _showReview,
                searchOptions: widget.searchOptions,
                searchKeyword: widget.searchKeyword,
              ),
            )
          else
            const ExportTab(),
        ],
      ),
    );
  }

  Widget _buildSegmentControl(BuildContext context) {
    final tokens = AppColorTokens.of(context);
    final colors = Theme.of(context).colorScheme;

    return CupertinoSlidingSegmentedControl<int>(
      backgroundColor: tokens.secondaryBackground,
      thumbColor: colors.primary,
      key: const ValueKey('book-source-import-export-segment'),
      groupValue: _selectedSegment,
      onValueChanged: (value) {
        if (value != null && value != _selectedSegment) {
          _scrollController.jumpTo(0);
          setState(() => _selectedSegment = value);
        }
      },
      children: {
        for (final (index, label) in [(0, '导入'), (1, '导出')])
          index: Padding(
            padding: const EdgeInsets.all(10),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 24),
              child: Text(
              label,
              style: TextStyle(
                color: _selectedSegment == index
                    ? colors.onPrimary
                    : colors.onSurface,
                fontWeight: _selectedSegment == index
                    ? FontWeight.w600
                    : FontWeight.normal,
              ),
              ),
            ),
          ),
      },
    );
  }

  void _showHelp(BuildContext context) {
    showCupertinoDialog(
      context: context,
      builder: (context) => CupertinoAlertDialog(
        title: const Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(CupertinoIcons.question_circle, size: 20),
            SizedBox(width: 8),
            Text('使用帮助'),
          ],
        ),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                '导入书源',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              Text(
                '从可信渠道获取规则。规则不附带图书，请只使用有权访问的网站。\n\n'
                '• 粘贴 HTTP(S) 规则链接、单条 JSON 对象或 JSON 数组\n'
                '• 选择本地 JSON 或 TXT 文件'
                '${QRCodeScannerPage.supportsCamera ? '\n• 扫描书源二维码，拒绝相机权限后可返回粘贴' : ''}',
                textAlign: TextAlign.left,
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              const Text(
                '导出书源',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              const Text(
                '• 选择要导出的书源\n'
                '• 选择导出格式 (JSON/TXT)\n'
                '• 导出到文件、分享或生成二维码',
                textAlign: TextAlign.left,
                style: TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              const Text(
                '书源格式教程',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
              ),
              const SizedBox(height: 6),
              const Text(
                '书源 JSON 用 bookSourceName 命名，用 bookSourceUrl 标识站点。多条规则用 [ ] 包起来，以逗号分隔。'
                '\n分享链接也支持 legado://import/bookSource?src=URL。'
                '\n批量或需要检查的规则会在导入前显示预览。已导入的规则可在书源管理按名称、域名或分组查找。',
                textAlign: TextAlign.left,
                style: TextStyle(fontSize: 13),
              ),
            ],
          ),
        ),
        actions: [
          CupertinoDialogAction(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('知道了'),
          ),
        ],
      ),
    );
  }
}
