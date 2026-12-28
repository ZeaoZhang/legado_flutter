import 'dart:async';

import 'package:dio/dio.dart';
import 'package:legado_ios/exceptions/book_source_exception.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/models/book_source.dart';
import 'package:legado_ios/models/book_type.dart';
import 'package:legado_ios/repositories/book_repository.dart';
import 'package:legado_ios/repositories/book_source_repository.dart';
import 'package:legado_ios/repositories/chapter_repository.dart';
import 'package:legado_ios/services/book_source_service.dart';
import 'package:legado_ios/utils/logger.dart';
import 'package:legado_ios/utils/trial_book_url.dart';

enum VerifiedShelfStatus { added, existing, file, cancelled, failed }

typedef VerifiedShelfResult = ({
  VerifiedShelfStatus status,
  Book? book,
  String? error,
  BookSource? loginSource,
});

class VerifiedShelfService {
  VerifiedShelfService({
    required this.books,
    required this.chapters,
    required this.sources,
    required this.sourceService,
  });

  final BookRepository books;
  final ChapterRepository chapters;
  final BookSourceRepository sources;
  final BookSourceService sourceService;

  static final _activeUrls = <String>{};

  static VerifiedShelfResult _result(
    VerifiedShelfStatus status, {
    Book? book,
    String? error,
    BookSource? loginSource,
  }) => (status: status, book: book, error: error, loginSource: loginSource);

  Future<VerifiedShelfResult> add(
    Book book,
    CancelToken token, {
    Future<Book?>? pendingDetails,
  }) async {
    if (!_activeUrls.add(book.bookUrl)) {
      return _result(VerifiedShelfStatus.cancelled);
    }
    try {
      return await _add(book, token, pendingDetails);
    } finally {
      _activeUrls.remove(book.bookUrl);
    }
  }

  Future<VerifiedShelfResult> _add(
    Book book,
    CancelToken token,
    Future<Book?>? pendingDetails,
  ) async {
    void checkActive() {
      if (token.cancelError case final error?) throw error;
    }

    // Return promptly on cancellation even if a source finishes its request late.
    Future<T> whileActive<T>(Future<T> request) =>
        Future.any([request, token.whenCancel.then<T>((error) => throw error)]);

    BookSource? source;
    var writing = false;
    try {
      checkActive();
      final existing = await books.getBookByUrl(book.bookUrl);
      checkActive();
      if (existing != null) {
        return _existing(book, existing);
      }
      if (book.origin == 'local' ||
          BookType.isWebFile(book.type, book.origin)) {
        return _result(VerifiedShelfStatus.file);
      }

      final cached = book.totalChapterNum > 0
          ? await chapters.getChaptersByBookUrl(
              TrialBookUrl.scoped(book.bookUrl, book.origin),
              orderBy: 'index_num ASC',
            )
          : const <BookChapter>[];
      checkActive();
      final hasCompleteCache =
          cached.length == book.totalChapterNum &&
          cached.indexed.every((entry) => entry.$1 == entry.$2.index) &&
          cached.any(_isReadableEntry);
      List<BookChapter> directory;
      if (hasCompleteCache) {
        directory = cached;
      } else {
        source = await sources.getBookSourceByUrl(book.origin);
        checkActive();
        if (source == null) {
          return _result(VerifiedShelfStatus.failed, error: '书源不存在');
        }
        if ((book.tocUrl.isEmpty || book.tocUrl == book.bookUrl) &&
            source.ruleBookInfo?.tocUrl?.trim().isNotEmpty == true) {
          final details = await whileActive(
            pendingDetails ??
                sourceService.getBookInfo(
                  source,
                  book.bookUrl,
                  cancelToken: token,
                ),
          );
          checkActive();
          if (details != null) {
            book = book.copyWith(
              tocUrl: details.tocUrl,
              variable: details.variable ?? book.variable,
            );
          }
        }
        directory = await whileActive(
          sourceService.getChapterList(source, book, cancelToken: token),
        );
        checkActive();
        if (!directory.any(_isReadableEntry)) {
          return _result(VerifiedShelfStatus.failed, error: '书源未返回有效目录');
        }
      }
      directory = [
        for (final (index, chapter) in directory.indexed)
          chapter.copyWith(
            bookUrl: book.bookUrl,
            index: index,
            isCached: false,
            chapterSize: 0,
          ),
      ];
      final verified = book.copyWith(
        totalChapterNum: directory.length,
        latestChapterTitle: directory.lastWhere(_isReadableEntry).title,
        lastCheckTime: DateTime.now().millisecondsSinceEpoch,
      );
      writing = true;
      final collision = await books.insertVerifiedBook(
        verified,
        directory,
        chapters,
        checkActive: checkActive,
      );
      return collision == null
          ? _result(VerifiedShelfStatus.added, book: verified)
          : _existing(book, collision);
    } on NeedsLoginException catch (error) {
      if (token.isCancelled) return _result(VerifiedShelfStatus.cancelled);
      return _result(
        VerifiedShelfStatus.failed,
        error: error.userFriendlyMessage,
        loginSource: source?.bookSourceUrl == error.bookSourceUrl
            ? source
            : null,
      );
    } on BookSourceTimeoutException catch (_) {
      return token.isCancelled
          ? _result(VerifiedShelfStatus.cancelled)
          : _result(VerifiedShelfStatus.failed, error: '获取目录超时，请重试');
    } catch (error, stackTrace) {
      if (token.isCancelled ||
          error is DioException && CancelToken.isCancel(error)) {
        return _result(VerifiedShelfStatus.cancelled);
      }
      AppLogger.instance.error(
        'Verified shelf operation failed',
        error,
        stackTrace,
      );
      return _result(
        VerifiedShelfStatus.failed,
        error: writing ? '保存到书架失败，请重试' : '无法验证目录，请检查网络或书源后重试',
      );
    }
  }

  static VerifiedShelfResult _existing(Book requested, Book stored) =>
      requested.origin == stored.origin
      ? _result(VerifiedShelfStatus.existing, book: stored)
      : _result(
          VerifiedShelfStatus.failed,
          error: '同一书址的另一书源版本已在书架，请先更换书架中的书源',
        );

  static bool _isReadableEntry(BookChapter chapter) =>
      !chapter.isVolume &&
      chapter.title.trim().isNotEmpty &&
      chapter.url.trim().isNotEmpty;
}
