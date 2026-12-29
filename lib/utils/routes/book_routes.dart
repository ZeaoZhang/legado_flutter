import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:legado_ios/widgets/common/ios_style_widgets.dart';
import 'package:legado_ios/utils/routes/route_constants.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/search_book.dart';
import 'package:legado_ios/models/bookmark.dart';
import 'package:legado_ios/pages/reader/reader_page.dart';
import 'package:legado_ios/pages/book/info/book_info_page.dart';
import 'package:legado_ios/pages/book/changesource/change_source_page.dart';
import 'package:legado_ios/pages/book/bookmark/bookmark_page.dart';
import 'package:legado_ios/pages/book/search/book_search_page.dart';
import 'package:legado_ios/pages/book/group/book_group_page.dart';
import 'package:legado_ios/pages/book/info/book_info_edit_page.dart';
import 'package:legado_ios/pages/book/cache/cache_list_page.dart';
import 'package:legado_ios/pages/book/cache/cache_detail_page.dart';
import 'package:legado_ios/pages/book/cache/cache_settings_page.dart';
import 'package:legado_ios/pages/book/audio/audio_reader_page.dart';
import 'package:legado_ios/pages/book/video/video_reader_page.dart';
import 'package:legado_ios/pages/book/media/media_reader_page.dart';
import 'package:legado_ios/pages/book/toc/toc_page.dart';
import 'package:legado_ios/pages/book/bookmark/bookmark_edit_page.dart';
import 'package:legado_ios/pages/book/toc/toc_search_page.dart';
import 'package:legado_ios/pages/book/search_content/search_content_page.dart';
import 'package:legado_ios/providers/toc_provider.dart';
import 'package:legado_ios/providers/reader_provider.dart';

Map<String, dynamic>? _toJsonMap(dynamic value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  if (value is Map) {
    return value.map((key, mapValue) => MapEntry(key.toString(), mapValue));
  }
  return null;
}

Book? _parseBook(dynamic value) {
  if (value is Book) {
    return value;
  }

  final map = _toJsonMap(value);
  if (map == null) {
    return null;
  }

  final nestedBook = map['book'] ?? map['bookInfo'];
  if (nestedBook != null && nestedBook != value) {
    return _parseBook(nestedBook);
  }

  try {
    return Book.fromJson(map);
  } catch (_) {
    return null;
  }
}

Bookmark? _parseBookmark(dynamic value) {
  if (value is Bookmark) {
    return value;
  }
  final map = _toJsonMap(value);
  if (map == null) return null;
  try {
    return Bookmark.fromJson(map);
  } catch (_) {
    return null;
  }
}

SearchBook? _parseSearchBook(dynamic value) {
  if (value is SearchBook) {
    return value;
  }
  final map = _toJsonMap(value);
  if (map == null) return null;
  try {
    return SearchBook.fromJson(map);
  } catch (_) {
    return null;
  }
}

Widget _buildMissingBookPage(String message) {
  return Scaffold(
    appBar: AppBar(title: const Text('书籍')),
    body: IOSEmptyState(icon: Icons.menu_book_outlined, title: message),
  );
}

