import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/changesource/widgets/change_source_panel.dart';
import 'package:legado_ios/providers/change_source_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';

/// 书源切换页面
class ChangeSourcePage extends StatelessWidget {
  const ChangeSourcePage({
    super.key,
    required this.book,
    this.reader,
    this.onSourceChangeStarted,
  });

  final Book book;
  final ReadBookProvider? reader;
  final ValueChanged<Future<Book?>>? onSourceChangeStarted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = theme.scaffoldBackgroundColor;
    final activeReader = reader;
    Future<void> finish(Book newBook) async {
      if (context.mounted && ModalRoute.isCurrentOf(context) == true) {
        Navigator.of(context).pop(newBook);
      }
    }

    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        backgroundColor: backgroundColor,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: BackButton(
          key: const ValueKey('change-source-back'),
          onPressed: () {
            context.read<ChangeSourceProvider>().stopSearch();
            Navigator.of(context).maybePop();
          },
        ),
        toolbarHeight:
            MediaQuery.textScalerOf(context).scale(22) +
            MediaQuery.textScalerOf(context).scale(14) +
            20,
        title: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('更换书源'),
            Text(
              '${book.name} · ${book.author}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: activeReader == null
              ? ChangeSourcePanel(
                  book: book,
                  hideCurrentSourceResult: true,
                  onSourceChanged: finish,
                  onSourceChangeStarted: onSourceChangeStarted,
                )
              : ChangeSourcePanel.forReader(
                  // The reader owns the trial cache key; details use the public URL.
                  book: activeReader.currentBook ?? book,
                  reader: activeReader,
                  onSourceChanged: finish,
                  onSourceChangeStarted: onSourceChangeStarted,
                ),
        ),
      ),
    );
  }
}
