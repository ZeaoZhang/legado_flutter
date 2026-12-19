import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_source_candidate.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/pages/login/login_button_widget.dart';
import 'package:legado_ios/providers/book_info_provider.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/services/login/source_credential_store.dart';
import 'package:legado_ios/services/verified_shelf_service.dart';
import 'package:legado_ios/utils/app_router.dart';

final _openAdds = <String>{};
const _pendingKey = 'book_shelf_pending_v1';

typedef _Pending = ({Book book, List<BookSourceCandidate> candidates});

Future<void> addSearchBookToShelf(BuildContext context, SearchBook book) async {
  final provider = _createProvider(context)..prepareSearchBookForShelf(book);
  try {
    await addDetailBookToShelf(context, provider, searchBook: book);
  } finally {
    provider.dispose();
  }
}

BookInfoProvider _createProvider(BuildContext context) => BookInfoProvider(
  bookRepository: context.read<BookRepository>(),
  bookSourceRepository: context.read<BookSourceRepository>(),
  chapterRepository: context.read<ChapterRepository>(),
  bookSourceService: context.read<BookSourceService>(),
);

Future<void> addDetailBookToShelf(
  BuildContext context,
  BookInfoProvider provider, {
  SearchBook? searchBook,
  Book? pendingBook,
  List<BookSourceCandidate> candidates = const [],
}) async {
  final initial = pendingBook ?? provider.book;
  if (initial == null || !_openAdds.add(initial.bookUrl)) return;
  try {
    await _runAdd(
      context,
      provider,
      initial,
      searchBook?.sourceCandidates ?? candidates,
      searchBook: searchBook,
      pendingBook: pendingBook,
    );
  } finally {
    _openAdds.remove(initial.bookUrl);
  }
}

Future<void> _runAdd(
  BuildContext context,
  BookInfoProvider provider,
  Book initial,
  List<BookSourceCandidate> candidates, {
  SearchBook? searchBook,
  Book? pendingBook,
}) async {
  final shelf = context.read<BookshelfProvider>();
  var selected = initial;
  while (true) {
    if (!context.mounted) return;
    final result = await showDialog<VerifiedShelfResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _CancellableShelfDialog<VerifiedShelfResult>(
        title: '正在验证目录',
        run: provider.addVerifiedBook,
      ),
    );
    if (!context.mounted || result == null) return;
    switch (result.status) {
      case VerifiedShelfStatus.cancelled:
        return;
      case VerifiedShelfStatus.file:
        if (selected.origin == 'local') {
          _message(context, '请从文件导入本地书籍');
        } else if (searchBook != null) {
          await context.push<void>(
            AppRouter.bookInfoFromSearch,
            extra: searchBook,
          );
        } else {
          _message(context, '请先下载文件');
        }
        return;
      case VerifiedShelfStatus.added:
      case VerifiedShelfStatus.existing:
        await shelf.loadBooks();
        if (!context.mounted) return;
        _message(
          context,
          result.status == VerifiedShelfStatus.added
              ? '已加入书架 · 目录可用，正文尚未验证'
              : '已在书架',
        );
        await _persistPending(context, selected, remove: true);
        if (pendingBook != null &&
            (pendingBook.bookUrl != selected.bookUrl ||
                pendingBook.origin != selected.origin) &&
            context.mounted) {
          await _persistPending(context, pendingBook, remove: true);
        }
        return;
      case VerifiedShelfStatus.failed:
        final source = result.loginSource;
        final canLogin =
            source != null && SourceCredentialStore.canLogin(source);
        final action = await showDialog<_FailureAction>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('未加入书架'),
            scrollable: true,
            content: Text(result.error ?? '无法验证目录'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('关闭'),
              ),
              if (canLogin)
                TextButton(
                  onPressed: () =>
                      Navigator.pop(dialogContext, _FailureAction.login),
                  child: const Text('登录书源'),
                ),
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _FailureAction.retry),
                child: const Text('重试'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _FailureAction.change),
                child: const Text('换源'),
              ),
              TextButton(
                onPressed: () =>
                    Navigator.pop(dialogContext, _FailureAction.pending),
                child: const Text('收藏待查'),
              ),
            ],
          ),
        );
        if (!context.mounted) return;
        switch (action) {
          case _FailureAction.retry:
            continue;
          case _FailureAction.login:
            if (source == null) return;
            final login = await LoginButtonWidget.manage(context, source);
            if (login == SourceLoginActionResult.saved) continue;
            return;
          case _FailureAction.change:
            final other = candidates
                .where(
                  (candidate) =>
                      candidate.sourceUrl != selected.origin &&
                      candidate.bookUrl.isNotEmpty,
                )
                .toList();
            if (other.isEmpty) {
              final alternate = await _findAlternate(context, selected);
              if (alternate == null || !context.mounted) return;
              searchBook = alternate;
              provider.prepareSearchBookForShelf(alternate);
              selected = provider.book!;
              continue;
            }
            final choice = await showDialog<BookSourceCandidate>(
              context: context,
              builder: (dialogContext) => SimpleDialog(
                title: const Text('选择书源'),
                children: [
                  for (final candidate in other)
                    SimpleDialogOption(
                      onPressed: () => Navigator.pop(dialogContext, candidate),
                      child: Text(
                        candidate.sourceName.isEmpty
                            ? candidate.sourceUrl
                            : candidate.sourceName,
                      ),
                    ),
                ],
              ),
            );
            if (choice == null || !context.mounted) return;
            searchBook = SearchBook(
              bookUrl: choice.bookUrl,
              tocUrl: choice.tocUrl,
              origin: choice.sourceUrl,
              originName: choice.sourceName,
              name: selected.name,
              author: selected.author,
              variable: choice.variable,
              type: choice.type,
            );
            provider.prepareSearchBookForShelf(searchBook);
            selected = provider.book!;
            continue;
          case _FailureAction.pending:
            final saved = await _persistPending(
              context,
              selected,
              candidates: candidates,
            );
            if (saved && context.mounted) {
              _message(context, '已收藏待查，仅保存在本机');
            }
            return;
          case null:
            return;
        }
    }
  }
}