/// 书籍相关路由
List<RouteBase> getBookRoutes() {
  return [
    GoRoute(
      path: AppRouter.reader,
      name: 'reader',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return ReaderPage(
          book: book,
          openLatest: _toJsonMap(state.extra)?['openLatest'] == true,
        );
      },
    ),
    GoRoute(
      path: AppRouter.reading,
      name: 'reading',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return ReaderPage(
          book: book,
          startReadAloud: _toJsonMap(state.extra)?['startReadAloud'] == true,
          onSourceChanged:
              _toJsonMap(state.extra)?['onSourceChanged']
                  as ValueChanged<Book>?,
        );
      },
    ),
    GoRoute(
      path: AppRouter.bookInfo,
      name: 'bookInfo',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return BookInfoPage.fromBook(
          book,
          reader: _toJsonMap(state.extra)?['reader'] as ReadBookProvider?,
          startReading: state.uri.queryParameters['read'] == '1',
        );
      },
    ),
    GoRoute(
      path: '/book/:bookUrl/change-source',
      name: 'changeSource',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数\n请从阅读页面跳转');
        }
        final extra = _toJsonMap(state.extra);
        return ChangeSourcePage(
          book: book,
          reader: extra?['reader'] as ReadBookProvider?,
          onSourceChangeStarted:
              extra?['onSourceChangeStarted'] as ValueChanged<Future<Book?>>?,
        );
      },
    ),
    GoRoute(
      path: AppRouter.bookmark,
      name: 'bookmark',
      builder: (context, state) {
        final extra = state.extra as Map<String, dynamic>?;
        return BookmarkPage(
          bookName: extra?['bookName'] as String?,
          bookAuthor: extra?['bookAuthor'] as String?,
        );
      },
    ),
    GoRoute(
      path: AppRouter.search,
      name: 'search',
      builder: (context, state) => const BookSearchPage(),
    ),
    GoRoute(
      path: AppRouter.bookGroup,
      name: 'bookGroup',
      builder: (context, state) => const BookGroupPage(),
    ),
    GoRoute(
      path: AppRouter.bookInfoEdit,
      name: 'bookInfoEdit',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return BookInfoEditPage(book: book);
      },
    ),
    GoRoute(
      path: AppRouter.cacheList,
      name: 'cacheList',
      builder: (context, state) => const CacheListPage(),
    ),
    GoRoute(
      path: AppRouter.cacheDetail,
      name: 'cacheDetail',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return CacheDetailPage(book: book);
      },
    ),
    GoRoute(
      path: AppRouter.cacheSettings,
      name: 'cacheSettings',
      builder: (context, state) => const CacheSettingsPage(),
    ),
    GoRoute(
      path: AppRouter.audioReader,
      name: 'audioReader',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少音频书籍参数');
        }
        return AudioReaderPage(book: book);
      },
    ),
    GoRoute(
      path: AppRouter.videoReader,
      name: 'videoReader',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少视频书籍参数');
        }
        return VideoReaderPage(book: book);
      },
    ),
    GoRoute(
      path: AppRouter.mediaReader,
      name: 'mediaReader',
      builder: (context, state) {
        final book = _parseBook(state.extra);
        if (book == null) {
          return _buildMissingBookPage('缺少书籍参数');
        }
        return MediaReaderPage(
          book: book,
          startReadAloud: _toJsonMap(state.extra)?['startReadAloud'] == true,
          onSourceChanged:
              _toJsonMap(state.extra)?['onSourceChanged']
                  as ValueChanged<Book>?,
        );
      },
    ),
    GoRoute(
      path: AppRouter.toc,
      name: 'toc',
      builder: (context, state) {
        final extra = _toJsonMap(state.extra);
        final book = _parseBook(extra?['book']);
        if (book == null) {
          return _buildMissingBookPage('缺少目录参数');
        }
        return TocPage(
          book: book,
          currentChapterIndex: extra?['currentChapterIndex'] as int?,
        );
      },
    ),
    GoRoute(
      path: AppRouter.bookmarkEdit,
      name: 'bookmarkEdit',
      builder: (context, state) {
        final bookmark = _parseBookmark(state.extra);
        if (bookmark == null) {
          return _buildMissingBookPage('缺少书签参数');
        }
        return BookmarkEditPage(bookmark: bookmark);
      },
    ),
    GoRoute(
      path: AppRouter.bookInfoFromSearch,
      name: 'bookInfoFromSearch',
      builder: (context, state) {
        final searchResult = _parseSearchBook(state.extra);
        if (searchResult == null) {
          return _buildMissingBookPage('缺少搜索书籍参数');
        }
        return BookInfoPage.fromSearchResult(
          searchResult,
          startReading: state.uri.queryParameters['read'] == '1',
        );
      },
    ),
    GoRoute(
      path: AppRouter.tocSearch,
      name: 'tocSearch',
      builder: (context, state) {
        final extra = _toJsonMap(state.extra);
        final book = _parseBook(extra?['book']);
        final provider = extra?['provider'];
        if (book == null || provider is! TocProvider) {
          return _buildMissingBookPage('缺少目录搜索参数');
        }
        return TocSearchPage(book: book, provider: provider);
      },
    ),
    GoRoute(
      path: AppRouter.searchContent,
      name: 'searchContent',
      builder: (context, state) {
        final extra = _toJsonMap(state.extra);
        final book = _parseBook(extra?['book']);
        if (book == null) {
          return _buildMissingBookPage('缺少内容搜索参数');
        }
        return SearchContentPage(
          book: book,
          initialKeyword: extra?['keyword'] as String?,
          reader: extra?['reader'] as ReadBookProvider?,
        );
      },
    ),
  ];
}
