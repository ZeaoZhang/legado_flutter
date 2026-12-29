import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/read_config.dart';
import 'package:legado_ios/providers/settings_provider.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/utils/chapter_position.dart';
import 'package:provider/provider.dart';

/// A compact iOS-style chapter drawer that inherits the reading scene.
class ChapterListWidget extends StatefulWidget {
  final List<BookChapter> chapters;
  final int currentChapterIndex;
  final ReadConfig readConfig;
  final ValueChanged<int> onChapterSelected;
  final VoidCallback onClose;
  final Future<bool> Function(int chapterIndex)? onCacheChapter;
  final void Function(int start, int end)? onVisibleRange;

  const ChapterListWidget({
    super.key,
    required this.chapters,
    required this.currentChapterIndex,
    required this.readConfig,
    required this.onChapterSelected,
    required this.onClose,
    this.onCacheChapter,
    this.onVisibleRange,
  });

  @override
  State<ChapterListWidget> createState() => _ChapterListWidgetState();
}

class _ChapterListWidgetState extends State<ChapterListWidget> {
  final Set<int> _cachingChapterIndexes = <int>{};
  bool _isReversed = false;
  bool _searching = false;
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _searchTitles = <(int, String, int), String>{};
  double? _unfilteredOffset;
  int _listEpoch = 0;
  late ChapterNumbering _numbers = ChapterNumbering(widget.chapters);

