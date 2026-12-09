import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../local/app_bootstrap.dart';
import '../local/local_media_store.dart';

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

/// ImageProvider that loads `local-media://<id>?h=<hash>` images from the
/// Local mode SQLite cache or MySQL `media` table.
class LocalMediaImageProvider extends ImageProvider<LocalMediaImageProvider> {
  const LocalMediaImageProvider(this.url);

  final String url;

  @override
  Future<LocalMediaImageProvider> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture<LocalMediaImageProvider>(this);

  @override
  ImageStreamCompleter loadImage(
    LocalMediaImageProvider key,
    ImageDecoderCallback decode,
  ) => MultiFrameImageStreamCompleter(
    codec: _loadAsync(key, decode),
    scale: 1.0,
    debugLabel: key.url,
  );

  Future<ui.Codec> _loadAsync(
    LocalMediaImageProvider key,
    ImageDecoderCallback decode,
  ) async {
    final bytes = await LocalMediaStore.loadBytes(
      key.url,
      offlineDb: activeOfflineDb,
      localDb: activeLocalDb,
    );
    if (bytes == null || bytes.isEmpty) {
      throw StateError('Local media not found: ${key.url}');
    }
    final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
    return decode(buffer);
  }

  @override
  bool operator ==(Object other) =>
      other is LocalMediaImageProvider && other.url == url;

  @override
  int get hashCode => url.hashCode;
}

/// Resolves an [ImageProvider] from a bundled asset, `local-media://` entry,
/// or remote network URL.
ImageProvider? appImageProvider(String? url) {
  if (url == null || url.trim().isEmpty) return null;
  final trimmed = url.trim();
  if (isAssetImagePath(trimmed)) {
    return AssetImage(normalizeAssetImagePath(trimmed));
  }
  if (LocalMediaStore.isLocalMediaUrl(trimmed)) {
    return LocalMediaImageProvider(trimmed);
  }
  return NetworkImage(trimmed);
}

/// Renders an item, variant, or profile image from a bundled asset
/// (`assets/...`), Local mode `media` entry (`local-media://...`), or remote
/// HTTP/HTTPS URL, with uniform error fallback.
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

    if (LocalMediaStore.isLocalMediaUrl(trimmed)) {
      final provider = ResizeImage.resizeIfNeeded(
        memCacheWidth,
        null,
        LocalMediaImageProvider(trimmed),
      );
      return Image(
        image: provider,
        width: width,
        height: height,
        fit: fit,
        gaplessPlayback: true,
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
