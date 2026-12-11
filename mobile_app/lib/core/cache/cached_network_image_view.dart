import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import 'persistent_image_cache.dart';

/// Widget gambar jaringan yang menggunakan [PersistentImageCache] sebagai penyimpanan
/// lokal persisten sehingga gambar tetap tampil saat offline.
class CachedNetworkImageView extends StatefulWidget {
  const CachedNetworkImageView({
    super.key,
    required this.imageUrl,
    this.cacheKeyUrl,
    this.cache,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.fallbackBuilder,
    this.loadingBuilder,
  });

  final String imageUrl;
  final String? cacheKeyUrl;
  final PersistentImageCache? cache;
  final double? width;
  final double? height;
  final BoxFit fit;
  final WidgetBuilder? fallbackBuilder;
  final WidgetBuilder? loadingBuilder;

  @override
  State<CachedNetworkImageView> createState() => _CachedNetworkImageViewState();
}

class _CachedNetworkImageViewState extends State<CachedNetworkImageView> {
  PersistentImageCache get _cache =>
      widget.cache ?? PersistentImageCache.instance;

  String get _effectiveKeyUrl => widget.cacheKeyUrl ?? widget.imageUrl;

  File? _file;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _resolveImage();
  }

  @override
  void didUpdateWidget(covariant CachedNetworkImageView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl ||
        oldWidget.cacheKeyUrl != widget.cacheKeyUrl) {
      _resolveImage();
    }
  }

  void _resolveImage() {
    final syncHit = _cache.getCachedFileSync(_effectiveKeyUrl);
    if (syncHit != null) {
      _file = syncHit;
      _loading = false;
      _failed = false;
      return;
    }

    _file = null;
    _loading = true;
    _failed = false;
    unawaited(_loadAsync());
  }

  Future<void> _loadAsync() async {
    final requestedKey = _effectiveKeyUrl;
    final file = await _cache.getOrFetch(
      requestedKey,
      downloadUrl: widget.imageUrl,
    );
    if (!mounted || requestedKey != _effectiveKeyUrl) return;
    setState(() {
      _file = file;
      _loading = false;
      _failed = file == null;
    });
  }

  Widget _buildFallback(BuildContext context) {
    return widget.fallbackBuilder?.call(context) ?? const SizedBox.shrink();
  }

  @override
  Widget build(BuildContext context) {
    if (_file != null) {
      return Image.file(
        _file!,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        errorBuilder: (context, error, stackTrace) {
          unawaited(_cache.evict(_effectiveKeyUrl));
          return _buildFallback(context);
        },
      );
    }

    if (_loading) {
      return widget.loadingBuilder?.call(context) ?? _buildFallback(context);
    }

    if (_failed) {
      return _buildFallback(context);
    }

    return _buildFallback(context);
  }
}
