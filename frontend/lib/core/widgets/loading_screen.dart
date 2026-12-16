import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_type.dart';

/// Branded startup screen shown while the session and data are restored.
///
/// The logo is drawn in code, so nothing needs to be loaded:
///
/// 1. The fist pops in and the finger rises.
/// 2. The arrow swoosh draws itself under the fist, over and over, which
///    doubles as the loading indicator.
/// 3. The oneVenture wordmark fades and slides up.
///
/// Purely presentational — [AuthGate] swaps it out once the app is ready, so
/// it never imposes a delay of its own.
class LoadingScreen extends StatefulWidget {
  const LoadingScreen({super.key});

  @override
  State<LoadingScreen> createState() => _LoadingScreenState();
}

class _LoadingScreenState extends State<LoadingScreen>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );

  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  late final Animation<double> _textFade = CurvedAnimation(
    parent: _intro,
    curve: const Interval(0.5, 1.0, curve: Curves.easeOut),
  );
  late final Animation<Offset> _textSlide = Tween<Offset>(
    begin: const Offset(0, 0.3),
    end: Offset.zero,
  ).animate(_textFade);

  Timer? _loopStart;

  @override
  void initState() {
    super.initState();
    _intro.forward();
    _loopStart = Timer(const Duration(milliseconds: 600), () {
      if (mounted) _loop.repeat();
    });
  }

  @override
  void dispose() {
    _loopStart?.cancel();
    _intro.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shortest = MediaQuery.sizeOf(context).shortestSide;
    final logoW = (shortest * 0.6).clamp(180.0, 360.0).toDouble();
    final logoH = logoW * LogoPainter.designH / LogoPainter.designW;
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final palette = context.appColors;

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                label: 'oneVenture loading',
                child: SizedBox(
                  width: logoW,
                  height: logoH,
                  child: AnimatedBuilder(
                    animation: Listenable.merge([_intro, _loop]),
                    builder: (_, _) {
                      if (reduceMotion) {
                        return CustomPaint(
                          painter: LogoPainter(
                            hand: 1,
                            swoosh: 1,
                            swooshOpacity: 1,
                            bob: 0,
                            palette: palette,
                          ),
                        );
                      }

                      final hand = _intro.value;
                      final p = _loop.value;

                      // Swoosh draws during the first 70% of each loop,
                      // holds, then fades out before restarting.
                      final draw = Curves.easeInOut
                          .transform((p / 0.7).clamp(0.0, 1.0).toDouble());
                      var opacity = p < 0.85 ? 1.0 : 1.0 - (p - 0.85) / 0.15;
                      opacity *= const Interval(0.4, 0.7).transform(hand);

                      // Gentle finger bob once the intro has finished.
                      final bob =
                          hand >= 1 ? math.sin(p * 2 * math.pi) * 2.5 : 0.0;

                      return CustomPaint(
                        painter: LogoPainter(
                          hand: hand,
                          swoosh: draw,
                          swooshOpacity: opacity.clamp(0.0, 1.0).toDouble(),
                          bob: bob,
                          palette: palette,
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FadeTransition(
                opacity:
                    reduceMotion ? const AlwaysStoppedAnimation(1.0) : _textFade,
                child: SlideTransition(
                  position: reduceMotion
                      ? const AlwaysStoppedAnimation(Offset.zero)
                      : _textSlide,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: 'one',
                          style: TextStyle(
                            color: palette.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        TextSpan(
                          text: 'Venture',
                          style: TextStyle(
                            color: palette.primary,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                    style: context.text.display.copyWith(
                      fontSize: (logoW * 0.19).clamp(34.0, 64.0).toDouble(),
                      letterSpacing: -0.5,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Draws the pointing-hand + arrow logo in a 240 x 250 design space
/// and scales it to whatever size it is given.
class LogoPainter extends CustomPainter {
  LogoPainter({
    required this.hand,
    required this.swoosh,
    required this.swooshOpacity,
    required this.bob,
    this.palette = const AppColors.light(),
  });

  /// 0..1 entrance progress for the fist and finger.
  final double hand;

  /// 0..1 how much of the swoosh is drawn.
  final double swoosh;

  /// 0..1 opacity of the swoosh and arrowhead.
  final double swooshOpacity;

  /// Vertical finger offset in design units.
  final double bob;

  /// Brand colours for the fist, swoosh and arrowhead; theme-aware so the
  /// splash matches the active edition.
  final AppColors palette;

  static const designW = 240.0;
  static const designH = 250.0;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / designW, size.height / designH);

    final fill = Paint()
      ..color = palette.primary
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final fistT =
        const Interval(0.0, 0.5, curve: Curves.easeOutBack).transform(hand);
    final fingerT =
        const Interval(0.2, 0.8, curve: Curves.easeOutBack).transform(hand);

    // Finger (drawn first so the fist overlaps its base).
    final fingerTop = 125 - 105 * fingerT + bob;
    canvas.drawRRect(
      RRect.fromLTRBR(106, fingerTop, 134, 130, const Radius.circular(14)),
      fill,
    );

    // Wrist, fist and thumb scale in from the bottom centre.
    canvas.save();
    canvas.translate(120, 205);
    canvas.scale(fistT.clamp(0.0, 1.3).toDouble());
    canvas.translate(-120, -205);

    canvas.drawRRect(
      RRect.fromLTRBR(94, 198, 146, 232, const Radius.circular(10)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromLTRBAndCorners(
        76,
        108,
        164,
        205,
        topLeft: const Radius.circular(22),
        topRight: const Radius.circular(22),
        bottomLeft: const Radius.circular(30),
        bottomRight: const Radius.circular(30),
      ),
      fill,
    );
    canvas.drawRRect(
      RRect.fromLTRBR(64, 138, 104, 178, const Radius.circular(18)),
      fill,
    );

    final line = Paint()
      ..color = palette.onPrimary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;

    canvas.drawPath(
      Path()
        ..moveTo(112, 120)
        ..quadraticBezierTo(112, 136, 100, 140),
      line,
    );
    canvas.drawPath(
      Path()
        ..moveTo(128, 120)
        ..quadraticBezierTo(128, 140, 142, 144),
      line,
    );
    canvas.drawPath(
      Path()
        ..moveTo(70, 152)
        ..quadraticBezierTo(90, 148, 106, 162),
      line,
    );
    canvas.drawPath(
      Path()
        ..moveTo(104, 216)
        ..quadraticBezierTo(120, 209, 136, 217),
      line,
    );
    canvas.restore();

    // Arrow swoosh, drawn on top with a white gap around it.
    if (swoosh > 0.001 && swooshOpacity > 0.001) {
      final full = Path()
        ..moveTo(24, 165)
        ..cubicTo(60, 245, 175, 245, 205, 112);
      final metric = full.computeMetrics().first;
      final length = metric.length * swoosh;
      final partial = metric.extractPath(0, length);

      canvas.saveLayer(
        const Rect.fromLTWH(0, 0, designW, designH),
        Paint()..color = Color.fromRGBO(255, 255, 255, swooshOpacity),
      );

      canvas.drawPath(
        partial,
        Paint()
          ..color = palette.onPrimary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 16
          ..strokeCap = StrokeCap.round,
      );
      canvas.drawPath(
        partial,
        Paint()
          ..shader = LinearGradient(
            colors: [
              palette.primaryDeep,
              palette.primary,
              palette.primarySoft,
            ],
          ).createShader(const Rect.fromLTWH(20, 110, 190, 140))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 9
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true,
      );

      // Arrowhead follows the end of the drawn line.
      final tangent = metric.getTangentForOffset(length);
      if (tangent != null) {
        final pos = tangent.position;
        final dir = tangent.vector;
        final normal = Offset(-dir.dy, dir.dx);
        final head = Path()
          ..moveTo(pos.dx + dir.dx * 18, pos.dy + dir.dy * 18)
          ..lineTo(pos.dx + normal.dx * 14 - dir.dx * 6,
              pos.dy + normal.dy * 14 - dir.dy * 6)
          ..lineTo(pos.dx - normal.dx * 14 - dir.dx * 6,
              pos.dy - normal.dy * 14 - dir.dy * 6)
          ..close();
        canvas.drawPath(
          head,
          Paint()
            ..color = palette.onPrimary
            ..style = PaintingStyle.stroke
            ..strokeWidth = 7
            ..strokeJoin = StrokeJoin.round,
        );
        canvas.drawPath(
          head,
          Paint()
            ..color = palette.primary
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
      }

      canvas.restore();
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(LogoPainter old) =>
      old.hand != hand ||
      old.swoosh != swoosh ||
      old.swooshOpacity != swooshOpacity ||
      old.bob != bob ||
      old.palette != palette;
}
