import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/cache_info.dart';
import 'package:legado_ios/pages/reader/widgets/reader_menu/reader_panel_theme.dart';
import 'package:legado_ios/providers/cache_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/ui/theme/reader_chrome_palette.dart';
import 'package:legado_ios/utils/navigation_extensions.dart';
import 'package:provider/provider.dart';

Future<void> showReaderDownloads(
  BuildContext context,
  ReadBookProvider reader,
) async {
  final book = reader.currentBook;
  if (book == null) return;
  final palette = ReaderChromePalette.fromConfig(reader.readConfig);
  final cache = context.read<CacheProvider>();
  final chapters = reader.chapters;
  final current = reader.currentChapterIndex;
  // The reader already presents chapters in display order, including reverse TOCs.
  final urls = [
    for (final chapter in chapters)
      if (!chapter.isVolume) chapter.url,
  ];
  final start = chapters
      .take(current)
      .where((chapter) => !chapter.isVolume)
      .length;
  final showDetails = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: palette.surfaceColor,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (_) => ReaderPanelTheme(
      palette: palette,
      child: ChangeNotifierProvider.value(
        value: cache,
        child: _DownloadSheet(
          book: book,
          urls: urls,
          start: start,
          isVolume: reader.currentChapter?.isVolume == true,
        ),
      ),
    ),
  );
  if (showDetails == true && context.mounted) {
    context.goToCacheDetail(book.copyWith(durChapterIndex: current));
  }
}

class _DownloadSheet extends StatefulWidget {
  const _DownloadSheet({
    required this.book,
    required this.urls,
    required this.start,
    required this.isVolume,
  });
  final Book book;
  final List<String> urls;
  final int start;
  final bool isVolume;

  @override
  State<_DownloadSheet> createState() => _DownloadSheetState();
}

class _DownloadSheetState extends State<_DownloadSheet> {
  bool _starting = false;
  String? _failure;

  Future<void> _download(List<String> urls) =>
      _submit((cache) => cache.cacheChapterUrls(widget.book, urls));

  Future<void> _submit(
    Future<CacheTask?> Function(CacheProvider) submit,
  ) async {
    final cache = context.read<CacheProvider>();
    if (_starting ||
        cache.tasks.any(
          (t) => t.bookUrl == widget.book.bookUrl && !t.isCompleted,
        )) {
      return;
    }
    setState(() {
      _starting = true;
      _failure = null;
    });
    final task = await submit(cache);
    if (mounted) {
      setState(() {
        _starting = false;
        if (task == null) {
          _failure = cache.error ?? '未能创建下载任务，请重新选择范围。';
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cache = context.watch<CacheProvider>();
    final tasks = cache.tasks.where((t) => t.bookUrl == widget.book.bookUrl);
    final task =
        tasks.where((t) => !t.isCompleted).firstOrNull ?? tasks.firstOrNull;
    final urls = widget.urls;
    final remaining = urls.length - widget.start;
    final theme = Theme.of(context);
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text('离线下载', style: theme.textTheme.titleLarge),
                  ),
                ),
                IconButton(
                  tooltip: '缓存详情',
                  onPressed: () => Navigator.pop(context, true),
                  icon: const Icon(CupertinoIcons.list_bullet),
                ),
                IconButton(
                  tooltip: '关闭下载面板',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
              child: Text(
                '《${widget.book.name}》 · ${urls.length} 章',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (_failure != null)
              Semantics(liveRegion: true, child: Text(_failure!)),
            if (task != null) _progress(cache, task),
            if (_starting && task == null)
              const LinearProgressIndicator(semanticsLabel: '正在创建下载任务')
            else if (!_starting && (task == null || task.isCompleted)) ...[
              if (urls.isEmpty)
                const Text('目录中暂无可下载的章节。')
              else ...[
                const Divider(height: 1),
                if (remaining > 0 && urls.length > 1 && !widget.isVolume)
                  ListTile(
                    leading: const Icon(CupertinoIcons.doc_text),
                    title: const Text('下载本章'),
                    onTap: () => _download([urls[widget.start]]),
                  ),
                if (remaining > 50)
                  ListTile(
                    leading: const Icon(CupertinoIcons.book),
                    title: const Text('从本章起下载 50 章'),
                    onTap: () => _download(
                      urls.sublist(widget.start, widget.start + 50),
                    ),
                  ),
                if (widget.start > 0 && remaining > 1)
                  ListTile(
                    leading: const Icon(CupertinoIcons.text_append),
                    title: Text('从本章到结尾 · $remaining 章'),
                    onTap: () => _download(urls.sublist(widget.start)),
                  ),
                ListTile(
                  leading: const Icon(CupertinoIcons.arrow_down_circle),
                  title: const Text('下载全书'),
                  subtitle: const Text('跳过已缓存的正文'),
                  onTap: () => _download(urls),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  Widget _progress(CacheProvider cache, CacheTask task) {
    final state = switch (task.status) {
      CacheTaskStatus.pending => '等待下载',
      CacheTaskStatus.running => '正在下载',
      CacheTaskStatus.paused => '已暂停',
      CacheTaskStatus.cancelled => '已取消',
      CacheTaskStatus.completed => task.failedCount == 0 ? '下载完成' : '部分下载失败',
      CacheTaskStatus.failed => '下载失败',
    };
    final status =
        '$state · 已完成 ${task.completedCount}/${task.totalChapters} 章';
    return Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: task.isCompleted,
            child: Text(status, maxLines: 2, overflow: TextOverflow.ellipsis),
          ),
          if (task.error != null) Text(task.error!),
          if (!task.isCompleted) ...[
            const SizedBox(height: 10),
            LinearProgressIndicator(
              value: task.progress / 100,
              semanticsLabel: '章节下载进度',
            ),
            Wrap(
              alignment: WrapAlignment.end,
              children: [
                TextButton(
                  onPressed: () => cache.cancelTask(task.taskId),
                  child: const Text('取消下载'),
                ),
                if (task.status == CacheTaskStatus.paused)
                  TextButton(
                    onPressed: () => cache.resumeTask(task.taskId),
                    child: const Text('继续下载'),
                  )
                else if (task.status == CacheTaskStatus.running)
                  TextButton(
                    onPressed: () => cache.pauseTask(task.taskId),
                    child: const Text('暂停下载'),
                  ),
              ],
            ),
            const Text('关闭面板后可继续阅读，下载会在应用内继续。'),
          ] else if (task.failedCount > 0 ||
              task.status == CacheTaskStatus.failed)
            TextButton(
              onPressed: _starting
                  ? null
                  : () => _submit((cache) => cache.retryTask(task)),
              child: const Text('重试未完成章节'),
            ),
        ],
      ),
    );
  }
}
