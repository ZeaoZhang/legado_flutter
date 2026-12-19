import 'package:json_annotation/json_annotation.dart';

part 'general_settings.g.dart';

/// General application settings
@JsonSerializable(explicitToJson: true)
class GeneralSettings {
  /// Show unread badge on bookshelf
  final bool showUnread;

  /// Show last update time
  final bool showLastUpdateTime;

  /// Show wait up count
  final bool showWaitUpCount;

  /// Show discovery tab
  final bool showDiscovery;

  /// Show RSS tab
  final bool showRSS;

  /// Auto refresh book updates
  final bool autoRefreshBook;

  /// Enable review mode (debug only)
  final bool enableReview;

  /// Thread count for parallel operations
  final int threadCount;

  /// Enable read record
  final bool enableReadRecord;

  /// Bookshelf layout style (0: grid, 1: list)
  final int bookshelfLayout;

  /// Book group display style
  final int bookGroupStyle;

  /// Bookshelf sort mode
  final int bookshelfSort;

  /// Show bookshelf fast scroller
  final bool showBookshelfFastScroller;

  /// Default home page (bookshelf, discovery, etc)
  final String defaultHomePage;

  /// Saved tab position
  final int saveTabPosition;

  /// Chinese converter type (0: none, 1: simplified, 2: traditional)
  final int chineseConverterType;

  /// Open book info by clicking title
  final bool openBookInfoByClickTitle;

  /// Show add to shelf alert
  final bool showAddToShelfAlert;

  /// Auto update subscriptions
  final bool autoUpdateSubscription;

  /// Subscription update interval in minutes
  final int subscriptionUpdateInterval;

  const GeneralSettings({
    this.showUnread = true,
    this.showLastUpdateTime = false,
    this.showWaitUpCount = false,
    this.showDiscovery = true,
    this.showRSS = true,
    this.autoRefreshBook = false,
    this.enableReview = false,
    this.threadCount = 16,
    this.enableReadRecord = true,
    this.bookshelfLayout = 0,
    this.bookGroupStyle = 0,
    this.bookshelfSort = 0,
    this.showBookshelfFastScroller = false,
    this.defaultHomePage = 'bookshelf',
    this.saveTabPosition = 0,
    this.chineseConverterType = 0,
    this.openBookInfoByClickTitle = true,
    this.showAddToShelfAlert = true,
    this.autoUpdateSubscription = true,
    this.subscriptionUpdateInterval = 60,
  });

  factory GeneralSettings.fromJson(Map<String, dynamic> json) =>
      _$GeneralSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$GeneralSettingsToJson(this);

  GeneralSettings copyWith({
    bool? showUnread,
    bool? showLastUpdateTime,
    bool? showWaitUpCount,
    bool? showDiscovery,
    bool? showRSS,
    bool? autoRefreshBook,
    bool? enableReview,
    int? threadCount,
    bool? enableReadRecord,
    int? bookshelfLayout,
    int? bookGroupStyle,
    int? bookshelfSort,
    bool? showBookshelfFastScroller,
    String? defaultHomePage,
    int? saveTabPosition,
    int? chineseConverterType,
    bool? openBookInfoByClickTitle,
    bool? showAddToShelfAlert,
    bool? autoUpdateSubscription,
    int? subscriptionUpdateInterval,
  }) {
    return GeneralSettings(
      showUnread: showUnread ?? this.showUnread,
      showLastUpdateTime: showLastUpdateTime ?? this.showLastUpdateTime,
      showWaitUpCount: showWaitUpCount ?? this.showWaitUpCount,
      showDiscovery: showDiscovery ?? this.showDiscovery,
      showRSS: showRSS ?? this.showRSS,
      autoRefreshBook: autoRefreshBook ?? this.autoRefreshBook,
      enableReview: enableReview ?? this.enableReview,
      threadCount: threadCount ?? this.threadCount,
      enableReadRecord: enableReadRecord ?? this.enableReadRecord,
      bookshelfLayout: bookshelfLayout ?? this.bookshelfLayout,
      bookGroupStyle: bookGroupStyle ?? this.bookGroupStyle,
      bookshelfSort: bookshelfSort ?? this.bookshelfSort,
      showBookshelfFastScroller:
          showBookshelfFastScroller ?? this.showBookshelfFastScroller,
      defaultHomePage: defaultHomePage ?? this.defaultHomePage,
      saveTabPosition: saveTabPosition ?? this.saveTabPosition,
      chineseConverterType: chineseConverterType ?? this.chineseConverterType,
      openBookInfoByClickTitle:
          openBookInfoByClickTitle ?? this.openBookInfoByClickTitle,
      showAddToShelfAlert: showAddToShelfAlert ?? this.showAddToShelfAlert,
      autoUpdateSubscription:
          autoUpdateSubscription ?? this.autoUpdateSubscription,
      subscriptionUpdateInterval:
          subscriptionUpdateInterval ?? this.subscriptionUpdateInterval,
    );
  }
}
