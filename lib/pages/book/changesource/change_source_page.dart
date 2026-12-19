import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/book/changesource/widgets/change_source_panel.dart';
import 'package:legado_ios/providers/change_source_provider.dart';

/// 书源切换页面
class ChangeSourcePage extends StatelessWidget {
  const ChangeSourcePage({super.key, required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final backgroundColor = theme.scaffoldBackgroundColor;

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
        toolbarHeight: MediaQuery.textScalerOf(context).scale(22) + MediaQuery.textScalerOf(context).scale(14) + 20,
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
          child: ChangeSourcePanel(
            book: book,
            hideCurrentSourceResult: true,
            onSourceChanged: (newBook) async {
              if (context.mounted) {
                Navigator.of(context).pop(newBook);
              }
            },
          ),
        ),
      ),
    );
  }
}
