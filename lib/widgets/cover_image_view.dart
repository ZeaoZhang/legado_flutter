import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:legado_ios/services/file/file_service.dart';
import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:legado_ios/services/theme/theme_builder_service.dart';
import 'package:legado_ios/utils/url_option_parser.dart';

/// A custom cover image widget for displaying book covers
/// Ported from Android's CoverImageView component
///
/// Features:
/// - Automatic aspect ratio (book cover ratio)
/// - Loading placeholder
/// - Error handling with fallback
/// - Optional blur effect
/// - Memory caching
///
/// Usage:
/// ```dart
/// CoverImageView(
///   coverUrl: book.coverUrl,
///   bookName: book.name,
///   width: 120,
/// )
/// ```
class CoverImageView extends StatelessWidget {
  /// The URL of the cover image
  final String? coverUrl;

  /// The book name (used for fallback text)
  final String? bookName;

  /// The width of the cover (height is calculated from aspect ratio)
  final double? width;

  /// The height of the cover (if null, calculated from width and aspect ratio)
  final double? height;

  /// The aspect ratio (width / height). Default is book cover ratio (0.75)
  final double aspectRatio;

  /// Border radius for rounded corners
  final double borderRadius;

  /// Whether to show a blur effect
  final bool blur;

  /// Blur sigma value
  final double blurSigma;

  /// BoxFit for the image
  final BoxFit fit;

  /// Background color when no image is available
  final Color? backgroundColor;

  /// Text color for fallback text
  final Color? textColor;

  /// Size the in-memory decode to the laid-out cover in physical pixels.
  final bool decodeToConstraints;

