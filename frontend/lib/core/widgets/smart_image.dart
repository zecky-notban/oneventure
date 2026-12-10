import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Displays a network image that fades in when loaded and degrades to a themed
/// placeholder when offline or the URL is unreachable.
///
/// Image URLs from the API are backend paths (`/media/images/4`); they are
/// resolved against the configured API base here, so every card and gallery
/// shows the same listing image.
class SmartImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final Color baseColor;
  final IconData fallbackIcon;
  final Map<String, String>? headers;

  /// Decode budget for small cards. It lowers memory without changing the
  /// requested file, and is ignored when null.
  final int? cacheWidth;

  const SmartImage({
    super.key,
    this.url,
    this.fit = BoxFit.cover,
    this.baseColor = AppColors.surfaceAlt,
    this.fallbackIcon = Icons.landscape_rounded,
    this.headers,
    this.cacheWidth,
  });

  @override
  Widget build(BuildContext context) {
    final link = ApiClient.resolveMediaUrl(url);
    if (link.isEmpty) return _fallback(null);

    return Image.network(
      link,
      fit: fit,
      headers: headers,
      cacheWidth: cacheWidth,
      frameBuilder: (context, child, frame, wasSync) => wasSync
          ? child
          : AnimatedOpacity(
              opacity: frame == null ? 0 : 1,
              duration: AppDuration.med,
              child: child,
            ),
      errorBuilder: (_, _, _) => _fallback(null),
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _fallback(child),
    );
  }

  Widget _fallback(Widget? child) {
    final stack = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            baseColor,
            baseColor.withValues(alpha: 0.7),
            AppColors.background,
          ],
        ),
      ),
      child: Center(
        child: Icon(
          fallbackIcon,
          color: AppColors.textFaint.withValues(alpha: 0.45),
          size: 34,
        ),
      ),
    );
    return child == null
        ? stack
        : Stack(fit: StackFit.expand, children: [stack, child]);
  }
}
