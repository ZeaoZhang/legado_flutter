import 'package:flutter_test/flutter_test.dart';
import 'package:legado_ios/exceptions/needs_login_exception.dart';
import 'package:legado_ios/models/book.dart';
import 'package:legado_ios/models/book_chapter.dart';
import 'package:legado_ios/providers/reader_provider.dart';
import 'package:legado_ios/repositories/bookmark_repository.dart';
import 'package:legado_ios/repositories/reading_stats_repository.dart';
import 'package:legado_ios/services/database/database_service.dart';
import 'package:legado_ios/services/device/brightness_control_service.dart';
import 'package:legado_ios/services/reading/book_reading_service.dart';
import 'package:legado_ios/services/reading/bookmark_service.dart';
import 'package:legado_ios/services/reading/read_config_manager.dart';
import 'package:legado_ios/services/replace/effective_replace_service.dart';
import 'package:legado_ios/services/tts/tts_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('缓存返回false时不污染整页阅读错误', () async {
    final provider = await _buildProvider(_CacheReadingService(result: false));

    expect(await provider.cacheChapter(0), isFalse);
    expect(provider.errorMessage, isNull);
    expect(provider.needsLoginException, isNull);
  });

  test('缓存成功由阅读服务更新章节状态', () async {
    final service = _CacheReadingService(result: true);
    final provider = await _buildProvider(service);

    expect(await provider.cacheChapter(0), isTrue);
    expect(service.chapters.single.isCached, isTrue);
    expect(provider.errorMessage, isNull);
  });

  test('缓存认证失败保留结构化登录状态', () async {
    final exception = NeedsLoginException(
      bookSourceName: '测试书源',
      bookSourceUrl: 'https://example.com',
      domain: 'example.com',
      cookieKey: 'session',
      message: '需要登录',
    );
    final provider = await _buildProvider(
      _CacheReadingService(result: false, error: exception),
    );

    expect(await provider.cacheChapter(0), isFalse);
    expect(provider.needsLoginException, same(exception));
    expect(provider.errorMessage, isNull);
  });
}

Future<ReadBookProvider> _buildProvider(
  BookReadingService readingService,
) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  final preferences = await SharedPreferences.getInstance();
  final database = DatabaseService.instance;
  return ReadBookProvider(
    readingStatsRepository: ReadingStatsRepository(databaseService: database),
    effectiveReplaceService: EffectiveReplaceService.instance,
    bookmarkService: BookmarkService(
      bookmarkRepository: BookmarkRepository(databaseService: database),
    ),
    configService: ReadConfigManager(sharedPreferences: preferences),
    brightnessService: _StubBrightnessService(),
    ttsService: TTSService(),
    readingService: readingService,
  );
}

class _CacheReadingService extends BookReadingService {
  _CacheReadingService({required this.result, this.error});

  final bool result;
  final Object? error;
  final Book _testBook = Book(bookUrl: 'https://example.com/book');
  final List<BookChapter> _testChapters = <BookChapter>[
    BookChapter(
      bookUrl: 'https://example.com/book',
      url: 'https://example.com/book/0',
      title: '第1章',
      index: 0,
    ),
  ];

  @override
  Book? get currentBook => _testBook;

  @override
  List<BookChapter> get chapters =>
      List<BookChapter>.unmodifiable(_testChapters);

  @override
  Future<bool> cacheChapterOnly(int chapterIndex) async {
    if (error case final error?) throw error;
    if (result) {
      _testChapters[chapterIndex] = _testChapters[chapterIndex].copyWith(
        isCached: true,
      );
    }
    return result;
  }
}

class _StubBrightnessService implements BrightnessControlService {
  @override
  Future<void> applyPreset(BrightnessPreset preset) async {}

  @override
  Future<double> getCurrentBrightness() async => 0.5;

  @override
  Future<double> getSystemBrightness() async => 0.5;

  @override
  Future<bool> hasApplicationBrightness() async => false;

  @override
  Future<void> resetBrightness() async {}

  @override
  Future<void> setBrightness(double brightness) async {}

  @override
  Future<void> smoothSetBrightness(
    double targetBrightness, {
    Duration? duration,
  }) async {}
}
