import 'dart:io';

import 'package:flutter/material.dart';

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
      return Image.network(
        trimmed,
        width: size,
        height: size,
        fit: BoxFit.cover,
        errorBuilder: (context, error, stackTrace) => fallback,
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
