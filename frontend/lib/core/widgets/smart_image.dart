import 'package:flutter/material.dart';

import '../../data/api_client.dart';
import '../theme/app_colors.dart';
import '../theme/app_spacing.dart';

/// Network image that fades in and falls back to a themed placeholder; resolves backend media paths against the API base.
class SmartImage extends StatelessWidget {
  final String? url;
  final BoxFit fit;
  final IconData fallbackIcon;
  final Map<String, String>? headers;

  /// Decode width for small cards; lowers memory use without changing the file.
  final int? cacheWidth;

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
