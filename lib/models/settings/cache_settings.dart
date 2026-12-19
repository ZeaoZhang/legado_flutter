import 'package:json_annotation/json_annotation.dart';

part 'cache_settings.g.dart';

/// Cache settings
@JsonSerializable(explicitToJson: true)
class CacheSettings {
  /// Pre-download chapter count
  final int preDownloadNum;

  /// Bitmap cache size (MB)
  final int bitmapCacheSize;

  /// Image retain number
  final int imageRetainNum;

  /// Manga pre-download number
  final int mangaPreDownloadNum;

  const CacheSettings({
    this.preDownloadNum = 10,
    this.bitmapCacheSize = 50,
    this.imageRetainNum = 0,
    this.mangaPreDownloadNum = 10,
  });

  factory CacheSettings.fromJson(Map<String, dynamic> json) =>
      _$CacheSettingsFromJson(json);

  Map<String, dynamic> toJson() => _$CacheSettingsToJson(this);

  CacheSettings copyWith({
    int? preDownloadNum,
    int? bitmapCacheSize,
    int? imageRetainNum,
    int? mangaPreDownloadNum,
  }) {
    return CacheSettings(
      preDownloadNum: preDownloadNum ?? this.preDownloadNum,
      bitmapCacheSize: bitmapCacheSize ?? this.bitmapCacheSize,
      imageRetainNum: imageRetainNum ?? this.imageRetainNum,
      mangaPreDownloadNum: mangaPreDownloadNum ?? this.mangaPreDownloadNum,
    );
  }
}