  const CoverImageView({
    super.key,
    this.coverUrl,
    this.bookName,
    this.width,
    this.height,
    this.aspectRatio = 0.75, // Standard book cover ratio (3:4)
    this.borderRadius = 4,
    this.blur = false,
    this.blurSigma = 3.0,
    this.fit = BoxFit.cover,
    this.backgroundColor,
    this.textColor,
    this.decodeToConstraints = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    // Calculate dimensions
    final double? calculatedHeight;
    if (height != null) {
      calculatedHeight = height;
    } else if (width != null) {
      calculatedHeight = width! / aspectRatio;
    } else {
      calculatedHeight = null;
    }

    return Container(
      width: width,
      height: calculatedHeight,
      decoration: BoxDecoration(
        color: backgroundColor ?? colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      clipBehavior: Clip.antiAlias,
      child: coverUrl != null && coverUrl!.isNotEmpty
          ? _buildImage(context)
          : _buildPlaceholder(context),
    );
  }

  Widget _buildImage(BuildContext context) {
    if (!decodeToConstraints) return _buildCachedImage(context);

    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth == 0 || constraints.maxHeight == 0) {
          return const SizedBox.shrink();
        }
        return _buildCachedImage(
          context,
          cacheWidth: _decodeExtent(constraints.maxWidth, dpr),
          cacheHeight: _decodeExtent(constraints.maxHeight, dpr),
        );
      },
    );
  }

  // Cap each dimension so large/high-DPR tiles cannot request huge decodes.
  static int? _decodeExtent(double logicalExtent, double dpr) =>
      logicalExtent.isFinite
      ? (logicalExtent * dpr).clamp(1.0, 1024.0).ceil()
      : null;

  Widget _buildCachedImage(
    BuildContext context, {
    int? cacheWidth,
    int? cacheHeight,
  }) {
    final value = coverUrl!.trim();
    if (value.startsWith('data:image/')) {
      final data = value.length <= 8 * 1024 * 1024
          ? Uri.tryParse(value)?.data
          : null;
      if (data == null ||
          !data.isBase64 ||
          !const {
            'image/jpeg',
            'image/png',
            'image/webp',
            'image/gif',
          }.contains(data.mimeType)) {
        return _buildPlaceholder(context);
      }
      return Image.memory(
        data.contentAsBytes(),
        fit: fit,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        errorBuilder: (_, _, _) => _buildPlaceholder(context),
      );
    }
    if (!kIsWeb && !value.startsWith('http')) {
      return _FileCover(
        key: ValueKey(value),
        path: value,
        fit: fit,
        cacheWidth: cacheWidth,
        cacheHeight: cacheHeight,
        placeholder: _buildPlaceholder,
      );
    }
    // 解析 coverUrl，支持 Legado 的 `URL,{headers}` 格式
    final parsed = UrlOptionParser.parseUrlWithHeaders(coverUrl!);
    final imageUrl = parsed.url;
    final httpHeaders = parsed.headers;

    // 如果解析后的 URL 为空或无效，显示占位符
    if (imageUrl.isEmpty || !imageUrl.startsWith('http')) {
      return _buildPlaceholder(context);
    }

    final fallbackWidth = decodeToConstraints ? 120.0 : width ?? 120.0;
    final fallbackHeight = decodeToConstraints
        ? 180.0
        : height ?? (width == null ? 180.0 : width! / aspectRatio);

    return CachedNetworkImage(
      imageUrl: imageUrl,
      httpHeaders: httpHeaders,
      fit: fit,
      memCacheWidth: cacheWidth ?? fallbackWidth.toInt(),
      memCacheHeight: cacheHeight ?? fallbackHeight.toInt(),
      placeholder: (context, url) => _buildLoadingPlaceholder(context),
      errorWidget: (context, url, error) => _buildPlaceholder(context),
      // The custom builder receives the original provider, not the resized
      // image. Use the default builder for grid covers to keep the decode cap.
      imageBuilder: decodeToConstraints && !blur
          ? null
          : (context, imageProvider) {
              final provider = decodeToConstraints
                  ? ResizeImage.resizeIfNeeded(
                      cacheWidth ?? fallbackWidth.toInt(),
                      cacheHeight ?? fallbackHeight.toInt(),
                      imageProvider,
                    )
                  : imageProvider;
              final image = Image(image: provider, fit: fit);
              if (!blur) return image;
              return Stack(
                fit: StackFit.expand,
                children: [
                  image,
                  BackdropFilter(
                    filter: ColorFilter.mode(
                      Colors.black.withValues(alpha: 0.3),
                      BlendMode.darken,
                    ),
                    child: Container(color: Colors.transparent),
                  ),
                ],
              );
            },
    );
  }

  Widget _buildLoadingPlaceholder(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Container(
      color: colorScheme.surfaceContainerHighest,
      child: Center(
        child: SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            valueColor: AlwaysStoppedAnimation<Color>(
              colorScheme.primary.withValues(alpha: 0.5),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPlaceholder(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final name = bookName?.trim();
    final hasTitle = name != null && name.isNotEmpty;
    final title = hasTitle ? name : '无封面';
    // Keep the same jacket across search, library, failed downloads and relaunches.
    var seed = 0;
    for (final unit in title.codeUnits) {
      seed = (seed * 31 + unit) & 0x7fffffff;
    }
    seed ^= seed >> 16;
    final illustrated =
        hasTitle &&
        backgroundColor == null &&
        textColor == null &&
        !MediaQuery.highContrastOf(context);
    final pigment = _JacketPainter.inks[seed % _JacketPainter.inks.length];
    final dark = theme.brightness == Brightness.dark;
    final paper =
        backgroundColor ??
        (illustrated
            ? Color.lerp(colors.surface, pigment, dark ? 0.48 : 0.18)!
            : colors.surfaceContainerHighest);
    final ink =
        textColor ??
        ThemeBuilderService.surfaceForeground(
          illustrated
              ? Color.lerp(colors.onSurface, pigment, dark ? 0.08 : 0.48)!
              : colors.onSurface,
          [paper],
        );

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : 120.0;
        // Balance short CJK titles (4, 3+2, 3+3, 4+3, 4+4, 3+3+3).
        final typeSize = (width * 0.17).clamp(8.0, 26.0);
        final compactTitle = switch (title.length) {
          5 || 6 || 9 => true,
          _ => false,
        };
        return ColoredBox(
          color: paper,
          child: CustomPaint(
            painter: illustrated ? _JacketPainter(pigment, seed) : null,
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: width * (compactTitle ? 0.19 : 0.10),
              ),
              child: Align(
                alignment: illustrated
                    ? const Alignment(0, -0.38)
                    : Alignment.center,
                child: RichText(
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.10),
                  text: TextSpan(
                    text: title,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: typeSize,
                      fontWeight: FontWeight.w600,
                      height: 1.4,
                      color: ink,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Small cut-paper motifs anchored to the title, not the book's list index.
class _JacketPainter extends CustomPainter {
  const _JacketPainter(this.pigment, this.seed);

  static const inks = [
    Color(0xff375372),
    Color(0xff946045),
    Color(0xff5f606e),
    Color(0xff78536a),
    Color(0xff82602d),
    Color(0xff346665),
    Color(0xff85514a),
    Color(0xff4e684d),
  ];

  final Color pigment;
  final int seed;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final paint = Paint();
    final phase = ((seed >> 8) % 7) / 6;
    final x = w * (0.23 + 0.54 * phase);
    final motif = (seed >> 3) % 3;
    if (motif == 1) {
      // Two overlapping discs, clipped at the foot of the binding.
      canvas.drawCircle(
        Offset(x, h * 0.91),
        w * 0.32,
        paint..color = pigment.withValues(alpha: 0.42),
      );
      canvas.drawCircle(
        Offset(w - x, h * 1.14),
        w * 0.49,
        paint..color = pigment.withValues(alpha: 0.74),
      );
    } else {
      canvas.drawCircle(
        Offset(x, h * 0.72),
        w * 0.074,
        paint..color = pigment.withValues(alpha: 0.63),
      );
      for (final front in [false, true]) {
        final y = h * (front ? 0.87 : 0.79);
        final bend = (front ? -1 : 1) * h * (0.08 + 0.09 * phase);
        final ridge = Path()..moveTo(0, y - bend * 0.5);
        if (motif == 0) {
          ridge.cubicTo(
            w * 0.42,
            y - bend,
            w * 0.53,
            y + bend,
            w,
            y + bend * 0.24,
          );
        } else {
          ridge.lineTo(w, y + bend);
        }
        ridge
          ..lineTo(w, h)
          ..lineTo(0, h)
          ..close();
        canvas.drawPath(
          ridge,
          paint..color = pigment.withValues(alpha: front ? 0.75 : 0.32),
        );
      }
    }
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w * 0.046, h),
      paint..color = Colors.black.withValues(alpha: 0.075),
    );
  }

  @override
  bool shouldRepaint(_JacketPainter oldDelegate) =>
      seed != oldDelegate.seed || pigment != oldDelegate.pigment;
}

/// A cover image with shadow and elevation (for featured books)
class ElevatedCoverImage extends StatelessWidget {
  /// The URL of the cover image
  final String? coverUrl;

  /// The book name (used for fallback text)
  final String? bookName;

  /// The width of the cover
  final double? width;

  /// The height of the cover
  final double? height;

  /// The aspect ratio (width / height)
  final double aspectRatio;

  /// Border radius for rounded corners
  final double borderRadius;

  /// Elevation value
  final double elevation;

  const ElevatedCoverImage({
    super.key,
    this.coverUrl,
    this.bookName,
    this.width,
    this.height,
    this.aspectRatio = 0.75,
    this.borderRadius = 8,
    this.elevation = 4,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      elevation: elevation,
      borderRadius: BorderRadius.circular(borderRadius),
      child: CoverImageView(
        coverUrl: coverUrl,
        bookName: bookName,
        width: width,
        height: height,
        aspectRatio: aspectRatio,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// A cover image with a hero animation tag (for navigation transitions)
class HeroCoverImage extends StatelessWidget {
  /// The URL of the cover image
  final String? coverUrl;

  /// The book name (used for fallback text)
  final String? bookName;

  /// The hero tag for animation
  final String heroTag;

  /// The width of the cover
  final double? width;

  /// The height of the cover
  final double? height;

  /// The aspect ratio (width / height)
  final double aspectRatio;

  /// Border radius for rounded corners
  final double borderRadius;

  const HeroCoverImage({
    super.key,
    this.coverUrl,
    this.bookName,
    required this.heroTag,
    this.width,
    this.height,
    this.aspectRatio = 0.75,
    this.borderRadius = 4,
  });

  @override
  Widget build(BuildContext context) {
    return Hero(
      tag: heroTag,
      child: CoverImageView(
        coverUrl: coverUrl,
        bookName: bookName,
        width: width,
        height: height,
        aspectRatio: aspectRatio,
        borderRadius: borderRadius,
      ),
    );
  }
}

/// A cover image grid item for bookshelf grid layout
class CoverImageGridItem extends StatelessWidget {
  /// The URL of the cover image
  final String? coverUrl;

  /// The book name
  final String bookName;

  /// The author name
  final String? author;

  /// Unread chapter count
  final int unreadCount;

  /// Whether the book is being updated
  final bool isLoading;

  /// Callback when the item is tapped
  final VoidCallback? onTap;

  /// Callback when the item is long-pressed
  final VoidCallback? onLongPress;

  /// The width of the cover
  final double? width;

  const CoverImageGridItem({
    super.key,
    this.coverUrl,
    required this.bookName,
    this.author,
    this.unreadCount = 0,
    this.isLoading = false,
    this.onTap,
    this.onLongPress,
    this.width,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Cover with badges
          Expanded(
            child: Stack(
              children: [
                CoverImageView(
                  coverUrl: coverUrl,
                  bookName: bookName,
                  width: width,
                ),

                // Unread badge
                if (unreadCount > 0)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Container(
                      constraints: const BoxConstraints(
                        minWidth: 20,
                        minHeight: 20,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.error,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : unreadCount.toString(),
                        style: TextStyle(
                          color: theme.colorScheme.onError,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),

                // Loading indicator
                if (isLoading)
                  Positioned(
                    top: 0,
                    right: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: AlwaysStoppedAnimation<Color>(
                            theme.colorScheme.primary,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // Book name
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text(
              bookName,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w500,
              ),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

/// 跟随路径重建，避免滚动、进度和选中状态刷新时反复读取目录。
class _FileCover extends StatefulWidget {
  const _FileCover({
    super.key,
    required this.path,
    required this.fit,
    required this.cacheWidth,
    required this.cacheHeight,
    required this.placeholder,
  });

  final String path;
  final BoxFit fit;
  final int? cacheWidth;
  final int? cacheHeight;
  final WidgetBuilder placeholder;

  @override
  State<_FileCover> createState() => _FileCoverState();
}

class _FileCoverState extends State<_FileCover> {
  late final _file = FileService().existingCoverFile(widget.path);

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<File?>(
      future: _file,
      builder: (context, result) {
        final file = result.data;
        if (file == null) return widget.placeholder(context);
        return Image.file(
          file,
          fit: widget.fit,
          cacheWidth: widget.cacheWidth,
          cacheHeight: widget.cacheHeight,
          errorBuilder: (context, _, _) => widget.placeholder(context),
        );
      },
    );
  }
}
