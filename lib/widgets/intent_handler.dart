import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:legado_ios/providers/app_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/services/file/file_import_service.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/utils/snackbar_route_observer.dart';
import 'package:legado_ios/utils/logger.dart';

class IntentHandler extends StatefulWidget {
  final Widget child;
  final GoRouter router;
  final Stream<Uri>? links;

  const IntentHandler({
    super.key,
    required this.child,
    required this.router,
    this.links,
  });

  @override
  State<IntentHandler> createState() => _IntentHandlerState();
}

class _IntentHandlerState extends State<IntentHandler> {
  late final StreamSubscription<Uri> _uriLinkSubscription;

  @override
  void initState() {
    super.initState();
    // app_links delivers initial and subsequent URLs on this stream.
    _uriLinkSubscription = (widget.links ?? AppLinks().uriLinkStream).listen(
      _handleSharedUrl,
      onError: (Object error) {
        AppLogger.instance.debug('uriLinkStream error: $error');
      },
    );
  }

  @override
  void dispose() {
    _uriLinkSubscription.cancel();
    super.dispose();
  }

  void _openBookshelf() {
    context.read<AppProvider>().setCurrentMainTabIndex(0);
    widget.router.go(AppRouter.home);
  }

  Future<void> _handleSharedUrl(Uri uri) async {
    if (!mounted) return;

    try {
      // This listener wraps MaterialApp, so its context has providers but is
      // not a descendant of GoRouter or ScaffoldMessenger.
      switch (uri.toString()) {
        case 'legado://bookshelf':
          _openBookshelf();
          break;
        case 'legado://read/last':
        case 'legado://read/aloud':
          final books = await context.read<BookRepository>().getRecentBooks(
            limit: 1,
          );
          if (!mounted) return;
          if (books.isNotEmpty) {
            widget.router.push(
              AppRouter.mediaReader,
              extra: {
                'book': books.first,
                'startReadAloud': uri.path == '/aloud',
              },
            );
          } else {
            _openBookshelf();
            globalScaffoldMessengerKey.currentState?.showSnackBar(
              const SnackBar(content: Text('没有找到最近阅读的书籍')),
            );
          }
          break;
        default:
          final service = context.read<ImportService>();
          globalScaffoldMessengerKey.currentState?.showSnackBar(
            SnackBar(content: Text('正在从URL导入: $uri')),
          );
          await service.importFromUrl(uri.toString());
          break;
      }
    } catch (e) {
      AppLogger.instance.debug('Error handling shared URL: $e');
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
