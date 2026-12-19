import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:provider/provider.dart';
import 'package:flutter_slidable/flutter_slidable.dart';
import 'package:legado_ios/services/file/file_import_service.dart'
    show ImportFileInfo;
import 'package:legado_ios/providers/book_import_provider.dart'
    show BookImportProvider, ImportResult, ImportStatus;
import 'package:legado_ios/services/file/file_import_service.dart'
    as file_import_service;
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/services/file/epub_parser.dart';
import 'package:legado_ios/services/file/pdf_parser.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/utils/navigation_utils.dart';
import 'package:legado_ios/utils/responsive/responsive_utils.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';

class BookImportScreen extends StatefulWidget {
  const BookImportScreen({super.key, this.provider});

  @visibleForTesting
  final BookImportProvider? provider;

  @override
  State<BookImportScreen> createState() => _BookImportScreenState();
}

class _BookImportScreenState extends State<BookImportScreen> {
  @override
  Widget build(BuildContext context) {
    final BookImportProvider? injectedProvider = widget.provider;
    if (injectedProvider != null) {
      return ChangeNotifierProvider<BookImportProvider>.value(
        value: injectedProvider,
        child: _buildScaffold(),
      );
    }

    final databaseService = Provider.of<DatabaseService>(
      context,
      listen: false,
    );

    return ChangeNotifierProvider(
      create: (_) => BookImportProvider(
        importService: file_import_service.ImportService(),
        txtParser: TxtParser(),
        epubParser: EpubParser(),
        pdfParser: PdfParser(),
        bookRepository: BookRepository(databaseService: databaseService),
        chapterRepository: ChapterRepository(databaseService: databaseService),
      ),
      child: _buildScaffold(),
    );
  }

  static void _finish(BuildContext context, [Book? book]) {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    if (!context.popIfPossible<Book>(book) && book == null) {
      GoRouter.maybeOf(context)?.go(AppRouter.bookshelf);
    }
  }

