import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/search_book_result.dart';
import 'package:legado_ios/pages/book/changesource/widgets/chapter_alignment_dialog.dart';
import 'package:legado_ios/pages/book/changesource/widgets/source_comparison_card.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/utils/book_reading_label.dart';
import 'package:legado_ios/utils/source_login_flow_helper.dart';

class ChangeSourcePanel extends StatefulWidget {
  const ChangeSourcePanel({
    super.key,
    required this.book,
    this.compact = false,
    this.hideCurrentSourceResult = false,
    this.autofocusSearch = false,
    this.onSourceChanged,
    this.onSourceChangeStarted,
    this.onPrepareReader,
    this.beforeSourceChange,
    this.reverseToc,
    this.onSourceChangeAborted,
  });

  /// All reader entry points must publish the same body that passed layout
  /// before the transaction, even when writing it to the cache failed.
  ChangeSourcePanel.forReader({
    Key? key,
    required Book book,
    required ReadBookProvider reader,
    required Future<void> Function(Book) onSourceChanged,
    ValueChanged<Future<Book?>>? onSourceChangeStarted,
    bool compact = false,
  }) : this(
         key: key,
         book: book,
         compact: compact,
         hideCurrentSourceResult: true,
         reverseToc: reader.readConfig.reverseToc,
         beforeSourceChange: () async {
           await reader.beforeSourceChange();
           return reader.currentBook;
         },
         onSourceChangeStarted: onSourceChangeStarted,
         onPrepareReader: reader.prepareSource,
         onSourceChangeAborted: reader.cancelSourceChange,
         onSourceChanged: (replacement) async {
           await reader.activatePreparedSource(replacement);
           await onSourceChanged(replacement);
         },
       );

  final Book book;
  final bool compact;
  final bool hideCurrentSourceResult;
  final bool autofocusSearch;

  /// Publishes the new book after its book and TOC transaction commits.
  final Future<void> Function(Book newBook)? onSourceChanged;

  /// Lets route callers await a commit even after the page has been popped.
  final ValueChanged<Future<Book?>>? onSourceChangeStarted;

  /// Prepares the reader with the target TOC in reading order and raw body.
  final Future<void> Function(Book, List<BookChapter>, String)? onPrepareReader;
  final Future<Book?> Function()? beforeSourceChange;
  final bool? reverseToc;
  final FutureOr<void> Function()? onSourceChangeAborted;

  @override
  State<ChangeSourcePanel> createState() => _ChangeSourcePanelState();
}

class _ChangeSourcePanelState extends State<ChangeSourcePanel> {
  static const bool _isE2eMode = bool.fromEnvironment(
    'LEGADO_E2E_MODE',
    defaultValue: false,
  );

