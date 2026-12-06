import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/providers/database_providers.dart';
import '../../../core/utils/signed_photo_url_cache.dart';
import '../../../data/datasources/remote/scan_api_source.dart';

/// Widget untuk menampilkan foto daun hasil pemindaian.
/// Prioritas resolusi sumber foto:
/// 1. Berkas lokal di memori HP (File system path) jika masih ada.
/// 2. Private Cloudinary URL (`/image/private/`) via `GET /api/scans/{id}/image-url` + cache in-memory.
/// 3. Public / Legacy Cloudinary `upload` URL atau HTTP/HTTPS lain via `Image.network`.
/// 4. Legacy PHP relative path `/api/scans/{id}/image` via `fetchScanImageBytes`.
/// 5. Aset bundel aplikasi (`assets/...`) atau placeholder default.
class ScannedLeafImage extends StatelessWidget {
  const ScannedLeafImage({
    super.key,
    this.scanId,
    this.userId,
    this.cloudImageUrl,
    this.localPath,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.borderRadius,
    this.isHealthy = true,
    this.fallbackAsset = 'assets/images/tomato_plant.png',
    this.fallbackWidget,
    this.authenticatedBytesLoader,
    this.signedUrlLoader,
    this.signedUrlCache,
    this.privateImageBuilder,
  });

  final String? scanId;
  final String? userId;
  final String? cloudImageUrl;
  final String? localPath;
  final double? width;
  final double? height;
  final BoxFit fit;
  final BorderRadius? borderRadius;
  final bool isHealthy;
  final String fallbackAsset;
  final Widget? fallbackWidget;
  final Future<Uint8List> Function(String scanId)? authenticatedBytesLoader;
  final Future<ScanImageUrlResult> Function(String scanId)? signedUrlLoader;
  final SignedPhotoUrlCache? signedUrlCache;
  final Widget Function(
    BuildContext context,
    String signedUrl,
    VoidCallback onImageError,
  )? privateImageBuilder;

  static bool isPrivateCloudinaryUrl(String url) {
    final trimmed = url.trim();
    return (trimmed.startsWith('https://res.cloudinary.com/') ||
            trimmed.startsWith('http://res.cloudinary.com/')) &&
        trimmed.contains('/image/private/');
  }

  static String? extractLegacyPhpScanId(String url) {
    final match = RegExp(r'^/api/scans/([^/]+)/image/?$').firstMatch(url.trim());
    if (match == null) return null;
    return Uri.decodeComponent(match.group(1)!);
  }

  Widget _buildFallback() {
    if (fallbackWidget != null) {
      return fallbackWidget!;
    }

    if (isHealthy) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(6),
          child: Image.asset(
            fallbackAsset,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => const Icon(
              Icons.eco_rounded,
              color: Color(0xFF2E7D32),
              size: 28,
            ),
          ),
        ),
      );
    }

    return const Center(
      child: Icon(
        Icons.eco_rounded,
        color: Color(0xFFD32F2F),
        size: 28,
      ),
    );
  }

  Widget _buildNetworkImage(BuildContext context, String url) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;

    return Image.network(
      url,
      width: width,
      height: height,
      fit: fit,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Container(
          width: width,
          height: height,
          color: colorScheme.surfaceContainerHigh,
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colorScheme.primary,
              ),
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) => _buildFallback(),
    );
  }

  Widget _buildAuthenticatedPhpImage(BuildContext context, String scanId) {
    Future<Uint8List> loadBytes() {
      if (authenticatedBytesLoader != null) {
        return authenticatedBytesLoader!(scanId);
      }
      final container = ProviderScope.containerOf(context, listen: false);
      return container.read(scanApiSourceProvider).fetchScanImageBytes(scanId);
    }

    return FutureBuilder<Uint8List>(
      future: loadBytes(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return Container(
            width: width,
            height: height,
            color: Theme.of(context).colorScheme.surfaceContainerHigh,
            child: const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final bytes = snapshot.data;
        if (snapshot.hasError || bytes == null || bytes.isEmpty) {
          return _buildFallback();
        }
        return Image.memory(
          bytes,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (context, error, stackTrace) => _buildFallback(),
        );
      },
    );
  }

  Widget _buildCloudOrAssetOrFallback(BuildContext context) {
    final cloud = cloudImageUrl?.trim();
    if (cloud != null && cloud.isNotEmpty) {
      if (isPrivateCloudinaryUrl(cloud)) {
        final effectiveScanId = scanId?.trim();
        if (effectiveScanId == null || effectiveScanId.isEmpty) {
          return _buildFallback();
        }
        return _PrivateCloudinaryImage(
          scanId: effectiveScanId,
          userId: userId,
          width: width,
          height: height,
          fit: fit,
          fallback: _buildFallback(),
          signedUrlLoader: signedUrlLoader,
          signedUrlCache: signedUrlCache,
          privateImageBuilder: privateImageBuilder,
        );
      }
      if (cloud.startsWith('http://') || cloud.startsWith('https://')) {
        return _buildNetworkImage(context, cloud);
      }
      final legacyScanId = extractLegacyPhpScanId(cloud);
      if (legacyScanId != null) {
        return _buildAuthenticatedPhpImage(context, legacyScanId);
      }
    }

    final path = localPath?.trim();
    if (path != null && path.isNotEmpty) {
      if (path.startsWith('http://') || path.startsWith('https://')) {
        return _buildNetworkImage(context, path);
      }
      if (path.startsWith('assets/')) {
        return Image.asset(
          path,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (context, error, stackTrace) => _buildFallback(),
        );
      }
    }

    return _buildFallback();
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    final path = localPath?.trim();

    // Prioritaskan berkas lokal yang masih ada di perangkat (instan & aman saat offline/pending),
    // lalu fallback ke private Cloudinary / public cloud URL / legacy PHP / aset / placeholder.
    if (path != null &&
        path.isNotEmpty &&
        !path.startsWith('http://') &&
        !path.startsWith('https://') &&
        !path.startsWith('assets/')) {
      final file = File(path);
      if (file.existsSync()) {
        content = Image.file(
          file,
          width: width,
          height: height,
          fit: fit,
          errorBuilder: (context, error, stackTrace) =>
              _buildCloudOrAssetOrFallback(context),
        );
      } else {
        content = _buildCloudOrAssetOrFallback(context);
      }
    } else {
      content = _buildCloudOrAssetOrFallback(context);
    }

    if (borderRadius != null) {
      return ClipRRect(
        borderRadius: borderRadius!,
        child: content,
      );
    }

    return content;
  }
}

