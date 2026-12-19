import 'package:flutter/material.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/pages/welcome/local_reading_sample.dart';
import 'package:legado_ios/providers/bookshelf_provider.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/file/txt_parser.dart';
import 'package:legado_ios/utils/app_router.dart';
import 'package:provider/provider.dart';

Future<void> importAndReadBook(BuildContext context) async {
  final shelf = context.read<BookshelfProvider>();
  final book = await context.goToImport();
  if (!context.mounted) return;
  await shelf.loadBooks();
  if (book != null && context.mounted) context.goToMediaReader(book);
}

Future<Book> prepareLocalReadingSample(BuildContext context) async {
  final shelf = context.read<BookshelfProvider>();
  final book = await LocalReadingSample(
    context.read<BookRepository>(),
    context.read<ChapterRepository>(),
    context.read<TxtParser>(),
  ).open();
  if (context.mounted) await shelf.loadBooks();
  return book;
}
