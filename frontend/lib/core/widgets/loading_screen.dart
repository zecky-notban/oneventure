import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_type.dart';

/// Branded startup screen shown while the session and data are restored.
///
/// The logo mark pops in and then floats gently, the wordmark fades up, and a
/// thin bar shows that loading is in progress.
class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key});

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..forward();

  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  )..repeat();

  late final Animation<double> _pop = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.0, 0.7, curve: Curves.easeOutBack),
  );

  late final Animation<double> _textFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.5, 1.0, curve: Curves.easeOut),
  );

  @override
  void dispose() {
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    final logoW = (shortest * 0.6).clamp(180.0, 360.0).toDouble();
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final palette = context.appColors;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Colours taken from the logo artwork.
    final oneColor = isDark ? palette.textPrimary : const Color(0xFF1F3A8A);
    const ventureColor = Color(0xFF1482C5);
    const markColor = Color(0xFF2B5FE3);

    final mark = Image.asset(
      'assets/images/logo_mark.png',
      width: logoW * 0.85,
      filterQuality: FilterQuality.medium,
    );

    final wordmark = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: 'one',
            style: TextStyle(color: oneColor, fontWeight: FontWeight.w800),
          ),
          const TextSpan(
            text: 'Venture',
            style: TextStyle(color: ventureColor, fontWeight: FontWeight.w500),
          ),
        ],
      ),
      style: context.text.display.copyWith(
        fontSize: (logoW * 0.19).clamp(34.0, 64.0).toDouble(),
        letterSpacing: -0.5,
      ),
    );

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Semantics(
            label: 'oneVenture loading',
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (reduceMotion)
                  mark
                else
                  ScaleTransition(
                    scale: _pop,
                    alignment: Alignment.bottomCenter,
                    child: AnimatedBuilder(
                      animation: _loop,
                      child: mark,
                      builder: (_, child) => Transform.translate(
                        offset: Offset(
                          0,
                          math.sin(_loop.value * 2 * math.pi) * 4,
                        ),
                        child: child,
                      ),
                    ),
                  ),
                const SizedBox(height: 16),
                FadeTransition(
                  opacity: reduceMotion
                      ? const AlwaysStoppedAnimation(1.0)
                      : _textFade,
                  child: wordmark,
                ),
                const SizedBox(height: 24),
                SizedBox(
                  width: logoW * 0.4,
                  child: LinearProgressIndicator(
                    value: reduceMotion ? 1 : null,
                    minHeight: 3,
                    color: markColor,
                    backgroundColor: markColor.withValues(alpha: 0.15),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}