class _PrivateCloudinaryImage extends StatefulWidget {
  const _PrivateCloudinaryImage({
    required this.scanId,
    required this.userId,
    required this.width,
    required this.height,
    required this.fit,
    required this.fallback,
    required this.signedUrlLoader,
    required this.signedUrlCache,
    required this.privateImageBuilder,
  });

  final String scanId;
  final String? userId;
  final double? width;
  final double? height;
  final BoxFit fit;
  final Widget fallback;
  final Future<ScanImageUrlResult> Function(String scanId)? signedUrlLoader;
  final SignedPhotoUrlCache? signedUrlCache;
  final Widget Function(
    BuildContext context,
    String signedUrl,
    VoidCallback onImageError,
  )? privateImageBuilder;

  @override
  State<_PrivateCloudinaryImage> createState() =>
      _PrivateCloudinaryImageState();
}

class _PrivateCloudinaryImageState extends State<_PrivateCloudinaryImage> {
  String? _resolvedUrl;
  bool _isLoading = true;
  bool _hasError = false;
  bool _retriedAfterError = false;

  @override
  void initState() {
    super.initState();
    _loadSignedUrl(forceRefresh: false);
  }

  @override
  void didUpdateWidget(covariant _PrivateCloudinaryImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scanId != widget.scanId ||
        oldWidget.userId != widget.userId) {
      _retriedAfterError = false;
      _loadSignedUrl(forceRefresh: false);
    }
  }

  ProviderContainer? _maybeContainer() {
    try {
      return ProviderScope.containerOf(context, listen: false);
    } catch (_) {
      return null;
    }
  }

  String _resolveUserId() {
    final explicit = widget.userId?.trim();
    if (explicit != null && explicit.isNotEmpty) {
      return explicit;
    }
    final container = _maybeContainer();
    if (container != null) {
      return container.read(currentUserIdProvider);
    }
    return 'user-local';
  }

  SignedPhotoUrlCache _resolveCache() {
    if (widget.signedUrlCache != null) {
      return widget.signedUrlCache!;
    }
    final container = _maybeContainer();
    if (container != null) {
      return container.read(signedPhotoUrlCacheProvider);
    }
    return SignedPhotoUrlCache.instance;
  }

  Future<ScanImageUrlResult> _fetchSignedUrl() {
    if (widget.signedUrlLoader != null) {
      return widget.signedUrlLoader!(widget.scanId);
    }
    final container = ProviderScope.containerOf(context, listen: false);
    return container.read(scanApiSourceProvider).getScanImageUrl(widget.scanId);
  }

  Future<void> _loadSignedUrl({required bool forceRefresh}) async {
    setState(() {
      _isLoading = true;
      _hasError = false;
    });

    final userId = _resolveUserId();
    final cache = _resolveCache();

    try {
      final result = await cache.getOrFetch(
        userId: userId,
        scanId: widget.scanId,
        fetcher: _fetchSignedUrl,
        forceRefresh: forceRefresh,
      );
      if (!mounted) return;
      if (result.imageUrl.trim().isEmpty) {
        setState(() {
          _isLoading = false;
          _hasError = true;
        });
        return;
      }
      setState(() {
        _resolvedUrl = result.imageUrl.trim();
        _isLoading = false;
        _hasError = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _hasError = true;
      });
    }
  }

  void _handleImageLoadError() {
    if (_retriedAfterError) {
      if (!mounted) return;
      setState(() {
        _hasError = true;
      });
      return;
    }

    _retriedAfterError = true;
    final userId = _resolveUserId();
    _resolveCache().invalidate(userId, widget.scanId);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _loadSignedUrl(forceRefresh: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return Container(
        width: widget.width,
        height: widget.height,
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: const Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    final url = _resolvedUrl;
    if (_hasError || url == null || url.isEmpty) {
      return widget.fallback;
    }

    if (widget.privateImageBuilder != null) {
      return widget.privateImageBuilder!(
        context,
        url,
        _handleImageLoadError,
      );
    }

    final colorScheme = Theme.of(context).colorScheme;
    return Image.network(
      url,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      loadingBuilder: (context, child, loadingProgress) {
        if (loadingProgress == null) return child;
        return Container(
          width: widget.width,
          height: widget.height,
          color: colorScheme.surfaceContainerHigh,
          child: Center(
            child: SizedBox(
              width: 22,
              height: 22,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: colorScheme.primary,
              ),
            ),
          ),
        );
      },
      errorBuilder: (context, error, stackTrace) {
        if (!_retriedAfterError) {
          _handleImageLoadError();
          return Container(
            width: widget.width,
            height: widget.height,
            color: colorScheme.surfaceContainerHigh,
            child: const Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        return widget.fallback;
      },
    );
  }
}
