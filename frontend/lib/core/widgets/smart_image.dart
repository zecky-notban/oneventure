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
  final IconData fallbackIcon;
  final Map<String, String>? headers;

  /// Decode budget for small cards. It lowers memory without changing the
  /// requested file, and is ignored when null.
  final int? cacheWidth;

  /// Placeholder tint; resolved from the theme when null.
  final Color? baseColor;

  const SmartImage({
    super.key,
    this.url,
    this.fit = BoxFit.cover,
    this.baseColor,
    this.fallbackIcon = Icons.landscape_rounded,
    this.headers,
    this.cacheWidth,
  });

  @override
  Widget build(BuildContext context) {
    final link = ApiClient.resolveMediaUrl(url);
    if (link.isEmpty) return _fallback(context, null);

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
      errorBuilder: (_, _, _) => _fallback(context, null),
      loadingBuilder: (context, child, progress) =>
          progress == null ? child : _fallback(context, child),
    );
  }

  Widget _fallback(BuildContext context, Widget? child) {
    final baseColor = this.baseColor ?? context.appColors.surfaceAlt;
    final stack = DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            baseColor,
            baseColor.withValues(alpha: 0.7),
            context.appColors.background,
          ],
        ),
      ),
      child: Center(
        child: Icon(
          fallbackIcon,
          color: context.appColors.textFaint.withValues(alpha: 0.45),
          size: 34,
        ),
      ),
    );
    return child == null
        ? stack
        : Stack(fit: StackFit.expand, children: [stack, child]);
  }
}