  ChangeSourceProvider? _provider;
  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  String _searchQuery = '';
  Timer? _queryDebounce;
  bool _loadedForScroll = false;
  String? _lastChangeAttemptSource;
  String? _lastChangeOutcome;
  bool _changePending = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final provider = context.read<ChangeSourceProvider>();
      _provider = provider;
      final restored = await provider.initWithBook(widget.book);
      if (!mounted) return;
      if (!restored) {
        await provider.searchBook();
      }
    });
  }

  @override
  void dispose() {
    _queryDebounce?.cancel();
    _provider?.stopSearch();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  bool _matchesCurrentSource(Book currentBook, SearchBookResult result) {
    if (result.origin != currentBook.origin) {
      return false;
    }

    final resultUrl = result.bookUrl.trim();
    final currentUrl = currentBook.bookUrl.trim();
    if (resultUrl.isNotEmpty &&
        currentUrl.isNotEmpty &&
        resultUrl == currentUrl) {
      return true;
    }

    return result.name.trim() == currentBook.name.trim() &&
        result.author.trim() == currentBook.author.trim();
  }

  List<SearchBookResult> _visibleResults(
    ChangeSourceProvider provider,
    Book currentBook,
  ) {
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    return provider.searchResults.where((result) {
      if ((widget.hideCurrentSourceResult || provider.hideSameSource) &&
          _matchesCurrentSource(currentBook, result)) {
        return false;
      }
      if (provider.onlyShowValid &&
          !(result.tocLoaded || result.chapterCount > 0)) {
        return false;
      }
      return normalizedQuery.isEmpty ||
          result.originName.toLowerCase().contains(normalizedQuery) ||
          result.origin.toLowerCase().contains(normalizedQuery) ||
          result.name.toLowerCase().contains(normalizedQuery) ||
          result.author.toLowerCase().contains(normalizedQuery) ||
          result.intro?.toLowerCase().contains(normalizedQuery) == true ||
          result.latestChapterTitle?.toLowerCase().contains(normalizedQuery) ==
              true;
    }).toList();
  }

  Future<void> _refresh(ChangeSourceProvider provider) async {
    if (provider.isSearching) {
      provider.stopSearch();
      return;
    }
    await provider.searchBook(forceRefresh: true);
  }

  Future<void> _confirmChangeSource(
    ChangeSourceProvider provider,
    SearchBookResult result,
  ) async {
    if (_changePending || !mounted) return;
    _changePending = true;
    setState(() {
      _lastChangeAttemptSource =
          '${result.originName} | ${provider.debugCacheState(result)}';
      _lastChangeOutcome = 'pending';
    });

    final beforeSourceChange = widget.beforeSourceChange;
    final onAborted = widget.onSourceChangeAborted;
    final openBook = widget.onSourceChanged;
    final onStarted = widget.onSourceChangeStarted;
    final completion = onStarted == null ? null : Completer<Book?>();
    if (completion != null) onStarted!(completion.future);
    Book? committedBook;
    var snapshotStarted = false;
    try {
      final current = provider.currentBook ?? widget.book;
      if (_matchesCurrentSource(current, result)) return;
      snapshotStarted = beforeSourceChange != null;
      final readerBook = beforeSourceChange == null
          ? null
          : await beforeSourceChange();
      if (!mounted) return;
      if (beforeSourceChange != null && readerBook == null) {
        throw StateError('无法读取当前阅读位置');
      }
      var newBook = await _changeSourceWithProgress(
        provider,
        result,
        readerBook,
      );
      committedBook = newBook;

      if (newBook == null && !mounted) return;

      final loginException = provider.needsLoginException;
      if (newBook == null && loginException != null) {
        final source = await context
            .read<BookSourceRepository>()
            .getBookSourceByUrl(result.origin);
        if (!mounted) return;

        final loginSucceeded = await SourceLoginFlowHelper.handleNeedsLogin(
          context: context,
          exception: loginException,
          source: source,
        );
        provider.clearNeedsLoginException();

        if (!mounted || !loginSucceeded) {
          if (mounted) {
            setState(() {
              _lastChangeOutcome = 'login-cancelled: ${result.originName}';
            });
          }
          return;
        }

        // Only ask for login after the user has selected this result. Search
        // and background TOC checks remain non-interactive.
        newBook = await _changeSourceWithProgress(provider, result, readerBook);
        committedBook = newBook;
        if (newBook == null && !mounted) return;
      }

      if (newBook == null) {
        final error = provider.errorMessage;
        setState(() {
          _lastChangeOutcome = error == null ? 'cancelled' : 'failed: $error';
        });
        if (error != null) _showChangeError(context, error);
        return;
      }

      final changedBook = newBook;
      // A committed migration belongs to the reader even if the panel was
      // dismissed while the confirmed body was being written to cache.
      if (openBook != null) await openBook(changedBook);
      if (mounted) {
        setState(() {
          _lastChangeOutcome =
              'success: ${changedBook.originName} | ${changedBook.bookUrl}';
        });
      }

      if (openBook != null || !mounted || _isE2eMode) return;

      Navigator.of(context).pop(changedBook);
    } catch (e) {
      if (mounted) {
        setState(() {
          _lastChangeOutcome = 'exception: $e';
        });
        _showChangeError(context, '切换失败：$e');
      }
    } finally {
      try {
        if (snapshotStarted && committedBook == null && onAborted != null) {
          await onAborted();
        }
      } finally {
        completion?.complete(committedBook);
        _changePending = false;
      }
      if (mounted &&
          !snapshotStarted &&
          committedBook == null &&
          _lastChangeOutcome == 'pending') {
        setState(() => _lastChangeOutcome = 'cancelled');
      }
    }
  }

  void _showChangeError(BuildContext context, String message) {
    if (Scaffold.maybeOf(context) == null) {
      showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('换源失败'),
          content: Text(message),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('关闭'),
            ),
          ],
        ),
      );
      return;
    }
    final colors = Theme.of(context).colorScheme;
    final foreground = ReaderChromePalette.ensureContrast(
      colors.onError,
      colors.error,
      minimumRatio: ReaderChromePalette.minimumTextContrast,
    );
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: Text(message, style: TextStyle(color: foreground)),
        backgroundColor: colors.error,
      ),
    );
  }

  Future<Book?> _changeSourceWithProgress(
    ChangeSourceProvider provider,
    SearchBookResult result,
    Book? readerBook,
  ) async {
    final navigator = Navigator.of(context);
    final progress = ValueNotifier((isReviewing: false, confirmed: false));
    final progressRoute = DialogRoute<void>(
      context: context,
      barrierDismissible: false,
      themes: InheritedTheme.capture(from: context, to: navigator.context),
      builder: (context) {
        final colors = Theme.of(context).colorScheme;
        return Dialog(
          backgroundColor: colors.surfaceContainerLow,
          surfaceTintColor: Colors.transparent,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: ValueListenableBuilder(
              valueListenable: progress,
              builder: (context, state, _) => Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      state.confirmed ? '正在切换书源…' : '正在查找对应章节…',
                      style: TextStyle(
                        color: colors.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: state.isReviewing ? 1 : null,
                    borderRadius: BorderRadius.circular(4),
                    color: colors.primary,
                    backgroundColor: colors.surfaceContainerHighest,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );

    final dismissed = navigator.push(progressRoute);
    try {
      // Without a live reader, use the ordering that openBook will apply.
      var reversed = widget.reverseToc;
      if (reversed == null) {
        final config = ReadConfigManager(
          sharedPreferences: await SharedPreferences.getInstance(),
        );
        reversed = config.loadReadConfig().reverseToc;
      }
      bool active() => mounted && progressRoute.isActive;
      if (!active()) return null;
      final prepare = widget.onPrepareReader;
      var finishing = false;
      final change = provider.changeSource(
        result,
        readerBook: readerBook,
        reverseToc: reversed,
        onPrepareReader: prepare == null
            ? null
            : (book, chapters, body) {
                finishing = true;
                return prepare(book, chapters, body);
              },
        onCommitStarted: () => finishing = true,
        canCommit: active,
        reviewAlignment: (alignment) async {
          if (!active()) return null;
          progress.value = (isReviewing: true, confirmed: false);
          int? choice;
          try {
            choice = await showDialog<int>(
              context: context,
              useRootNavigator: false,
              builder: (_) => ChapterAlignmentReview(
                alignment: alignment,
                targetSourceName: result.originName.isEmpty
                    ? result.origin
                    : result.originName,
              ),
            );
            return choice;
          } finally {
            if (active()) {
              progress.value = (isReviewing: false, confirmed: choice != null);
            }
          }
        },
      );
      // Back during a slow request cancels immediately. Once preparation
      // starts, wait for the transaction's actual outcome.
      return await Future.any<Book?>([
        change,
        dismissed.then<Book?>((_) => finishing ? change : null),
      ]);
    } finally {
      if (progressRoute.isActive) {
        navigator.removeRoute(progressRoute);
      }
      progress.dispose();
    }
  }

  void _updateQuery(String value, {bool submitted = false}) {
    _queryDebounce?.cancel();
    if (value != _searchQuery) {
      setState(() => _searchQuery = value);
      if (_scrollController.hasClients) _scrollController.jumpTo(0);
    }
    void apply() => _provider?.setSourceQuery(value);
    if (submitted || value.trim().isEmpty) {
      apply();
    } else {
      _queryDebounce = Timer(const Duration(milliseconds: 250), apply);
    }
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    if (event is ScrollStartNotification) {
      _loadedForScroll = false;
    }
    final down = switch (event) {
      ScrollUpdateNotification() => (event.scrollDelta ?? 0) > 0,
      OverscrollNotification() => event.overscroll > 0,
      _ => false,
    };
    final provider = _provider;
    if (down &&
        !_loadedForScroll &&
        event.metrics.extentAfter <= 48 &&
        provider != null &&
        provider.hasMoreSources &&
        !provider.isSearching) {
      _loadedForScroll = true;
      unawaited(provider.loadMoreSources());
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Consumer<ChangeSourceProvider>(
      builder: (context, provider, _) {
        final currentBook = provider.currentBook ?? widget.book;
        final results = _visibleResults(provider, currentBook);
        final hasActiveQuery =
            _searchQuery.trim().isNotEmpty ||
            provider.hideSameSource ||
            provider.onlyShowValid;
        final theme = Theme.of(context);
        final colors = theme.colorScheme;

        return Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ControlBar(
                  searchController: _searchController,
                  isSearching: provider.isSearching,
                  sortType: provider.sortType,
                  hideSameSource: provider.hideSameSource,
                  onlyShowValid: provider.onlyShowValid,
                  showHideCurrentSourceToggle: !widget.hideCurrentSourceResult,
                  autofocusSearch: widget.autofocusSearch,
                  onSearchChanged: _updateQuery,
                  onSearchSubmitted: (value) =>
                      _updateQuery(value, submitted: true),
                  onSearchCleared: () {
                    _searchController.clear();
                    _updateQuery('');
                  },
                  onRefreshPressed: () => _refresh(provider),
                  onSortSelected: provider.setSortType,
                  onToggleHideSameSource: () =>
                      provider.setHideSameSource(!provider.hideSameSource),
                  onToggleOnlyShowValid: () =>
                      provider.setOnlyShowValid(!provider.onlyShowValid),
                ),
                if (provider.isSearching)
                  LinearProgressIndicator(
                    minHeight: 2,
                    value: provider.totalSources > 0
                        ? (provider.searchProgress / provider.totalSources)
                              .clamp(0.0, 1.0)
                        : null,
                    semanticsLabel: '搜索书源进度',
                  ),
                Expanded(
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: RefreshIndicator.adaptive(
                      onRefresh: () => _refresh(provider),
                      child: CustomScrollView(
                        key: const ValueKey('change-source-list'),
                        controller: _scrollController,
                        physics: const AlwaysScrollableScrollPhysics(),
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverToBoxAdapter(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                if (provider.onlyShowValid ||
                                    (provider.hideSameSource &&
                                        !widget.hideCurrentSourceResult))
                                  Padding(
                                    padding: const EdgeInsets.only(top: 8),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      children: [
                                        if (provider.onlyShowValid)
                                          _FilterChip(
                                            label: '仅已校验',
                                            onClear: () => provider
                                                .setOnlyShowValid(false),
                                          ),
                                        if (provider.hideSameSource &&
                                            !widget.hideCurrentSourceResult)
                                          _FilterChip(
                                            label: '已隐藏当前结果',
                                            onClear: () => provider
                                                .setHideSameSource(false),
                                          ),
                                      ],
                                    ),
                                  ),
                                const SizedBox(height: 12),
                                _CurrentSourceSummary(
                                  book: currentBook,
                                  compact: widget.compact,
                                ),
                                const SizedBox(height: 12),
                                _CandidateHeading(
                                  count: results.length,
                                  isSearching: provider.isSearching,
                                  completed: provider.searchProgress,
                                  total: provider.totalSources,
                                  onLoadMore: provider.hasMoreSources
                                      ? provider.loadMoreSources
                                      : null,
                                ),
                                if (_isE2eMode &&
                                    (_lastChangeAttemptSource != null ||
                                        _lastChangeOutcome != null))
                                  Text(
                                    'lastAttempt: ${_lastChangeAttemptSource ?? '-'}\n'
                                    'lastOutcome: ${_lastChangeOutcome ?? '-'}',
                                    style: const TextStyle(
                                      fontSize: 11,
                                      fontFamily: 'monospace',
                                    ),
                                  ),
                                if (provider.errorMessage case final error?)
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      8,
                                      8,
                                      10,
                                    ),
                                    child: Text(
                                      error,
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(color: colors.error),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (results.isEmpty)
                            SliverToBoxAdapter(
                              child: _EmptyResults(
                                searching: provider.isSearching,
                                hasActiveQuery: hasActiveQuery,
                                onRefresh: () => _refresh(provider),
                              ),
                            )
                          else
                            SliverList.builder(
                              itemCount: results.length,
                              itemBuilder: (context, index) {
                                final result = results[index];
                                final isCurrent = _matchesCurrentSource(
                                  currentBook,
                                  result,
                                );
                                return Column(
                                  key: ValueKey((
                                    result.origin,
                                    result.bookUrl,
                                  )),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Divider(
                                      height: 1,
                                      color: colors.outlineVariant.withValues(
                                        alpha: .5,
                                      ),
                                    ),
                                    SourceComparisonCard(
                                      result: result,
                                      comparison: provider.compareSource(
                                        result,
                                      ),
                                      onRetryToc: () =>
                                          provider.retryToc(result),
                                      currentBook: currentBook,
                                      isCurrentSource: isCurrent,
                                      compact: widget.compact,
                                      onChangeTap: isCurrent
                                          ? null
                                          : () => _confirmChangeSource(
                                              provider,
                                              result,
                                            ),
                                    ),
                                  ],
                                );
                              },
                            ),
                          const SliverToBoxAdapter(child: SizedBox(height: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ControlBar extends StatelessWidget {
  const _ControlBar({
    required this.searchController,
    required this.isSearching,
    required this.sortType,
    required this.hideSameSource,
    required this.onlyShowValid,
    required this.showHideCurrentSourceToggle,
    required this.autofocusSearch,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onSearchCleared,
    required this.onRefreshPressed,
    required this.onSortSelected,
    required this.onToggleHideSameSource,
    required this.onToggleOnlyShowValid,
  });

  final TextEditingController searchController;
  final bool isSearching;
  final SourceSortType sortType;
  final bool hideSameSource;
  final bool onlyShowValid;
  final bool showHideCurrentSourceToggle;
  final bool autofocusSearch;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String> onSearchSubmitted;
  final VoidCallback onSearchCleared;
  final VoidCallback onRefreshPressed;
  final ValueChanged<SourceSortType> onSortSelected;
  final VoidCallback onToggleHideSameSource;
  final VoidCallback onToggleOnlyShowValid;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final actions = <Widget>[
      IconButton(
        tooltip: isSearching ? '停止搜索' : '刷新结果',
        onPressed: onRefreshPressed,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints.tightFor(width: 44, height: 44),
        icon: Icon(
          isSearching
              ? CupertinoIcons.stop_circle
              : CupertinoIcons.arrow_clockwise,
          size: 19,
          color: colors.onSurfaceVariant,
        ),
      ),
      SizedBox(
        width: 44,
        height: 44,
        child: PopupMenuButton<SourceSortType>(
          tooltip: '排序方式',
          icon: Icon(
            CupertinoIcons.arrow_up_arrow_down,
            size: 19,
            color: colors.onSurfaceVariant,
          ),
          padding: EdgeInsets.zero,
          onSelected: onSortSelected,
          itemBuilder: (context) => [
            for (final type in SourceSortType.values)
              CheckedPopupMenuItem(
                value: type,
                checked: sortType == type,
                child: Text(type.displayName),
              ),
          ],
        ),
      ),
      SizedBox(
        width: 44,
        height: 44,
        child: PopupMenuButton<String>(
          tooltip: '筛选条件',
          icon: Icon(
            CupertinoIcons.line_horizontal_3_decrease,
            size: 19,
            color:
                (showHideCurrentSourceToggle && hideSameSource) || onlyShowValid
                ? colors.primary
                : colors.onSurfaceVariant,
          ),
          padding: EdgeInsets.zero,
          onSelected: (value) => switch (value) {
            'hideSameSource' => onToggleHideSameSource(),
            _ => onToggleOnlyShowValid(),
          },
          itemBuilder: (context) => [
            if (showHideCurrentSourceToggle)
              CheckedPopupMenuItem(
                value: 'hideSameSource',
                checked: hideSameSource,
                child: const Text('隐藏当前书源'),
              ),
            CheckedPopupMenuItem(
              value: 'onlyShowValid',
              checked: onlyShowValid,
              child: const Text('只看已校验结果'),
            ),
          ],
        ),
      ),
    ];
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
    final search = ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: CupertinoSearchTextField(
        key: const ValueKey('change-source-filter-query'),
        controller: searchController,
        placeholder: largeText ? '搜索' : '搜索书源',
        itemSize: 17,
        autofocus: autofocusSearch,
        backgroundColor: colors.surfaceContainerLow,
        style: theme.textTheme.bodyMedium?.copyWith(color: colors.onSurface),
        placeholderStyle: theme.textTheme.bodyMedium?.copyWith(
          color: colors.onSurfaceVariant,
        ),
        itemColor: colors.onSurfaceVariant,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 10),
        onChanged: onSearchChanged,
        onSubmitted: onSearchSubmitted,
        onSuffixTap: onSearchCleared,
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) => constraints.maxWidth < 250
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                search,
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: actions,
                ),
              ],
            )
          : Row(
              children: [
                Expanded(child: search),
                const SizedBox(width: 4),
                ...actions,
              ],
            ),
    );
  }
}

class _CurrentSourceSummary extends StatelessWidget {
  const _CurrentSourceSummary({required this.book, required this.compact});

  final Book book;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final source = book.origin == 'local'
        ? '本地导入'
        : book.originName.trim().isNotEmpty
        ? book.originName.trim()
        : book.origin;
    final latest = book.latestChapterTitle?.trim() ?? '';
    final narrowType =
        MediaQuery.sizeOf(context).width < 400 &&
        MediaQuery.textScalerOf(context).scale(14) > 21;
    final position = narrowType
        ? null
        : book.readingPositionLabel(compact: true);
    return DecoratedBox(
      key: const ValueKey('change-source-current-summary'),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          12,
          compact ? 8 : 12,
          12,
          compact ? 8 : 12,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Icon(
                CupertinoIcons.checkmark_circle,
                size: 17,
                color: colors.primary,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '当前书源',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Wrap(
                    spacing: 11,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        source,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (book.totalChapterNum > 0)
                        Text(
                          '${book.totalChapterNum} 章',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      if (position != null)
                        Text(
                          position,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                  if (latest.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      '最新 · $latest',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CandidateHeading extends StatelessWidget {
  const _CandidateHeading({
    required this.count,
    required this.isSearching,
    required this.completed,
    required this.total,
    this.onLoadMore,
  });

  final int count;
  final bool isSearching;
  final int completed;
  final int total;
  final Future<void> Function()? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final meta = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final largeText = MediaQuery.textScalerOf(context).scale(14) > 21;
    final title = Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(
              largeText ? '候选书源' : '候选书源 · $count',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          if (total > 0)
            Semantics(
              liveRegion: isSearching,
              child: Text(
                largeText
                    ? '$count 项'
                    : '${isSearching ? '正在搜索' : '已搜索'} $completed/$total',
                style: meta,
                semanticsLabel: largeText
                    ? '$count 项候选，已搜索 $completed 个书源，共 $total 个'
                    : null,
              ),
            )
          else if (largeText)
            Text('$count 项候选', style: meta),
        ],
      ),
    );
    final loadMore = onLoadMore == null
        ? null
        : TextButton(
            key: const ValueKey('change-source-load-more'),
            onPressed: isSearching ? null : () => onLoadMore!(),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              foregroundColor: theme.colorScheme.primary,
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            ),
            child: const Text('继续搜索'),
          );

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (MediaQuery.textScalerOf(context).scale(14) * 9 >
                  constraints.maxWidth &&
              loadMore != null) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [title, loadMore],
            );
          }
          return Row(
            children: [
              Expanded(child: title),
              if (loadMore != null) ...[const SizedBox(width: 6), loadMore],
            ],
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({required this.label, required this.onClear});

  final String label;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return FilterChip(
      label: Text(label),
      selected: true,
      onSelected: (_) => onClear(),
      materialTapTargetSize: MaterialTapTargetSize.padded,
    );
  }
}

class _EmptyResults extends StatelessWidget {
  const _EmptyResults({
    required this.searching,
    required this.hasActiveQuery,
    required this.onRefresh,
  });

  final bool searching;
  final bool hasActiveQuery;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: searching,
            header: true,
            child: Text(
              searching
                  ? '正在查找可用书源…'
                  : hasActiveQuery
                  ? '没有匹配的结果'
                  : '还没有可切换的书源',
              style: theme.textTheme.titleMedium,
            ),
          ),
          if (!searching) ...[
            const SizedBox(height: 6),
            Text(
              hasActiveQuery ? '清除筛选或换个关键词试试。' : '可重新搜索已启用的书源。',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            TextButton(onPressed: onRefresh, child: const Text('重新搜索')),
          ],
        ],
      ),
    );
  }
}
