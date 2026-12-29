import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/ui/components/app_status_panel.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/file/web_file_download_service.dart';
import 'package:legado_ios/utils/share_helper.dart';
import 'package:legado_ios/utils/trial_book_url.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:legado_ios/utils/book_reading_label.dart';
import 'package:legado_ios/utils/navigation_utils.dart';
import 'package:legado_ios/pages/book/changecover/change_cover_page.dart';
import 'package:legado_ios/pages/book/info/validated_shelf.dart';
import 'package:legado_ios/pages/book/info/widgets/web_file_download_picker.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_header.dart';
import 'package:legado_ios/pages/book/info/widgets/book_action_buttons.dart';
import 'package:legado_ios/pages/book/info/widgets/book_detail_actions.dart';
import 'package:legado_ios/pages/book/info/widgets/book_info_metadata.dart';
import 'package:legado_ios/pages/book/info/widgets/book_intro_card.dart';
import 'package:legado_ios/pages/book/info/widgets/book_source_info.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/widgets/common/app_color_tokens.dart';
import 'package:legado_ios/widgets/cover_image_view.dart';

/// 书籍详情页
class BookInfoPage extends StatefulWidget {
  final Book? book;
  final SearchBook? searchResult;
  final ReadBookProvider? reader;
  final bool startReading;

  const BookInfoPage({super.key, this.book, this.searchResult})
    : reader = null,
      startReading = false,
      assert(
        book != null || searchResult != null,
        'Either book or searchResult must be provided',
      );

  /// 从现有书籍创建
  const BookInfoPage.fromBook(
    Book this.book, {
    super.key,
    this.reader,
    this.startReading = false,
  }) : searchResult = null;

  /// 从搜索结果创建
  const BookInfoPage.fromSearchResult(
    SearchBook this.searchResult, {
    super.key,
    this.startReading = false,
  }) : book = null,
       reader = null;

  @override
  State<BookInfoPage> createState() => _BookInfoPageState();
}

class _BookInfoPageState extends State<BookInfoPage> {
  late final BookInfoProvider _provider;
  final _pageMessages = GlobalKey<ScaffoldMessengerState>();
  Future<void>? _initialDetails;
  bool _isDownloadingWebFile = false;
  bool _isSavingWebFile = false;
  bool _loadingReadIntent = false;
  bool _openingReader = false;
  bool _readerSourceChanged = false;
  bool _changingSource = false;
  CancelToken? _webFileDownloadCancelToken;