  @override
  void didUpdateWidget(ChapterListWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.chapters, oldWidget.chapters)) {
      _numbers = ChapterNumbering(widget.chapters);
      _searchTitles.clear();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _endSearch({bool revealCurrent = false}) {
    _searchFocus.unfocus();
    setState(() {
      _searching = false;
      _search.clear();
      if (revealCurrent) {
        _unfilteredOffset = null;
        _listEpoch++;
      }
    });
  }

  void _toggleOrder() {
    HapticFeedback.selectionClick();
    setState(() {
      _isReversed = !_isReversed;
      _unfilteredOffset = null;
      _listEpoch++;
    });
  }

  int? _findPosition(int chapterIndex) {
    final chapters = widget.chapters;
    if (chapterIndex >= 0 &&
        chapterIndex < chapters.length &&
        chapters[chapterIndex].index == chapterIndex) {
      return chapterIndex;
    }
    final position = chapters.indexWhere(
      (chapter) => chapter.index == chapterIndex,
    );
    return position < 0 ? null : position;
  }

  // Reversal is its own inverse, so the same mapping works in both directions.
  int _orderedPosition(int position) =>
      _isReversed ? widget.chapters.length - 1 - position : position;

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      if (_searching) {
        _endSearch();
      } else {
        widget.onClose();
      }
    },
    child: _buildDrawer(context),
  );

  Widget _buildDrawer(BuildContext context) {
    final palette = ReaderChromePalette.fromConfig(widget.readConfig);
    final converterType = context.select<SettingsProvider, int>(
      (settings) => settings.general.chineseConverterType,
    );
    final metrics = MediaQuery.of(context);
    final availableWidth = metrics.size.width;
    final wideDrawer =
        availableWidth <= 340 || metrics.textScaler.scale(15) > 23;
    final width = math
        .min(
          availableWidth,
          (availableWidth * (wideDrawer ? .96 : .86)).clamp(280.0, 420.0),
        )
        .toDouble();
    final currentPosition = _findPosition(widget.currentChapterIndex);
    const radius = BorderRadius.only(
      topLeft: Radius.circular(26),
      bottomLeft: Radius.circular(26),
    );

    return Stack(
      children: [
        ModalBarrier(
          color: palette.scrimColor,
          dismissible: true,
          onDismiss: widget.onClose,
          semanticsLabel: '关闭目录',
          barrierSemanticsDismissible: true,
        ),
        Align(
          alignment: Alignment.centerRight,
          child: Semantics(
            scopesRoute: true,
            namesRoute: true,
            label: '目录',
            explicitChildNodes: true,
            child: Container(
              key: const ValueKey<String>('chapter-list-panel'),
              width: width,
              decoration: BoxDecoration(
                color: palette.surfaceColor,
                borderRadius: radius,
                border: Border(left: BorderSide(color: palette.borderColor)),
                boxShadow: [
                  BoxShadow(
                    color: palette.shadowColor,
                    blurRadius: 28,
                    offset: const Offset(-8, 0),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: SafeArea(
                  left: false,
                  child: Material(
                    color: palette.surfaceColor,
                    child: LayoutBuilder(
                      builder: (context, space) {
                        // Decide from the stable screen size rather than the
                        // keyboard inset so the input keeps focus when it opens.
                        final inlineSearch =
                            _searching && metrics.size.height < 440;
                        return Column(
                          children: [
                            if (inlineSearch)
                              Row(
                                children: [
                                  _searchBack(palette),
                                  Expanded(
                                    child: _buildSearchField(
                                      palette,
                                      inline: true,
                                    ),
                                  ),
                                  _closeButton(palette),
                                ],
                              )
                            else ...[
                              _buildHeader(palette),
                              if (_searching) _buildSearchField(palette),
                            ],
                            if (!_searching && space.maxHeight >= 142)
                              _buildPosition(palette, currentPosition),
                            Divider(height: 1, color: palette.borderColor),
                            Expanded(
                              child: _buildList(
                                palette,
                                currentPosition,
                                converterType,
                              ),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader(ReaderChromePalette palette) {
    return Padding(
      padding: const EdgeInsets.only(left: 12, right: 4),
      child: Row(
        children: [
          if (_searching) _searchBack(palette),
          Expanded(
            child: Semantics(
              header: true,
              child: Text(
                _searching ? '找章节' : '目录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  color: palette.textColor,
                ),
              ),
            ),
          ),
          if (!_searching)
            _action(
              key: const ValueKey('chapter-list-search-button'),
              tooltip: '找章节',
              icon: CupertinoIcons.search,
              color: palette.accentColor,
              onPressed: widget.chapters.isEmpty
                  ? null
                  : () => setState(() => _searching = true),
            ),
          _action(
            key: const ValueKey('chapter-list-reverse-button'),
            tooltip: _isReversed ? '当前倒序，切换正序' : '当前正序，切换倒序',
            icon: _isReversed
                ? CupertinoIcons.sort_up
                : CupertinoIcons.sort_down,
            color: palette.accentColor,
            onPressed: widget.chapters.length < 2 ? null : _toggleOrder,
          ),
          _closeButton(palette),
        ],
      ),
    );
  }

  Widget _searchBack(ReaderChromePalette palette) => _action(
    key: const ValueKey('chapter-list-search-back'),
    tooltip: '退出找章节',
    icon: CupertinoIcons.chevron_back,
    color: palette.accentColor,
    onPressed: _endSearch,
  );

  Widget _closeButton(ReaderChromePalette palette) => _action(
    key: const ValueKey('chapter-list-close-button'),
    tooltip: '关闭目录',
    icon: CupertinoIcons.xmark,
    color: palette.secondaryTextColor,
    onPressed: widget.onClose,
  );

  Widget _buildSearchField(ReaderChromePalette palette, {bool inline = false}) {
    return Padding(
      padding: inline
          ? const EdgeInsets.symmetric(vertical: 4)
          : const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: TextField(
        key: const ValueKey('chapter-list-search-field'),
        autofocus: true,
        controller: _search,
        focusNode: _searchFocus,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 15, color: palette.textColor),
        cursorColor: palette.accentColor,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          filled: true,
          fillColor: palette.mutedFillColor,
          isDense: true,
          constraints: const BoxConstraints(minHeight: 48),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 12,
            vertical: 12,
          ),
          hintText: '章名或章号',
          hintStyle: TextStyle(color: palette.secondaryTextColor),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide.none,
          ),
          suffixIcon: _search.text.isNotEmpty
              ? _action(
                  key: const ValueKey('chapter-list-search-clear'),
                  tooltip: '清空关键词',
                  icon: CupertinoIcons.clear_circled_solid,
                  color: palette.secondaryTextColor,
                  onPressed: () {
                    setState(_search.clear);
                    _searchFocus.requestFocus();
                  },
                )
              : null,
        ),
      ),
    );
  }

  Widget _buildPosition(ReaderChromePalette palette, int? position) {
    final count = _numbers.count;
    if (count == 0) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 8, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              position == null
                  ? '共 $count 章'
                  : '正在读 ${_numbers.numberAt(position)} / $count',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, color: palette.secondaryTextColor),
            ),
          ),
          if (position != null)
            CupertinoButton(
              key: const ValueKey('chapter-list-current-button'),
              onPressed: () => _endSearch(revealCurrent: true),
              minimumSize: const Size(48, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                '回到当前',
                style: TextStyle(fontSize: 12, color: palette.accentColor),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildList(
    ReaderChromePalette palette,
    int? currentPosition,
    int converterType,
  ) {
    final count = widget.chapters.length;
    final query = _search.text.trim().toLowerCase();
    final numbered = chapterNumberPositions(query, widget.chapters);
    final List<int>? filtered;
    if (query.isEmpty) {
      filtered = null;
    } else if (numbered != null) {
      filtered = _isReversed
          ? numbered.reversed.map(_orderedPosition).toList()
          : numbered;
    } else {
      filtered = [
        for (var row = 0; row < count; row++)
          if (_matchesQuery(
            widget.chapters[_orderedPosition(row)],
            converterType,
            query,
          ))
            row,
      ];
    }
    final visibleCount = filtered?.length ?? count;
    if (visibleCount == 0) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(12),
          child: Text(
            count == 0 ? '暂无章节' : '没有匹配标题或章号，试试别的关键词',
            textAlign: TextAlign.center,
            style: TextStyle(color: palette.secondaryTextColor),
          ),
        ),
      );
    }

    final scaler = MediaQuery.textScalerOf(context);
    final titleLines = scaler.scale(15) > 22 ? 2 : 1;
    final rowExtent = math.max(50.0, scaler.scale(15) * 1.3 * titleLines + 12);
    final initialRow = filtered != null || currentPosition == null
        ? 0
        : _orderedPosition(currentPosition);
    return _ChapterScrollView(
      key: ValueKey((initialRow, _isReversed, rowExtent, query, _listEpoch)),
      initialRow: initialRow,
      initialOffset: filtered == null ? _unfilteredOffset : null,
      onScrolled: filtered == null
          ? (offset) => _unfilteredOffset = offset
          : null,
      reversed: _isReversed,
      // The cache callback takes a contiguous range. A filtered result set is
      // sparse; do not check every unrelated chapter between two matches.
      onVisibleRange: filtered == null ? widget.onVisibleRange : null,
      rowExtent: rowExtent,
      count: visibleCount,
      itemBuilder: (context, row) => _buildChapterItem(
        widget.chapters[_orderedPosition(filtered?[row] ?? row)],
        palette,
        converterType,
        titleLines,
      ),
    );
  }

  bool _matchesQuery(BookChapter chapter, int converterType, String query) {
    if (chapter.title.toLowerCase().contains(query)) return true;
    final title = _searchTitles.putIfAbsent(
      (chapter.index, chapter.title, converterType),
      () => chapter
          .getDisplayTitle(chineseConverterType: converterType)
          .toLowerCase(),
    );
    return title.contains(query);
  }

  Widget _action({
    Key? key,
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback? onPressed,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 48, height: 48),
      color: color,
      disabledColor: color.withValues(alpha: 0.38),
      icon: Icon(icon, size: 20),
    );
  }

  Widget _buildChapterItem(
    BookChapter chapter,
    ReaderChromePalette palette,
    int converterType,
    int titleLines,
  ) {
    final displayTitle = chapter.getDisplayTitle(
      chineseConverterType: converterType,
    );
    if (chapter.isSectionHeader) {
      return Semantics(
        header: true,
        child: Container(
          alignment: AlignmentDirectional.centerStart,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            displayTitle,
            maxLines: titleLines,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: palette.secondaryTextColor,
            ),
          ),
        ),
      );
    }
    final isCurrent = chapter.index == widget.currentChapterIndex;
    final isCaching = _cachingChapterIndexes.contains(chapter.index);
    final stateLabels = <String>[
      if (!chapter.isVolume && chapterNumberFromTitle(displayTitle) == null)
        '第${_numbers.numberAt(chapter.index)}章',
      displayTitle,
      if (isCurrent) '当前章节',
      if (chapter.isCached) '已缓存',
    ];

    void selectChapter() => widget.onChapterSelected(chapter.index);

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Material(
        color: isCurrent ? palette.accentSoftColor : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Semantics(
                key: ValueKey<String>('chapter-row-${chapter.index}'),
                button: true,
                selected: isCurrent,
                label: stateLabels.join('，'),
                onTap: selectChapter,
                excludeSemantics: true,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: selectChapter,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            displayTitle,
                            maxLines: titleLines,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              height: 1.25,
                              fontWeight: isCurrent
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: isCurrent
                                  ? palette.onAccentSoftColor
                                  : palette.textColor,
                            ),
                          ),
                        ),
                        if (isCurrent)
                          Icon(
                            CupertinoIcons.checkmark_alt_circle_fill,
                            size: 18,
                            color: palette.accentColor,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              key: ValueKey<String>('chapter-cache-action-${chapter.index}'),
              tooltip: isCaching
                  ? '正在缓存《$displayTitle》'
                  : chapter.isCached
                  ? '《$displayTitle》已缓存'
                  : '缓存《$displayTitle》',
              onPressed: isCaching
                  ? null
                  : () => _cacheChapter(chapter, displayTitle),
              constraints: const BoxConstraints.tightFor(width: 48),
              icon: isCaching
                  ? CupertinoActivityIndicator(
                      key: ValueKey<String>(
                        'chapter-cache-progress-${chapter.index}',
                      ),
                      color: palette.accentColor,
                    )
                  : Icon(
                      chapter.isCached
                          ? CupertinoIcons.arrow_down_circle_fill
                          : CupertinoIcons.arrow_down_circle,
                      size: 20,
                      color: chapter.isCached
                          ? palette.accentColor
                          : palette.secondaryTextColor,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cacheChapter(BookChapter chapter, String displayTitle) async {
    if (_cachingChapterIndexes.contains(chapter.index)) return;
    HapticFeedback.lightImpact();

    if (chapter.isCached) {
      _showMessage('《$displayTitle》已在缓存中');
      return;
    }
    final callback = widget.onCacheChapter;
    if (callback == null) {
      _showMessage('当前页面不支持缓存章节');
      return;
    }

    setState(() => _cachingChapterIndexes.add(chapter.index));
    bool success;
    try {
      success = await callback(chapter.index);
    } catch (_) {
      success = false;
    }

    if (!mounted) return;
    setState(() => _cachingChapterIndexes.remove(chapter.index));
    _showMessage(success ? '已缓存《$displayTitle》' : '缓存《$displayTitle》失败');
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 1),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }
}

class _ChapterScrollView extends StatefulWidget {
  const _ChapterScrollView({
    required super.key,
    required this.initialRow,
    this.initialOffset,
    this.onScrolled,
    required this.reversed,
    required this.onVisibleRange,
    required this.rowExtent,
    required this.count,
    required this.itemBuilder,
  });

  final int initialRow;
  final double? initialOffset;
  final ValueChanged<double>? onScrolled;
  final bool reversed;
  final void Function(int, int)? onVisibleRange;
  final double rowExtent;
  final int count;
  final IndexedWidgetBuilder itemBuilder;

  @override
  State<_ChapterScrollView> createState() => _ChapterScrollViewState();
}

class _ChapterScrollViewState extends State<_ChapterScrollView> {
  late final _controller = ScrollController(
    initialScrollOffset:
        widget.initialOffset ??
        math.max(0, widget.initialRow - 1) * widget.rowExtent,
    keepScrollOffset: false,
  );

  (int, int)? _lastRange;

  void _reportRange(ScrollMetrics metrics) {
    if (widget.onVisibleRange == null) return;
    final start = (metrics.pixels / widget.rowExtent).floor().clamp(
      0,
      widget.count,
    );
    final end =
        ((metrics.pixels + metrics.viewportDimension) / widget.rowExtent)
            .ceil()
            .clamp(0, widget.count);
    final range = widget.reversed
        ? (widget.count - end, widget.count - start)
        : (start, end);
    if (_lastRange == range || start >= end) return;
    _lastRange = range;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _lastRange == range) {
        widget.onVisibleRange?.call(range.$1, range.$2);
      }
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (notification) {
        _reportRange(notification.metrics);
        return false;
      },
      child: NotificationListener<ScrollUpdateNotification>(
        onNotification: (notification) {
          widget.onScrolled?.call(notification.metrics.pixels);
          _reportRange(notification.metrics);
          return false;
        },
        child: CupertinoScrollbar(
          controller: _controller,
          thumbVisibility: true,
          child: ListView.builder(
            controller: _controller,
            padding: EdgeInsets.zero,
            itemExtent: widget.rowExtent,
            itemCount: widget.count,
            itemBuilder: widget.itemBuilder,
          ),
        ),
      ),
    );
  }
}