enum _FailureAction { retry, login, change, pending }

Future<SearchBook?> _findAlternate(BuildContext context, Book book) async {
  final repository = context.read<BookSourceRepository>();
  final service = context.read<BookSourceService>();
  final sources = (await repository.getEnabledBookSources())
      .where(
        (source) =>
            source.bookSourceUrl != book.origin &&
            source.searchUrl?.trim().isNotEmpty == true,
      )
      .toList();
  if (!context.mounted) return null;
  if (sources.isEmpty) {
    _message(context, '没有其他已启用的可搜索书源');
    return null;
  }
  final source = await showDialog<BookSource>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('选择一个书源搜索本书'),
      children: [
        for (final source in sources)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, source),
            child: Text(source.bookSourceName),
          ),
      ],
    ),
  );
  if (source == null || !context.mounted) return null;
  final matches = await showDialog<List<SearchBook>>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _CancellableShelfDialog<List<SearchBook>>(
      title: '正在搜索 ${source.bookSourceName}',
      run: (token) async {
        try {
          return await service.searchBook(
            source,
            book.name,
            cancelToken: token,
          );
        } catch (_) {
          if (context.mounted && !token.isCancelled) {
            _message(context, '搜索此书源失败');
          }
          return null;
        }
      },
    ),
  );
  if (matches == null || !context.mounted) return null;
  if (matches.isEmpty) {
    _message(context, '这个书源没有搜到结果');
    return null;
  }
  return showDialog<SearchBook>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('选择要验证的版本'),
      children: [
        for (final match in matches)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, match),
            child: Text(
              match.author.isEmpty
                  ? match.name
                  : '${match.name} · ${match.author}',
            ),
          ),
      ],
    ),
  );
}

class _CancellableShelfDialog<T> extends StatefulWidget {
  const _CancellableShelfDialog({required this.title, required this.run});

  final String title;
  final Future<T?> Function(CancelToken) run;

  @override
  State<_CancellableShelfDialog<T>> createState() =>
      _CancellableShelfDialogState<T>();
}

class _CancellableShelfDialogState<T>
    extends State<_CancellableShelfDialog<T>> {
  final _token = CancelToken();
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _verify();
  }

  Future<void> _verify() async {
    final result = await widget.run(_token);
    if (!mounted ||
        _token.isCancelled ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    _finished = true;
    Navigator.pop(context, result);
  }

  @override
  void dispose() {
    if (!_finished) _token.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      if (didPop && !_finished) _token.cancel();
    },
    child: AlertDialog(
      title: Text(widget.title),
      content: const LinearProgressIndicator(),
      actions: [
        TextButton(
          onPressed: () {
            _token.cancel();
            Navigator.pop(context);
          },
          child: const Text('取消'),
        ),
      ],
    ),
  );
}