  @override
  void initState() {
    super.initState();

    // 初始化 Provider
    _provider = BookInfoProvider(
      bookRepository: context.read<BookRepository>(),
      bookSourceRepository: context.read<BookSourceRepository>(),
      bookSourceService: context.read<BookSourceService>(),
      chapterRepository: context.read<ChapterRepository>(),
    );

    _loadingReadIntent = widget.startReading;
    if (_loadingReadIntent) _provider.addListener(_onBookReadyForReadIntent);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (widget.book case final book?) {
        await _provider.loadBookInfo(book.bookUrl, snapshot: book);
      } else if (widget.searchResult case final result?) {
        final details = _provider.loadBookInfoFromSearchResult(result);
        _initialDetails = details;
        await details;
        _initialDetails = null;
      }
      if (mounted && _loadingReadIntent) _finishReadIntent();
    });
  }

  void _onBookReadyForReadIntent() {
    final book = _provider.book;
    if (_provider.isLoading || book == null) return;
    _finishReadIntent();
    if (ModalRoute.of(context)?.isCurrent == true &&
        !BookType.isWebFile(book.type, book.origin)) {
      _handleRead(context, book);
    }
  }

  void _finishReadIntent() {
    _provider.removeListener(_onBookReadyForReadIntent);
    setState(() => _loadingReadIntent = false);
  }

  @override
  void dispose() {
    _webFileDownloadCancelToken?.cancel('BookInfoPage disposed');

    _provider.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider<BookInfoProvider>.value(
      value: _provider,
      child: Consumer<BookInfoProvider>(
        builder: (context, provider, child) {
          return PopScope(
            onPopInvokedWithResult: (didPop, _) {
              if (didPop) {
                _pageMessages.currentState?.removeCurrentSnackBar();
                provider.cancelChapterValidation();
              }
            },
            child: ScaffoldMessenger(
              key: _pageMessages,
              child: Builder(
                builder: (context) => Scaffold(
                  backgroundColor: Theme.of(context).colorScheme.surface,
                  appBar: _buildAppBar(context, provider),
                  body: SafeArea(
                    top: false,
                    bottom: provider.book == null || provider.isLoading,
                    child: _buildBody(context, provider),
                  ),
                  bottomNavigationBar:
                      provider.book == null || provider.isLoading
                      ? null
                      : _buildReadDock(context, provider, provider.book!),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  /// 构建 AppBar
  PreferredSizeWidget _buildAppBar(
    BuildContext context,
    BookInfoProvider provider,
  ) {
    final theme = Theme.of(context);
    final foregroundColor = theme.colorScheme.onSurface;
    final book = provider.book;
    final canRemoveFromShelf =
        book != null &&
        provider.isInBookshelf &&
        !provider.isLoading &&
        !BookType.isWebFile(book.type, book.origin);

    return AppBar(
      backgroundColor: theme.colorScheme.surface,
      foregroundColor: foregroundColor,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shadowColor: Colors.transparent,
      scrolledUnderElevation: 0,
      shape: Border(
        bottom: BorderSide(color: theme.colorScheme.outlineVariant),
      ),
      titleTextStyle: theme.textTheme.titleMedium?.copyWith(
        color: foregroundColor,
        fontWeight: FontWeight.w600,
      ),
      title: const Text('书籍详情'),
      actions: [
        PopupMenuButton<String>(
          elevation: 0,
          color: theme.colorScheme.surfaceContainer,
          tooltip: '书籍操作',
          icon: const Icon(CupertinoIcons.ellipsis),
          onSelected: (value) => _handleMenuAction(context, provider, value),
          itemBuilder: (context) => [
            if (provider.book != null) ...[
              const PopupMenuItem(value: 'edit', child: Text('编辑书籍')),
              const PopupMenuItem(value: 'cover', child: Text('换封面')),
            ],
            const PopupMenuItem(value: 'refresh', child: Text('刷新')),
            const PopupMenuItem(value: 'share', child: Text('分享')),
            const PopupMenuItem(value: 'pending', child: Text('收藏待查')),
            if (canRemoveFromShelf)
              const PopupMenuItem(
                value: 'remove-from-shelf',
                child: Text('移除书架'),
              ),
            if (provider.isInBookshelf)
              PopupMenuItem(
                value: 'delete',
                child: Text(
                  '删除',
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ],
    );
  }

  /// 构建主体内容
  Widget _buildBody(BuildContext context, BookInfoProvider provider) {
    if (provider.isLoading) {
      return const Center(
        child: CircularProgressIndicator(semanticsLabel: '正在加载书籍详情'),
      );
    }

    if (provider.errorMessage != null && provider.book == null) {
      return AppStatusPanel(
        icon: CupertinoIcons.exclamationmark_circle,
        iconColor: Theme.of(context).colorScheme.error,
        title: '无法打开书籍详情',
        message: provider.errorMessage,
        children: [
          const SizedBox(height: 16),
          FilledButton.icon(
            onPressed: () {
              if (widget.book case final book?) {
                provider.loadBookInfo(book.bookUrl, snapshot: book);
              } else if (widget.searchResult != null) {
                provider.loadBookInfoFromSearchResult(widget.searchResult!);
              }
            },
            icon: const Icon(CupertinoIcons.arrow_clockwise),
            label: const Text('重试'),
          ),
        ],
      );
    }

    final book = provider.book;
    if (book == null) {
      return const AppStatusPanel(icon: CupertinoIcons.book, title: '书籍不存在');
    }

    final isFileBook = BookType.isWebFile(book.type, book.origin);
    final readingPosition = provider.isInBookshelf && !isFileBook
        ? book.readingPositionLabel()
        : null;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => _handleRefresh(provider),
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(0, 20, 0, 12),
            children: [
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        BookInfoHeader(
                          book: book,
                          onCoverTap:
                              (book.customCoverUrl ?? book.coverUrl)
                                      ?.trim()
                                      .isNotEmpty ==
                                  true
                              ? () => _handleCoverTap(context, book)
                              : null,
                          onCoverLongPress: () =>
                              _handleChangeCover(context, book),
                        ),
                        const SizedBox(height: 16),
                        BookDetailActions(
                          showShelf: !isFileBook,
                          isOnShelf: provider.isInBookshelf,
                          readingPosition: readingPosition,
                          compactReadingPosition: readingPosition == null
                              ? null
                              : book.readingPositionLabel(compact: true),
                          onAddToShelf: isFileBook || _openingReader
                              ? null
                              : () => _handleAddToBookshelf(provider),
                          onChangeSource: book.origin == 'local'
                              ? null
                              : () => _handleChangeSource(context, book),
                        ),
                        const SizedBox(height: 16),
                        BookIntroCard(intro: provider.displayIntro),
                        BookInfoMetadata(book: book),

                        // 书源信息卡片
                        BookSourceInfo(
                          book: book,
                          bookSource: provider.bookSource,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),

        // 章节验证加载覆盖层
        if (provider.isValidatingChapters)
          Container(
            color: Colors.black.withValues(alpha: 0.3),
            child: const Center(
              child: Card(
                elevation: 0,
                child: Padding(
                  padding: EdgeInsets.all(24.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CircularProgressIndicator(),
                      SizedBox(height: 16),
                      Text('正在获取章节列表...'),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildReadDock(
    BuildContext context,
    BookInfoProvider provider,
    Book book,
  ) {
    final colors = Theme.of(context).colorScheme;
    final isFile = BookType.isWebFile(book.type, book.origin);
    final hasProgress =
        provider.isInBookshelf && book.readingPositionLabel() != null;
    final isTrial = !provider.isInBookshelf && book.origin != 'local';
    final isAudio = BookType.isAudio(book.type);

    final label = isFile
        ? _isSavingWebFile
              ? '正在保存…'
              : _isDownloadingWebFile
              ? '取消下载'
              : '下载文件'
        : _loadingReadIntent || _openingReader
        ? '正在准备阅读…'
        : isAudio
        ? hasProgress
              ? '继续收听'
              : isTrial
              ? '试听'
              : '开始收听'
        : isTrial
        ? '试读'
        : null;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(top: BorderSide(color: colors.outlineVariant)),
      ),
      child: SafeArea(
        key: const ValueKey('book-info-read-dock'),
        top: false,
        minimum: const EdgeInsets.only(bottom: 10),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: BookActionButtons(
                onRead: _isSavingWebFile || _loadingReadIntent || _openingReader
                    ? null
                    : _isDownloadingWebFile
                    ? _cancelWebFileDownload
                    : () => _handleRead(context, book),
                hasReadProgress: hasProgress,
                primaryLabel: label,
                primaryIcon: isFile
                    ? _isSavingWebFile
                          ? CupertinoIcons.archivebox
                          : _isDownloadingWebFile
                          ? CupertinoIcons.xmark
                          : CupertinoIcons.arrow_down_to_line
                    : isAudio
                    ? CupertinoIcons.headphones
                    : null,
                showBookshelfAction: false,
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// 处理菜单操作
  void _handleMenuAction(
    BuildContext context,
    BookInfoProvider provider,
    String action,
  ) {
    switch (action) {
      case 'edit':
        _handleEdit(context, provider);
        break;
      case 'cover':
        if (provider.book case final book?) _handleChangeCover(context, book);
        break;
      case 'refresh':
        _handleRefresh(provider);
        break;
      case 'share':
        _handleShare(provider.book);
        break;
      case 'pending':
        _showPendingShelf(context, provider);
        break;
      case 'remove-from-shelf':
        _handleRemoveFromBookshelf(provider);
        break;
      case 'delete':
        _handleDelete(context, provider);
        break;
    }
  }

  Future<void> _showPendingShelf(
    BuildContext context,
    BookInfoProvider provider,
  ) async {
    await showPendingShelf(
      context,
      onVerified: (book) async {
        final detail = provider.book;
        if (mounted &&
            detail?.bookUrl == book.bookUrl &&
            detail?.origin == book.origin) {
          await provider.applyChangedBook(book);
        }
      },
    );
  }

  /// 处理刷新
  Future<void> _handleRefresh(BookInfoProvider provider) async {
    final success = await provider.refreshBookInfo();
    if (!mounted) return;
    final colorTokens = AppColorTokens.of(context);
    _pageMessages.currentState?.showSnackBar(
      SnackBar(
        content: Text(success ? '刷新成功' : provider.errorMessage ?? '刷新失败'),
        backgroundColor: success ? colorTokens.success : colorTokens.error,
      ),
    );
  }

  /// 处理编辑
  Future<void> _handleEdit(
    BuildContext context,
    BookInfoProvider provider,
  ) async {
    final book = provider.book;
    if (book == null) return;

    final result = await context.pushToBookInfoEdit(book);

    if (!mounted) return;
    if (result != null) {
      await provider.updateBook(result);
      if (!context.mounted) return;
      if (!mounted) return;
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: Text('保存成功'),
          backgroundColor: AppColorTokens.of(context).success,
        ),
      );
    }
  }

  /// 处理分享
  void _handleShare(Book? book) {
    if (book == null) return;

    final text =
        '《${book.name}》\n作者：${book.author}\n'
        '${book.origin != 'local' ? '书源：${book.originName}\n链接：${book.bookUrl}' : ''}';

    ShareHelper.shareText(text, context: context);
  }

  /// 处理删除
  Future<void> _handleDelete(
    BuildContext context,
    BookInfoProvider provider,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => const BookDeleteConfirmDialog(),
    );

    if (!mounted) return;
    if (confirmed == true) {
      final success = await provider.deleteBook(deleteCache: true);
      if (!context.mounted) return;
      if (!mounted) return;
      if (success) {
        context.popIfPossible(true); // 返回上一页
      } else {
        _pageMessages.currentState?.showSnackBar(
          SnackBar(
            content: Text(provider.errorMessage ?? '删除失败'),
            backgroundColor: AppColorTokens.of(context).error,
          ),
        );
      }
    }
  }

  void _cancelWebFileDownload() {
    final cancelToken = _webFileDownloadCancelToken;
    if (cancelToken == null || cancelToken.isCancelled) return;
    cancelToken.cancel('User cancelled WebFile download');
  }

  Future<void> _handleWebFileDownload(BuildContext context, Book book) async {
    if (_isDownloadingWebFile) return;

    final currentBook = _provider.book ?? book;
    final downloadUrls = currentBook.downloadUrls ?? const <String>[];
    if (downloadUrls.isEmpty) {
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: const Text('没有可用下载链接'),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );
      return;
    }

    final source = _provider.bookSource;
    if (source == null) {
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: const Text('未找到书源配置'),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );
      return;
    }

    final downloadUrl = await WebFileDownloadPicker.show(
      context,
      downloadUrls: downloadUrls,
      bookName: currentBook.name,
    );
    if (downloadUrl == null || !mounted || !context.mounted) return;

    final cancelToken = CancelToken();
    _webFileDownloadCancelToken = cancelToken;
    setState(() {
      _isDownloadingWebFile = true;
      _isSavingWebFile = false;
    });
    try {
      final downloadService = WebFileDownloadService(
        bookSourceService: context.read<BookSourceService>(),
      );
      final response = await downloadService.fetch(
        source: source,
        book: currentBook,
        url: downloadUrl,
        cancelToken: cancelToken,
      );
      if (!mounted || !context.mounted) return;
      if (cancelToken.isCancelled) {
        final cancelError = cancelToken.cancelError;
        if (cancelError != null) throw cancelError;
        throw const FormatException('下载已取消');
      }

      setState(() {
        _isDownloadingWebFile = false;
        _isSavingWebFile = true;
      });
      final file = await downloadService.saveToBooks(
        bytes: response.bytes,
        contentDisposition: response.contentDisposition,
        downloadUrl: downloadUrl,
        bookName: currentBook.name,
        cancelToken: cancelToken,
      );
      if (!mounted || !context.mounted) return;
      if (identical(_webFileDownloadCancelToken, cancelToken)) {
        _webFileDownloadCancelToken = null;
      }
      try {
        await ShareHelper.shareFile(
          file.path,
          subject: currentBook.name,
          context: context,
        );
      } catch (_) {
        if (!mounted || !context.mounted) return;
        _pageMessages.currentState?.showSnackBar(
          SnackBar(
            content: const Text('文件已保存，但系统分享面板无法打开'),
            backgroundColor: AppColorTokens.of(context).error,
          ),
        );
        return;
      }
      if (!mounted || !context.mounted) return;
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: Text('已下载 ${file.uri.pathSegments.last}，可在分享菜单导出'),
          backgroundColor: AppColorTokens.of(context).success,
        ),
      );
    } on NeedsLoginException catch (error) {
      if (!mounted || !context.mounted) return;
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: Text(error.userFriendlyMessage),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );
    } catch (_) {
      if (!mounted || !context.mounted) return;
      _pageMessages.currentState?.showSnackBar(
        SnackBar(
          content: Text(cancelToken.isCancelled ? '下载已取消' : '下载失败，请检查网络或书源配置'),
          backgroundColor: AppColorTokens.of(context).error,
        ),
      );
    } finally {
      if (identical(_webFileDownloadCancelToken, cancelToken)) {
        _webFileDownloadCancelToken = null;
      }
      if (mounted) {
        setState(() {
          _isDownloadingWebFile = false;
          _isSavingWebFile = false;
        });
      }
    }
  }

  /// 处理阅读
  Future<void> _handleRead(BuildContext context, Book book) async {
    if (_changingSource) return;
    if (BookType.isWebFile(book.type, book.origin)) {
      await _handleWebFileDownload(context, book);
      return;
    }

    if (_openingReader || _provider.isValidatingChapters) return;
    // The reader below this route already owns the confirmed chapter.
    if (_readerSourceChanged) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _openingReader = true);
    try {
      await _openReader(context, book);
    } finally {
      if (mounted) setState(() => _openingReader = false);
    }
  }

  Future<void> _openReader(BuildContext context, Book book) async {
    final result = await _provider.validateChaptersAvailable(
      beforeRemote: _initialDetails,
    );

    if (!mounted ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }

    final validatedBook = result.validatedBook;
    if (validatedBook == null) {
      // 验证失败，显示错误提示（先清除旧的 SnackBar）
      final source = _provider.bookSource;
      final loginSource =
          source != null &&
              _provider.needsLoginException?.bookSourceUrl ==
                  source.bookSourceUrl &&
              SourceCredentialStore.canLogin(source)
          ? source
          : null;
      _pageMessages.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(result.errorMessage ?? '无法获取章节列表'),
            backgroundColor: AppColorTokens.of(context).error,
            duration: const Duration(seconds: 3),
            action: SnackBarAction(
              label: loginSource != null ? '登录书源' : '换源',
              textColor: Colors.white,
              onPressed: loginSource != null
                  ? () async {
                      final action = await LoginButtonWidget.manage(
                        context,
                        loginSource,
                      );
                      if (action == SourceLoginActionResult.saved &&
                          context.mounted) {
                        await _handleRead(context, book);
                      }
                    }
                  : () => _handleChangeSource(context, book),
            ),
          ),
        );
      return;
    }

    final ready = await _provider.prepareBookForRead(validatedBook);
    if (!mounted ||
        !context.mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    if (ready == null) {
      _pageMessages.currentState
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(_provider.errorMessage ?? '读取书籍失败，无法进入阅读'),
            backgroundColor: AppColorTokens.of(context).error,
            duration: const Duration(seconds: 3),
          ),
        );
      return;
    }

    context.goToMediaReader(
      ready,
      onSourceChanged: ready.isLocalBook || BookType.isAudio(ready.type)
          ? null
          : _onReaderSourceChanged,
    );
  }

  void _onReaderSourceChanged(Book book) {
    if (!mounted) return;
    final detail = _provider.book;
    if (detail != null &&
        !_provider.isInBookshelf &&
        detail.origin == book.origin &&
        detail.bookUrl == TrialBookUrl.sourceUrl(book.bookUrl)) {
      // Keep progress in this detail route, without creating a shelf entry.
      unawaited(
        _provider.updateBook(
          detail.copyWith(
            durChapterIndex: book.durChapterIndex,
            durChapterTitle: book.durChapterTitle,
            durChapterPos: book.durChapterPos,
            durChapterTime: book.durChapterTime,
          ),
        ),
      );
      return;
    }
    unawaited(_provider.applyChangedBook(book));
  }

  Future<void> _handleAddToBookshelf(BookInfoProvider provider) async {
    if (_openingReader ||
        provider.isValidatingChapters ||
        provider.isInBookshelf) {
      return;
    }
    await addDetailBookToShelf(
      context,
      provider,
      searchBook: widget.searchResult,
    );
  }

  Future<void> _handleRemoveFromBookshelf(BookInfoProvider provider) async {
    if (_openingReader ||
        provider.isValidatingChapters ||
        !provider.isInBookshelf) {
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => BookDeleteConfirmDialog(
        title: '移除书架',
        message: '确定要从书架移除《${provider.book?.name ?? ''}》吗？',
        actionLabel: '移除',
      ),
    );
    if (!mounted || confirmed != true || !provider.isInBookshelf) return;

    final success = await provider.toggleBookshelf();
    if (!mounted) return;
    if (success) context.read<BookshelfProvider>().loadBooks();
    _pageMessages.currentState?.showSnackBar(
      SnackBar(
        content: Text(success ? '已移出书架' : provider.errorMessage ?? '操作失败'),
        backgroundColor: success
            ? AppColorTokens.of(context).success
            : AppColorTokens.of(context).error,
      ),
    );
  }

  /// 处理更换书源
  Future<void> _handleChangeSource(BuildContext context, Book book) async {
    if (_changingSource) return;
    _changingSource = true;
    try {
      final newBook = await context.pushToChangeSource(
        book,
        reader: widget.reader,
      );
      if (newBook == null || !mounted || !context.mounted) {
        return;
      }

      _readerSourceChanged = widget.reader != null;
      await _provider.applyChangedBook(newBook);
      if (!mounted || !context.mounted) return;

      // 若书籍在书架中，书架页使用内存列表，需要手动刷新
      if (_provider.isInBookshelf) {
        context.read<BookshelfProvider>().loadBooks();
      }

      if (context.mounted) {
        _pageMessages.currentState?.showSnackBar(
          SnackBar(
            content: Text('书源已更换'),
            backgroundColor: AppColorTokens.of(context).success,
          ),
        );
      }
    } finally {
      _changingSource = false;
    }
  }

  /// 处理更换封面
  Future<void> _handleChangeCover(BuildContext context, Book book) async {
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ChangeCoverPage(book: book)),
    );

    if (!mounted || !context.mounted || changed != true) return;

    final currentBook = _provider.book;
    if (currentBook != null) {
      await _provider.loadBookInfo(currentBook.bookUrl);
    }

    if (!mounted || !context.mounted) return;
    _pageMessages.currentState?.showSnackBar(
      SnackBar(
        content: const Text('封面更新成功'),
        backgroundColor: AppColorTokens.of(context).success,
      ),
    );
  }

  /// 处理封面点击（全屏预览）
  void _handleCoverTap(BuildContext context, Book book) {
    final coverUrl = book.customCoverUrl ?? book.coverUrl;
    if (coverUrl == null || coverUrl.isEmpty) return;

    showDialog(
      context: context,
      builder: (context) => Dialog(
        backgroundColor: Colors.transparent,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Material(
                color: Theme.of(context).colorScheme.surface,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: '关闭封面预览',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ),
            ),
            Flexible(
              child: GestureDetector(
                onTap: () => Navigator.pop(context),
                child: InteractiveViewer(
                  child: CoverImageView(
                    coverUrl: coverUrl,
                    bookName: book.name,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.contain,
                    backgroundColor: Colors.transparent,
                    decodeToConstraints: true,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class BookDeleteConfirmDialog extends StatelessWidget {
  const BookDeleteConfirmDialog({
    super.key,
    this.title = '确认删除',
    this.message = '确定要删除这本书吗？',
    this.actionLabel = '删除',
  });

  final String title;
  final String message;
  final String actionLabel;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          style: FilledButton.styleFrom(
            backgroundColor: AppColorTokens.of(context).error,
          ),
          child: Text(actionLabel),
        ),
      ],
    );
  }
}
