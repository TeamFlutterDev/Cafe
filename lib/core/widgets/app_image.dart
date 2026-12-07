import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Whether [url] points to a bundled Flutter asset rather than a remote URL.
bool isAssetImagePath(String? url) {
  if (url == null) return false;
  final trimmed = url.trim();
  return trimmed.startsWith('assets/') || trimmed.startsWith('asset://');
}

/// Normalizes an asset path by removing any optional `asset://` prefix.
String normalizeAssetImagePath(String url) {
  final trimmed = url.trim();
  return trimmed.startsWith('asset://') ? trimmed.substring(8) : trimmed;
}

/// Resolves an [ImageProvider] from either a bundled asset path or network URL.
ImageProvider? appImageProvider(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final trimmed = url.trim();
  if (isAssetImagePath(trimmed)) {
    return AssetImage(normalizeAssetImagePath(trimmed));
  }
  return NetworkImage(trimmed);
}

/// Renders an item, variant, or profile image from either a bundled asset
/// (`assets/...`) or a remote HTTP/HTTPS URL, with uniform error fallback.
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.memCacheWidth,
    this.maxWidthDiskCache,
    this.fadeInDuration = const Duration(milliseconds: 200),
    this.fadeOutDuration = const Duration(milliseconds: 100),
    this.placeholder,
  });

  final String? url;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? memCacheWidth;
  final int? maxWidthDiskCache;
  final Duration fadeInDuration;
  final Duration fadeOutDuration;
  final WidgetBuilder? placeholder;

  @override
  Widget build(BuildContext context) {
    final trimmed = url?.trim();
    if (trimmed == null || trimmed.isEmpty) return fallback;

    if (isAssetImagePath(trimmed)) {
      return Image.asset(
        normalizeAssetImagePath(trimmed),
        width: width,
        height: height,
        fit: fit,
        cacheWidth: memCacheWidth,
        errorBuilder: (_, _, _) => fallback,
      );
    }

    return CachedNetworkImage(
      imageUrl: trimmed,
      width: width,
      height: height,
      fit: fit,
      memCacheWidth: memCacheWidth,
      maxWidthDiskCache: maxWidthDiskCache,
      fadeInDuration: fadeInDuration,
      fadeOutDuration: fadeOutDuration,
      placeholder: placeholder != null ? (ctx, _) => placeholder!(ctx) : null,
      errorWidget: (_, _, _) => fallback,
    );
  }
}