List<_Pending> _pendingItems(SharedPreferences preferences) => [
  for (final entry
      in preferences.getStringList(_pendingKey) ?? const <String>[])
    _decodePending(entry),
];

_Pending _decodePending(String entry) {
  final json = jsonDecode(entry) as Map<String, dynamic>;
  return (
    book: Book.fromJson(json['book'] as Map<String, dynamic>),
    candidates: (json['candidates'] as List<dynamic>)
        .map(
          (item) => BookSourceCandidate.fromJson(item as Map<String, dynamic>),
        )
        .toList(),
  );
}

Future<bool> _persistPending(
  BuildContext context,
  Book book, {
  List<BookSourceCandidate> candidates = const [],
  bool remove = false,
}) async {
  try {
    final preferences = await SharedPreferences.getInstance();
    final existing = preferences.getStringList(_pendingKey) ?? <String>[];
    final updated = existing.where((entry) {
      final saved = _decodePending(entry).book;
      return saved.bookUrl != book.bookUrl || saved.origin != book.origin;
    }).toList();
    if (remove && updated.length == existing.length) return true;
    if (!remove) {
      updated.add(
        jsonEncode({
          'book': book.toJson(),
          'candidates': candidates
              .map((candidate) => candidate.toJson())
              .toList(),
        }),
      );
    }
    if (await preferences.setStringList(_pendingKey, updated)) return true;
  } catch (_) {
    // Surface the failed local write and leave the validation action available.
  }
  if (context.mounted) _message(context, '无法更新待查收藏，请重试');
  return false;
}

void _message(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<void> showPendingShelf(
  BuildContext context, {
  Future<void> Function(Book)? onVerified,
}) async {
  final preferences = await SharedPreferences.getInstance();
  if (!context.mounted) return;
  await Navigator.of(context).push<void>(
    MaterialPageRoute(
      builder: (_) =>
          _PendingShelfPage(preferences: preferences, onVerified: onVerified),
    ),
  );
}

class _PendingShelfPage extends StatefulWidget {
  const _PendingShelfPage({required this.preferences, this.onVerified});

  final SharedPreferences preferences;
  final Future<void> Function(Book)? onVerified;

  @override
  State<_PendingShelfPage> createState() => _PendingShelfPageState();
}

class _PendingShelfPageState extends State<_PendingShelfPage> {
  Future<void> _retry(_Pending item) async {
    final provider = _createProvider(context)..prepareBookForShelf(item.book);
    try {
      await addDetailBookToShelf(
        context,
        provider,
        pendingBook: item.book,
        candidates: item.candidates,
      );
      final verified = provider.book;
      if (provider.isInBookshelf && verified != null) {
        await widget.onVerified?.call(verified);
      }
    } finally {
      provider.dispose();
      if (mounted) setState(() {});
    }
  }

  Future<void> _remove(_Pending item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('移除待查收藏'),
        content: Text('确定要移除「${item.book.name}」的待查收藏吗？不会删除书架中的书籍。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('取消')),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error),
            child: const Text('移除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    if (await _persistPending(context, item.book, remove: true) && mounted) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _pendingItems(widget.preferences);
    return Scaffold(
      appBar: AppBar(title: const Text('收藏待查')),
      body: items.isEmpty
          ? const Center(child: Text('暂无待查收藏'))
          : ListView.builder(
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                return ListTile(
                  title: Text(item.book.name),
                  subtitle: Text(
                    item.book.originName.isEmpty
                        ? item.book.origin
                        : item.book.originName,
                  ),
                  onTap: () => _retry(item),
                  trailing: PopupMenuButton<bool>(
                    tooltip: '操作：${item.book.name}',
                    onSelected: (retry) async {
                      if (retry) {
                        await _retry(item);
                      } else {
                        await _remove(item);
                      }
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: true, child: Text('重新验证并加入书架')),
                      PopupMenuItem(value: false, child: Text('移除收藏')),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