  Widget _buildScaffold() {
    return Builder(
      builder: (context) {
        final AppColorTokens tokens = AppColorTokens.of(context);
        return Consumer<BookImportProvider>(
          builder: (context, provider, _) {
            final bool busy = provider.isImporting || provider.isSelectingFiles;
            return PopScope<Book>(
              canPop: !busy,
              child: Scaffold(
                backgroundColor: tokens.listBackground,
                appBar: AppBar(
                  backgroundColor: tokens.secondaryBackground,
                  surfaceTintColor: Colors.transparent,
                  title: const Text('导入书籍'),
                  leading: IconButton(
                    tooltip: '返回',
                    icon: const Icon(Icons.arrow_back_rounded),
                    onPressed: busy ? null : () => _finish(context),
                  ),
                ),
                body: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: _BookImportBody(),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _BookImportBody extends StatefulWidget {
  const _BookImportBody();

  @override
  State<_BookImportBody> createState() => _BookImportBodyState();
}

class _BookImportBodyState extends State<_BookImportBody> {
  String? _scheduledError;

  @override
  Widget build(BuildContext context) {
    return Consumer<BookImportProvider>(
      builder: (context, provider, child) {
        final AppColorTokens tokens = AppColorTokens.of(context);
        final String? error = provider.error;
        if (error != null && error != _scheduledError) {
          _scheduledError = error;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!context.mounted) return;
            final scheme = Theme.of(context).colorScheme;
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(error, style: TextStyle(color: scheme.onError)),
                backgroundColor: scheme.error,
                action: SnackBarAction(
                  label: '确定',
                  textColor: scheme.onError,
                  onPressed: provider.clearError,
                ),
              ),
            );
            provider.clearError();
            _scheduledError = null;
          });
        }

        if (!provider.hasSelectedFiles) {
          return _buildEmptyState(provider, tokens);
        }
        return _buildSelectedState(context, provider, tokens);
      },
    );
  }

  Widget _buildEmptyState(BookImportProvider provider, AppColorTokens tokens) {
    final bool disabled = provider.isImporting || provider.isSelectingFiles;
    final ThemeData theme = Theme.of(context);
    return SingleChildScrollView(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.library_books_outlined,
              size: 64,
              color: tokens.subtitleText,
            ),
            const SizedBox(height: 16),
            Text(
              '选择本地书籍',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
                color: theme.colorScheme.onSurface,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              '支持 TXT、EPUB 和 PDF，可一次选择多本',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: tokens.subtitleText,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            IOSFilledButton(
              key: const ValueKey('select-book-files'),
              label: '选择文件',
              onPressed: disabled ? null : provider.selectLocalFiles,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedState(
    BuildContext context,
    BookImportProvider provider,
    AppColorTokens tokens,
  ) {
    final bool disabled = provider.isImporting || provider.isSelectingFiles;

    return Column(
      children: [
        Expanded(
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: tokens.cardBackground,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: tokens.separator.withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              constraints: const BoxConstraints(
                                minWidth: 48,
                                minHeight: 48,
                              ),
                              decoration: BoxDecoration(
                                color: tokens.primary.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(15),
                              ),
                              child: Icon(
                                Icons.auto_stories_rounded,
                                color: tokens.primary,
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '已选择 ${provider.selectedFiles.length} 本',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(fontWeight: FontWeight.w700),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    '确认无误后可导入到书架',
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(
                                          color: tokens.subtitleText,
                                          height: 1.4,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            OutlinedButton.icon(
                              onPressed: disabled
                                  ? null
                                  : provider.selectLocalFiles,
                              icon: const Icon(Icons.add_rounded, size: 18),
                              label: const Text('继续添加'),
                            ),
                            TextButton(
                              onPressed: disabled
                                  ? null
                                  : provider.clearSelectedFiles,
                              child: const Text('清空'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                sliver: SliverList.builder(
                  itemCount: provider.selectedFiles.length,
                  itemBuilder: (context, index) => _buildFileRow(
                    context,
                    provider,
                    provider.selectedFiles[index],
                    index,
                    tokens,
                    disabled,
                  ),
                ),
              ),
            ],
          ),
        ),
        _buildBottomBar(context, provider, tokens),
      ],
    );
  }

  Widget _buildFileRow(
    BuildContext context,
    BookImportProvider provider,
    ImportFileInfo fileInfo,
    int index,
    AppColorTokens tokens,
    bool disabled,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final ImportResult? result = provider.resultFor(fileInfo);
    String? statusText;
    IconData? statusIcon;
    Color? statusColor;
    String? errorText;

    if (result != null) {
      switch (result.status) {
        case ImportStatus.processing:
          statusText = '导入中…';
          statusIcon = Icons.hourglass_empty;
          statusColor = tokens.warning;
          break;
        case ImportStatus.success:
          statusText = '导入成功';
          statusIcon = Icons.check_circle;
          statusColor = tokens.success;
          break;
        case ImportStatus.failed:
          statusText = '导入失败';
          statusIcon = Icons.error;
          statusColor = scheme.onSurface;
          errorText = result.error;
          break;
      }
    }

    final bool canDelete = !disabled && result?.status != ImportStatus.success;

    return Slidable(
      key: ValueKey(fileInfo.file.absolute.path),
      endActionPane: canDelete
          ? ActionPane(
              motion: const ScrollMotion(),
              children: [
                SlidableAction(
                  onPressed: (_) => provider.removeSelectedFile(index),
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                  icon: Icons.delete_rounded,
                  label: '删除 ${fileInfo.name}',
                ),
              ],
            )
          : null,
      child: Card(
        color: tokens.cardBackground,
        surfaceTintColor: Colors.transparent,
        margin: const EdgeInsets.symmetric(horizontal: 4, vertical: 5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: tokens.separator.withValues(alpha: 0.3)),
        ),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 8,
          ),
          leading: Container(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            decoration: BoxDecoration(
              color: _fileColor(tokens, fileInfo).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Icon(
              _fileIcon(fileInfo),
              color: _fileColor(tokens, fileInfo),
            ),
          ),
          title: Text(fileInfo.name),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${fileInfo.extension.replaceFirst('.', '').toUpperCase()}  ${fileInfo.sizeString}',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
              if (statusText != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    Icon(statusIcon, size: 14, color: statusColor),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Semantics(
                        liveRegion: true,
                        child: Text(
                          statusText,
                          style: TextStyle(
                            color: scheme.onSurface,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
              if (errorText != null)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: MergeSemantics(
                    child: Semantics(
                      label: '查看 ${fileInfo.name} 错误详情',
                      button: true,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 48),
                        child: InkWell(
                          onTap: () => _showErrorDetail(
                            context,
                            fileInfo.name,
                            errorText!,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Flexible(
                                child: Text(
                                  errorText,
                                  style: TextStyle(
                                    color: scheme.onSurface,
                                    fontSize: 11,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Icon(
                                Icons.info_outline,
                                size: 12,
                                color: scheme.onSurface,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          trailing: PopupMenuButton<String>(
            tooltip: '文件操作 ${fileInfo.name}',
            onSelected: (value) {
              if (value == 'preview') {
                _showPreviewDialog(context, provider, fileInfo);
              } else if (value == 'reconnect') {
                _chooseLegacyBook(provider, fileInfo);
              } else if (value == 'delete') {
                provider.removeSelectedFile(index);
              }
            },
            itemBuilder: (context) => [
              if (canDelete)
                const PopupMenuItem(
                  value: 'reconnect',
                  child: Text('重新关联缺失书籍'),
                ),
              PopupMenuItem(
                value: 'preview',
                padding: EdgeInsets.zero,
                child: Semantics(
                  label: '预览 ${fileInfo.name}',
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: 48),
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          Icon(Icons.preview),
                          SizedBox(width: 8),
                          Text('预览'),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (canDelete)
                PopupMenuItem(
                  value: 'delete',
                  padding: EdgeInsets.zero,
                  child: Semantics(
                    label: '删除 ${fileInfo.name}',
                    child: ConstrainedBox(
                      constraints: BoxConstraints(minHeight: 48),
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: 12),
                        child: Row(
                          children: [
                            Icon(Icons.delete_rounded),
                            SizedBox(width: 8),
                            Text('删除'),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    BuildContext context,
    BookImportProvider provider,
    AppColorTokens tokens,
  ) {
    final bool disabled = provider.isImporting || provider.isSelectingFiles;

    if (provider.isImporting) {
      final int completed = provider.completedImportCount;
      final int total = provider.importResults.length;
      return SafeArea(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: tokens.secondaryBackground,
            border: Border(
              top: BorderSide(color: tokens.separator.withValues(alpha: 0.3)),
            ),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: 48),
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      completed == total ? '正在重新关联' : '正在导入 $completed/$total',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    int pendingCount = 0;
    int failedCount = 0;
    for (final ImportFileInfo fileInfo in provider.selectedFiles) {
      final ImportResult? result = provider.resultFor(fileInfo);
      if (result == null || result.status == ImportStatus.processing) {
        pendingCount++;
      } else if (result.status == ImportStatus.failed) {
        failedCount++;
      }
    }

    final bool onlyFailures = pendingCount == 0 && failedCount > 0;
    final int needImportCount = pendingCount + failedCount;

    final books = provider.getImportedBooks();
    if (needImportCount == 0 && books.isEmpty) {
      return const SizedBox.shrink();
    }

    return SafeArea(
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: tokens.secondaryBackground,
          border: Border(
            top: BorderSide(color: tokens.separator.withValues(alpha: 0.3)),
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (books.isNotEmpty) Text('成功导入 ${books.length} 本书籍'),
            if (books.isNotEmpty)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  if (books.length == 1 &&
                      needImportCount == 0 &&
                      Navigator.of(context).canPop())
                    FilledButton(
                      onPressed: disabled
                          ? null
                          : () => _BookImportScreenState._finish(
                              context,
                              books.single,
                            ),
                      child: const Text('立即阅读'),
                    ),
                  if (books.length > 1 || needImportCount > 0)
                    TextButton(
                      onPressed: disabled
                          ? null
                          : () => _showImportedBooks(books),
                      child: const Text('查看已导入'),
                    ),
                  if (Navigator.of(context).canPop() ||
                      GoRouter.maybeOf(context) != null)
                    TextButton(
                      onPressed: disabled
                          ? null
                          : () => _BookImportScreenState._finish(context),
                      child: const Text('返回书架'),
                    ),
                ],
              ),
            if (needImportCount > 0)
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: FilledButton.icon(
                  key: ValueKey(
                    onlyFailures ? 'retry-book-import' : 'start-book-import',
                  ),
                  onPressed: disabled
                      ? null
                      : provider.importPendingAndFailedFiles,
                  icon: Icon(
                    onlyFailures ? Icons.refresh : Icons.download_done_rounded,
                    size: 20,
                  ),
                  label: Text(
                    onlyFailures
                        ? '重试失败的 $failedCount 本'
                        : '导入 $needImportCount 本到书架',
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _chooseLegacyBook(
    BookImportProvider provider,
    ImportFileInfo fileInfo,
  ) async {
    final candidates = await provider.legacyReconnectCandidates(fileInfo);
    if (!mounted) return;
    if (candidates.isEmpty) {
      if (provider.error == null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('没有同格式且缺失原文件的未校验书籍')));
      }
      return;
    }
    final chosen = await showDialog<Book>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: const Text('选择要重新关联的旧书'),
        children: [
          for (final book in candidates)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(dialogContext, book),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(book.name),
                subtitle: Text('${book.author}\n${book.bookUrl}'),
              ),
            ),
        ],
      ),
    );
    if (!mounted || chosen == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        scrollable: true,
        title: const Text('确认重新关联'),
        content: Text(
          '将「${fileInfo.name}」关联到《${chosen.name}》。旧书没有文件校验记录，'
          '请确认选择的是同一版本，否则原阅读位置和书签可能无法对应。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('确认关联'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) {
      await provider.reconnectLegacyFile(fileInfo, chosen);
    }
  }

  void _showImportedBooks(List<Book> books) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('已导入书籍'),
        scrollable: true,
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [for (final book in books) Text(book.name)],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  void _showErrorDetail(BuildContext context, String filename, String error) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('$filename 错误详情'),
        content: SingleChildScrollView(
          child: SelectableText(error, style: const TextStyle(fontSize: 13)),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('关闭'),
          ),
        ],
      ),
    );
  }

  IconData _fileIcon(ImportFileInfo fileInfo) {
    if (fileInfo.isTxt) return Icons.text_snippet_rounded;
    if (fileInfo.isPdf) return Icons.picture_as_pdf_rounded;
    return Icons.menu_book_rounded;
  }

  Color _fileColor(AppColorTokens tokens, ImportFileInfo fileInfo) {
    if (fileInfo.isTxt) return tokens.primary;
    if (fileInfo.isPdf) return tokens.error;
    return tokens.success;
  }

  void _showPreviewDialog(
    BuildContext context,
    BookImportProvider provider,
    ImportFileInfo fileInfo,
  ) {
    showDialog(
      context: context,
      builder: (context) =>
          PreviewDialog(provider: provider, fileInfo: fileInfo),
    );
  }
}

class PreviewDialog extends StatefulWidget {
  final BookImportProvider provider;
  final ImportFileInfo fileInfo;

  const PreviewDialog({
    super.key,
    required this.provider,
    required this.fileInfo,
  });

  @override
  State<PreviewDialog> createState() => _PreviewDialogState();
}

class _PreviewDialogState extends State<PreviewDialog> {
  String? _previewContent;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadPreview();
  }

  Future<void> _loadPreview() async {
    try {
      final content = await widget.provider.previewFileContent(widget.fileInfo);
      if (!mounted) return;
      setState(() {
        _previewContent = content;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _previewContent = '无法预览此文件，请确认文件可访问后重试';
        _isLoading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final dialogHeight = ResponsiveUtils.resolvePanelHeight(
      context,
      factor: 0.62,
      minHeight: 280,
      maxHeight: 520,
    );

    return AlertDialog(
      title: Text('预览 - ${widget.fileInfo.name}'),
      content: SizedBox(
        width: double.maxFinite,
        height: dialogHeight,
        child: _isLoading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Text(
                  _previewContent ?? '',
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
          },
          child: const Text('关闭'),
        ),
      ],
    );
  }
}
