import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../core/cache/cached_network_image_view.dart';
import '../../../core/cache/persistent_image_cache.dart';

bool isPlantNetworkImageUrl(String? imagePath) {
  if (imagePath == null || imagePath.trim().isEmpty) return false;
  final uri = Uri.tryParse(imagePath.trim());
  return uri != null &&
      uri.hasScheme &&
      (uri.scheme == 'http' || uri.scheme == 'https');
}

ImageProvider? resolvePlantImageProvider(String? imagePath) {
  if (imagePath == null || imagePath.trim().isEmpty) return null;
  final trimmed = imagePath.trim();
  if (isPlantNetworkImageUrl(trimmed)) {
    final cachedFile = PersistentImageCache.instance.getCachedFileSync(trimmed);
    if (cachedFile != null) {
      return FileImage(cachedFile);
    }
    unawaited(PersistentImageCache.instance.getOrFetch(trimmed));
    return NetworkImage(trimmed);
  }
  final file = File(trimmed);
  if (file.existsSync()) {
    return FileImage(file);
  }
  return null;
}

Widget buildPlantPhotoOrFallback({
  required String? imagePath,
  required double size,
  required Widget fallback,
}) {
  if (imagePath != null && imagePath.trim().isNotEmpty) {
    final trimmed = imagePath.trim();
    if (isPlantNetworkImageUrl(trimmed)) {
      return CachedNetworkImageView(
        imageUrl: trimmed,
        width: size,
        height: size,
        fit: BoxFit.cover,
        fallbackBuilder: (_) => fallback,
      );
    }
    final file = File(trimmed);
    if (file.existsSync()) {
      return Image.file(
        file,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => fallback,
      );
    }
  }
  return fallback;
}
