// Core-Up custom vector artwork, drawn with CustomPainter.
// Every shape here is original geometry authored for Core-Up; no third-party
// images. Painters are cheap (no saveLayer, no blur) so they are safe in lists.
import 'dart:math' as math;

import 'package:flutter/material.dart';

// ───────────────────────────── Brand mark ─────────────────────────────

/// Core-Up logo: rounded badge, an upward chevron ("Up") over two stacked
/// core bars. Scales cleanly from 20 px (nav) to 160 px (splash).
class CoreUpMark extends StatelessWidget {
  const CoreUpMark({super.key, this.size = 48});
  final double size;
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Biểu tượng Core-Up',
    image: true,
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: const _MarkPainter(),
      ),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 100;
    final rect = Rect.fromLTWH(0, 0, 100 * u, 100 * u);
    final badge = RRect.fromRectAndRadius(rect, Radius.circular(28 * u));
    canvas.drawRRect(
      badge,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff36a2ff), Color(0xff1468e6), Color(0xff0b3f9e)],
        ).createShader(rect),
    );
    // Soft inner highlight arc.
    canvas.drawArc(
      Rect.fromLTWH(-30 * u, -40 * u, 120 * u, 110 * u),
      0.15 * math.pi,
      0.55 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6 * u
        ..color = Colors.white.withValues(alpha: .10),
    );
    final white = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 9.5 * u
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      Path()
        ..moveTo(29 * u, 47 * u)
        ..lineTo(50 * u, 27 * u)
        ..lineTo(71 * u, 47 * u),
      white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(29 * u, 57 * u, 42 * u, 10 * u),
        Radius.circular(5 * u),
      ),
      Paint()..color = Colors.white,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(35 * u, 72 * u, 30 * u, 9 * u),
        Radius.circular(4.5 * u),
      ),
      Paint()..color = Colors.white.withValues(alpha: .62),
    );
  }

  @override
  bool shouldRepaint(covariant _MarkPainter oldDelegate) => false;
}

/// Official app logo (same artwork as the launcher icon), bundled in
/// assets/brand. Decoded at display size so it stays light in memory.
class CoreUpAppLogo extends StatelessWidget {
  const CoreUpAppLogo({super.key, this.size = 48});
  final double size;
  static const asset = 'assets/brand/coreup_launcher_icon_512.png';
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Logo Core-Up',
    image: true,
    child: ClipRRect(
      borderRadius: BorderRadius.circular(size * .225),
      child: Image.asset(
        asset,
        width: size,
        height: size,
        cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).round(),
        filterQuality: FilterQuality.medium,
        excludeFromSemantics: true,
        errorBuilder: (_, __, ___) => CoreUpMark(size: size),
      ),
    ),
  );
}

class CoreUpWordmark extends StatelessWidget {
  /// [appLogo] uses the official logo image; the splash keeps the vector mark.
  const CoreUpWordmark({
    super.key,
    this.markSize = 40,
    this.fontSize = 26,
    this.appLogo = false,
  });
  final double markSize, fontSize;
  final bool appLogo;
  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      appLogo ? CoreUpAppLogo(size: markSize) : CoreUpMark(size: markSize),
      SizedBox(width: markSize * .28),
      Text.rich(
        TextSpan(
          children: [
            const TextSpan(text: 'Core'),
            TextSpan(
              text: '-Up',
              style: TextStyle(color: Theme.of(context).colorScheme.primary),
            ),
          ],
        ),
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w900,
          letterSpacing: -.4,
        ),
      ),
    ],
  );
}

// ───────────────────────────── Illustrations ─────────────────────────────

enum CoreIllustration {
  levels,
  plan,
  progress,
  calendar,
  nutrition,
  recovery,
  checkIn,
  empty,
  offline,
  success,
  locked,
}

/// Flat spot illustrations for onboarding, empty states and Premium screens.
/// Colours come from the active theme so light/dark both look intentional.
class CoreUpIllustration extends StatelessWidget {
  const CoreUpIllustration(
    this.kind, {
    super.key,
    this.size = 180,
    this.semanticLabel,
  });
  final CoreIllustration kind;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final palette = _ArtPalette(
      primary: scheme.primary,
      secondary: scheme.secondary,
      surface: dark ? const Color(0xff1a2636) : Colors.white,
      line: dark ? const Color(0xff33445a) : const Color(0xffd4deec),
      muted: scheme.onSurfaceVariant,
      glow: scheme.primary.withValues(alpha: dark ? .16 : .10),
      accent: dark ? const Color(0xff2fc2b0) : const Color(0xff0b9c8b),
      warm: dark ? const Color(0xffffbe55) : const Color(0xffe39a1b),
      ink: dark ? const Color(0xff0c1420) : const Color(0xff17263d),
    );
    return Semantics(
      label: semanticLabel,
      image: semanticLabel != null,
      excludeSemantics: semanticLabel == null,
      child: RepaintBoundary(
        child: CustomPaint(
          size: Size.square(size),
          painter: _IllustrationPainter(kind, palette),
        ),
      ),
    );
  }
}

@immutable
class _ArtPalette {
  const _ArtPalette({
    required this.primary,
    required this.secondary,
    required this.surface,
    required this.line,
    required this.muted,
    required this.glow,
    required this.accent,
    required this.warm,
    required this.ink,
  });
  final Color primary, secondary, surface, line, muted, glow, accent, warm, ink;

  @override
  bool operator ==(Object other) =>
      other is _ArtPalette &&
      other.primary == primary &&
      other.surface == surface &&
      other.line == line;
  @override
  int get hashCode => Object.hash(primary, surface, line);
}

class _IllustrationPainter extends CustomPainter {
  _IllustrationPainter(this.kind, this.p);
  final CoreIllustration kind;
  final _ArtPalette p;
  late double u;

  Paint fill(Color c) => Paint()..color = c;
  Paint stroke(Color c, double w) => Paint()
    ..color = c
    ..style = PaintingStyle.stroke
    ..strokeWidth = w * u
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  Offset o(double x, double y) => Offset(x * u, y * u);
  Rect r(double x, double y, double w, double h) =>
      Rect.fromLTWH(x * u, y * u, w * u, h * u);
  RRect rr(double x, double y, double w, double h, double rad) =>
      RRect.fromRectAndRadius(r(x, y, w, h), Radius.circular(rad * u));

  @override
  void paint(Canvas canvas, Size size) {
    u = size.shortestSide / 200;
    // Shared backdrop: soft disc + orbit dots.
    canvas.drawCircle(o(100, 104), 86 * u, fill(p.glow));
    canvas.drawCircle(o(100, 104), 64 * u, fill(p.glow));
    for (final (x, y, s) in const [
      (26.0, 46.0, 3.0),
      (176.0, 60.0, 4.0),
      (166.0, 168.0, 3.0),
      (36.0, 160.0, 2.5),
    ]) {
      canvas.drawCircle(
        o(x, y),
        s * u,
        fill(p.secondary.withValues(alpha: .55)),
      );
    }
    switch (kind) {
      case CoreIllustration.levels:
        _levels(canvas);
      case CoreIllustration.plan:
        _plan(canvas);
      case CoreIllustration.progress:
        _progress(canvas);
      case CoreIllustration.calendar:
        _calendar(canvas);
      case CoreIllustration.nutrition:
        _nutrition(canvas);
      case CoreIllustration.recovery:
        _recovery(canvas);
      case CoreIllustration.checkIn:
        _checkIn(canvas);
      case CoreIllustration.empty:
        _empty(canvas);
      case CoreIllustration.offline:
        _offline(canvas);
      case CoreIllustration.success:
        _success(canvas);
      case CoreIllustration.locked:
        _locked(canvas);
    }
  }

  void _card(
    Canvas c,
    double x,
    double y,
    double w,
    double h, {
    double rad = 16,
  }) {
    c.drawRRect(rr(x, y + 4, w, h, rad), fill(p.ink.withValues(alpha: .12)));
    c.drawRRect(rr(x, y, w, h, rad), fill(p.surface));
    c.drawRRect(rr(x, y, w, h, rad), stroke(p.line, 1.5));
  }

  void _check(Canvas c, Offset center, double radius, Color color) {
    c.drawCircle(center, radius * u, fill(color));
    final s = radius * u;
    c.drawPath(
      Path()
        ..moveTo(center.dx - s * .45, center.dy + s * .02)
        ..lineTo(center.dx - s * .1, center.dy + s * .36)
        ..lineTo(center.dx + s * .48, center.dy - s * .3),
      Paint()
        ..color = Colors.white
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * .28
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  void _levels(Canvas c) {
    c.drawLine(o(34, 158), o(166, 158), stroke(p.line, 3));
    final bars = [
      (44.0, 120.0, p.secondary.withValues(alpha: .7)),
      (82.0, 92.0, p.secondary),
      (120.0, 60.0, p.primary),
    ];
    for (final (x, top, color) in bars) {
      c.drawRRect(rr(x, top, 32, 158 - top, 9), fill(color));
      c.drawRRect(
        rr(x + 6, top + 8, 20, 6, 3),
        fill(Colors.white.withValues(alpha: .35)),
      );
    }
    // Flag on the tallest step.
    c.drawLine(o(136, 60), o(136, 30), stroke(p.ink.withValues(alpha: .6), 3));
    c.drawPath(
      Path()
        ..moveTo(137 * u, 30 * u)
        ..lineTo(160 * u, 37 * u)
        ..lineTo(137 * u, 45 * u)
        ..close(),
      fill(p.warm),
    );
    // Rising chevrons.
    for (var i = 0; i < 3; i++) {
      final y = 132.0 - i * 9;
      c.drawPath(
        Path()
          ..moveTo(56 * u, (y + 6) * u)
          ..lineTo(60 * u, y * u)
          ..lineTo(64 * u, (y + 6) * u),
        stroke(Colors.white.withValues(alpha: .8), 2.4),
      );
    }
  }

  void _plan(Canvas c) {
    _card(c, 46, 40, 108, 128);
    c.drawRRect(rr(80, 32, 40, 16, 8), fill(p.primary));
    for (var i = 0; i < 4; i++) {
      final y = 66.0 + i * 24;
      final done = i < 2;
      if (done) {
        _check(c, o(66, y + 5), 7, p.accent);
      } else {
        c.drawCircle(o(66, y + 5), 7 * u, stroke(p.line, 2.4));
      }
      c.drawRRect(
        rr(80, y, i.isEven ? 56 : 44, 6, 3),
        fill(
          done
              ? p.muted.withValues(alpha: .45)
              : p.muted.withValues(alpha: .75),
        ),
      );
      c.drawRRect(rr(80, y + 9, 30, 4, 2), fill(p.line));
    }
    _check(c, o(150, 152), 15, p.primary);
  }

  void _progress(Canvas c) {
    _card(c, 30, 48, 140, 104);
    for (var i = 0; i < 3; i++) {
      c.drawLine(
        o(44, 76 + i * 22.0),
        o(156, 76 + i * 22.0),
        stroke(p.line, 1.2),
      );
    }
    final pts = [o(46, 128), o(72, 114), o(96, 120), o(122, 94), o(150, 74)];
    final area = Path()..moveTo(pts.first.dx, 140 * u);
    for (final pt in pts) {
      area.lineTo(pt.dx, pt.dy);
    }
    area
      ..lineTo(pts.last.dx, 140 * u)
      ..close();
    c.drawPath(area, fill(p.primary.withValues(alpha: .14)));
    final line = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final pt in pts.skip(1)) {
      line.lineTo(pt.dx, pt.dy);
    }
    c.drawPath(line, stroke(p.primary, 4));
    for (final pt in pts) {
      c.drawCircle(pt, 4.5 * u, fill(p.surface));
      c.drawCircle(pt, 4.5 * u, stroke(p.primary, 2.5));
    }
    _check(c, o(160, 52), 14, p.accent);
  }

  void _calendar(Canvas c) {
    _card(c, 36, 44, 128, 120);
    c.drawRRect(rr(36, 44, 128, 26, 16), fill(p.primary));
    c.drawRect(r(36, 58, 128, 12), fill(p.primary));
    for (final x in [62.0, 138.0]) {
      c.drawRRect(rr(x - 3, 36, 6, 16, 3), fill(p.ink.withValues(alpha: .55)));
    }
    const kinds = [0, 2, 1, 0, 2, 1, 3, 0, 2, 1, 0, 2, 1, 3, 0];
    for (var i = 0; i < kinds.length; i++) {
      final col = i % 5, row = i ~/ 5;
      final x = 48.0 + col * 22, y = 80.0 + row * 24;
      switch (kinds[i]) {
        case 1:
          c.drawRRect(rr(x, y, 16, 16, 5), fill(p.primary));
        case 2:
          c.drawRRect(
            rr(x, y, 16, 16, 5),
            fill(p.accent.withValues(alpha: .35)),
          );
        case 3:
          _check(c, o(x + 8, y + 8), 8, p.accent);
        default:
          c.drawRRect(rr(x, y, 16, 16, 5), stroke(p.line, 1.6));
      }
    }
  }

  void _nutrition(Canvas c) {
    // Leaves
    void leaf(Offset base, double angle, Color color) {
      c.save();
      c.translate(base.dx, base.dy);
      c.rotate(angle);
      c.drawPath(
        Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(14 * u, -16 * u, 0, -40 * u)
          ..quadraticBezierTo(-14 * u, -16 * u, 0, 0),
        fill(color),
      );
      c.drawLine(
        Offset.zero,
        Offset(0, -34 * u),
        stroke(Colors.white.withValues(alpha: .5), 1.4),
      );
      c.restore();
    }

    leaf(o(80, 100), -.6, p.accent);
    leaf(o(122, 100), .55, p.accent.withValues(alpha: .75));
    leaf(o(100, 96), 0, p.secondary);
    // Bowl
    final bowl = Path()
      ..moveTo(44 * u, 104 * u)
      ..lineTo(156 * u, 104 * u)
      ..quadraticBezierTo(152 * u, 158 * u, 100 * u, 160 * u)
      ..quadraticBezierTo(48 * u, 158 * u, 44 * u, 104 * u)
      ..close();
    c.drawPath(bowl, fill(p.primary));
    c.drawRRect(rr(40, 98, 120, 10, 5), fill(p.primary.withValues(alpha: .85)));
    c.drawPath(
      Path()
        ..moveTo(64 * u, 122 * u)
        ..quadraticBezierTo(100 * u, 136 * u, 136 * u, 122 * u),
      stroke(Colors.white.withValues(alpha: .3), 3),
    );
    c.drawRRect(rr(84, 160, 32, 8, 4), fill(p.primary.withValues(alpha: .7)));
    // Steam
    for (final x in [78.0, 100.0, 122.0]) {
      c.drawPath(
        Path()
          ..moveTo(x * u, 44 * u)
          ..cubicTo((x - 6) * u, 50 * u, (x + 6) * u, 56 * u, x * u, 64 * u),
        stroke(p.muted.withValues(alpha: .45), 2.4),
      );
    }
  }

  void _recovery(Canvas c) {
    // Crescent moon
    final moon = Path()
      ..addOval(Rect.fromCircle(center: o(92, 86), radius: 40 * u));
    final cut = Path()
      ..addOval(Rect.fromCircle(center: o(112, 72), radius: 34 * u));
    c.drawPath(Path.combine(PathOperation.difference, moon, cut), fill(p.warm));
    // Z's
    for (final (x, y, s) in const [(126.0, 54.0, 12.0), (146.0, 38.0, 9.0)]) {
      c.drawPath(
        Path()
          ..moveTo(x * u, y * u)
          ..lineTo((x + s) * u, y * u)
          ..lineTo(x * u, (y + s) * u)
          ..lineTo((x + s) * u, (y + s) * u),
        stroke(p.secondary, 2.6),
      );
    }
    // Calm heart-rate line
    _card(c, 34, 132, 132, 36, rad: 12);
    c.drawPath(
      Path()
        ..moveTo(46 * u, 150 * u)
        ..lineTo(78 * u, 150 * u)
        ..lineTo(86 * u, 140 * u)
        ..lineTo(94 * u, 158 * u)
        ..lineTo(102 * u, 150 * u)
        ..lineTo(154 * u, 150 * u),
      stroke(p.accent, 3),
    );
  }

  void _checkIn(Canvas c) {
    _card(c, 52, 40, 96, 126);
    c.drawRRect(rr(78, 32, 44, 18, 8), fill(p.secondary));
    final rows = [p.primary, p.accent, p.warm];
    for (var i = 0; i < 3; i++) {
      final y = 70.0 + i * 26;
      c.drawCircle(o(72, y + 4), 6 * u, fill(rows[i]));
      c.drawRRect(rr(84, y, 48, 7, 3.5), fill(p.muted.withValues(alpha: .55)));
      c.drawRRect(rr(84, y + 10, 30, 4, 2), fill(p.line));
    }
    // Heart badge
    final h = Path()
      ..moveTo(150 * u, 160 * u)
      ..cubicTo(126 * u, 144 * u, 128 * u, 124 * u, 142 * u, 124 * u)
      ..cubicTo(147 * u, 124 * u, 150 * u, 128 * u, 150 * u, 131 * u)
      ..cubicTo(150 * u, 128 * u, 153 * u, 124 * u, 158 * u, 124 * u)
      ..cubicTo(172 * u, 124 * u, 174 * u, 144 * u, 150 * u, 160 * u)
      ..close();
    c.drawPath(h, fill(const Color(0xffef5f6b)));
  }

  void _empty(Canvas c) {
    // Open tray
    c.drawPath(
      Path()
        ..moveTo(40 * u, 112 * u)
        ..lineTo(64 * u, 76 * u)
        ..lineTo(136 * u, 76 * u)
        ..lineTo(160 * u, 112 * u)
        ..close(),
      fill(p.line),
    );
    c.drawRRect(rr(40, 112, 120, 50, 12), fill(p.surface));
    c.drawRRect(rr(40, 112, 120, 50, 12), stroke(p.line, 2));
    c.drawRRect(rr(80, 124, 40, 10, 5), fill(p.muted.withValues(alpha: .35)));
    // Sparkles
    void spark(double x, double y, double s, Color color) {
      c.drawPath(
        Path()
          ..moveTo(x * u, (y - s) * u)
          ..quadraticBezierTo(x * u, y * u, (x + s) * u, y * u)
          ..quadraticBezierTo(x * u, y * u, x * u, (y + s) * u)
          ..quadraticBezierTo(x * u, y * u, (x - s) * u, y * u)
          ..quadraticBezierTo(x * u, y * u, x * u, (y - s) * u),
        fill(color),
      );
    }

    spark(100, 50, 12, p.secondary);
    spark(70, 56, 6, p.warm);
    spark(134, 58, 7, p.accent);
  }

  void _offline(Canvas c) {
    final cloud = Path()
      ..addOval(r(50, 82, 52, 52))
      ..addOval(r(82, 62, 64, 64))
      ..addRRect(rr(44, 102, 120, 40, 20));
    c.drawPath(cloud, fill(p.surface));
    c.drawPath(cloud, stroke(p.line, 2));
    c.drawLine(o(70, 150), o(140, 60), stroke(p.warm, 6));
    c.drawCircle(o(104, 118), 5 * u, fill(p.muted));
  }

  void _success(Canvas c) {
    // Ribbons
    c.drawPath(
      Path()
        ..moveTo(80 * u, 116 * u)
        ..lineTo(66 * u, 168 * u)
        ..lineTo(84 * u, 160 * u)
        ..lineTo(94 * u, 174 * u)
        ..lineTo(104 * u, 124 * u)
        ..close(),
      fill(p.primary),
    );
    c.drawPath(
      Path()
        ..moveTo(120 * u, 116 * u)
        ..lineTo(134 * u, 168 * u)
        ..lineTo(116 * u, 160 * u)
        ..lineTo(106 * u, 174 * u)
        ..lineTo(96 * u, 124 * u)
        ..close(),
      fill(p.secondary),
    );
    c.drawCircle(o(100, 88), 42 * u, fill(p.warm));
    c.drawCircle(
      o(100, 88),
      32 * u,
      stroke(Colors.white.withValues(alpha: .6), 3),
    );
    // Star
    final star = Path();
    for (var i = 0; i < 10; i++) {
      final radius = (i.isEven ? 18 : 8) * u;
      final a = -math.pi / 2 + i * math.pi / 5;
      final pt = Offset(
        100 * u + radius * math.cos(a),
        88 * u + radius * math.sin(a),
      );
      if (i == 0) {
        star.moveTo(pt.dx, pt.dy);
      } else {
        star.lineTo(pt.dx, pt.dy);
      }
    }
    star.close();
    c.drawPath(star, fill(Colors.white));
  }

  void _locked(Canvas c) {
    c.drawPath(
      Path()
        ..moveTo(76 * u, 96 * u)
        ..lineTo(76 * u, 76 * u)
        ..arcToPoint(o(124, 76), radius: Radius.circular(24 * u))
        ..lineTo(124 * u, 96 * u),
      stroke(p.muted, 10),
    );
    c.drawRRect(rr(58, 94, 84, 70, 18), fill(p.warm));
    c.drawRRect(
      rr(66, 102, 68, 6, 3),
      fill(Colors.white.withValues(alpha: .3)),
    );
    c.drawCircle(o(100, 126), 9 * u, fill(p.ink.withValues(alpha: .55)));
    c.drawRRect(rr(96, 128, 8, 18, 4), fill(p.ink.withValues(alpha: .55)));
  }

  @override
  bool shouldRepaint(covariant _IllustrationPainter old) =>
      old.kind != kind || old.p != p;
}

// ───────────────────────────── Food glyphs ─────────────────────────────

/// Simple ingredient icons keyed by the backend `IllustrativeFood.code`.
class FoodGlyph extends StatelessWidget {
  const FoodGlyph(this.code, {super.key, this.size = 44});
  final String code;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size.square(size),
        painter: _FoodPainter(
          code,
          Theme.of(context).brightness == Brightness.dark,
        ),
      ),
    ),
  );
}

class _FoodPainter extends CustomPainter {
  _FoodPainter(this.code, this.dark);
  final String code;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.shortestSide / 48;
    Offset o(double x, double y) => Offset(x * u, y * u);
    Paint f(int c) => Paint()..color = Color(c);
    Paint s(int c, double w) => Paint()
      ..color = Color(c)
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * u
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(
      o(24, 24),
      23 * u,
      Paint()
        ..color = (dark ? const Color(0xff1f2c3e) : const Color(0xffeef3fa)),
    );
    switch (code) {
      case 'rice':
        canvas.drawPath(
          Path()
            ..moveTo(9 * u, 25 * u)
            ..lineTo(39 * u, 25 * u)
            ..quadraticBezierTo(37 * u, 39 * u, 24 * u, 39 * u)
            ..quadraticBezierTo(11 * u, 39 * u, 9 * u, 25 * u),
          f(0xff3d8bfd),
        );
        canvas.drawOval(
          Rect.fromLTWH(11 * u, 16 * u, 26 * u, 14 * u),
          f(0xfffbfaf4),
        );
        for (final (x, y) in const [
          (17.0, 21.0),
          (23.0, 19.0),
          (29.0, 22.0),
          (21.0, 24.0),
          (27.0, 25.0),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(center: o(x, y), width: 3 * u, height: 1.8 * u),
            f(0xffd9d3c2),
          );
        }
      case 'sweet-potato':
        canvas.save();
        canvas.translate(24 * u, 25 * u);
        canvas.rotate(-.5);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 34 * u, height: 17 * u),
          f(0xff9b4f6e),
        );
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(-5 * u, -3 * u),
            width: 10 * u,
            height: 3 * u,
          ),
          f(0x33ffffff),
        );
        canvas.restore();
        canvas.drawLine(o(36, 13), o(40, 9), s(0xff4f9d58, 2.2));
      case 'lean-pork':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(9 * u, 15 * u, 30 * u, 20 * u),
            Radius.circular(9 * u),
          ),
          f(0xffe8857f),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(9 * u, 15 * u, 30 * u, 5 * u),
            Radius.circular(3 * u),
          ),
          f(0xfffbe3d6),
        );
        canvas.drawPath(
          Path()
            ..moveTo(15 * u, 27 * u)
            ..quadraticBezierTo(24 * u, 23 * u, 33 * u, 28 * u),
          s(0x55ffffff, 1.6),
        );
      case 'fish':
        canvas.drawPath(
          Path()
            ..moveTo(8 * u, 24 * u)
            ..quadraticBezierTo(20 * u, 11 * u, 33 * u, 24 * u)
            ..quadraticBezierTo(20 * u, 37 * u, 8 * u, 24 * u),
          f(0xff5aa6d6),
        );
        canvas.drawPath(
          Path()
            ..moveTo(32 * u, 24 * u)
            ..lineTo(41 * u, 16 * u)
            ..lineTo(40 * u, 32 * u)
            ..close(),
          f(0xff3f86b8),
        );
        canvas.drawCircle(o(14, 22), 1.8 * u, f(0xff17263d));
      case 'chicken':
        canvas.drawOval(
          Rect.fromLTWH(10 * u, 11 * u, 22 * u, 20 * u),
          f(0xffd9944a),
        );
        canvas.drawLine(o(28, 28), o(37, 37), s(0xfff3e6d0, 5));
        canvas.drawCircle(o(38, 36), 3 * u, f(0xfff3e6d0));
        canvas.drawCircle(o(36, 39), 3 * u, f(0xfff3e6d0));
      case 'tofu':
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(10 * u, 18 * u, 16 * u, 16 * u),
            Radius.circular(3 * u),
          ),
          f(0xfff4ead0),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(22 * u, 12 * u, 16 * u, 16 * u),
            Radius.circular(3 * u),
          ),
          f(0xffe9dcb8),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(10 * u, 18 * u, 16 * u, 16 * u),
            Radius.circular(3 * u),
          ),
          s(0x22000000, 1),
        );
      case 'mung-beans':
        for (final (x, y) in const [
          (17.0, 20.0),
          (25.0, 17.0),
          (32.0, 22.0),
          (20.0, 28.0),
          (28.0, 29.0),
          (24.0, 23.0),
          (14.0, 32.0),
          (33.0, 31.0),
        ]) {
          canvas.drawOval(
            Rect.fromCenter(center: o(x, y), width: 7 * u, height: 5.5 * u),
            f(0xff5fae4f),
          );
        }
      case 'bok-choy':
        canvas.drawPath(
          Path()
            ..moveTo(24 * u, 40 * u)
            ..quadraticBezierTo(10 * u, 26 * u, 18 * u, 9 * u)
            ..quadraticBezierTo(24 * u, 20 * u, 24 * u, 40 * u),
          f(0xff4fae5a),
        );
        canvas.drawPath(
          Path()
            ..moveTo(24 * u, 40 * u)
            ..quadraticBezierTo(38 * u, 26 * u, 30 * u, 9 * u)
            ..quadraticBezierTo(24 * u, 20 * u, 24 * u, 40 * u),
          f(0xff3d9649),
        );
        canvas.drawLine(o(24, 40), o(24, 22), s(0xffe7f3df, 4));
      case 'winter-melon':
        canvas.save();
        canvas.translate(24 * u, 24 * u);
        canvas.rotate(-.35);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 36 * u, height: 20 * u),
          f(0xff4c8f5a),
        );
        for (final x in const [-9.0, 0.0, 9.0]) {
          canvas.drawLine(
            Offset(x * u, -8 * u),
            Offset(x * u, 8 * u),
            s(0x55e8f5e2, 1.6),
          );
        }
        canvas.restore();
      case 'banana':
        canvas.drawPath(
          Path()
            ..moveTo(10 * u, 18 * u)
            ..quadraticBezierTo(16 * u, 40 * u, 39 * u, 30 * u)
            ..quadraticBezierTo(20 * u, 33 * u, 14 * u, 16 * u)
            ..close(),
          f(0xfff2c94c),
        );
        canvas.drawLine(o(11, 17), o(13, 13), s(0xff7a5b23, 2.4));
      case 'guava':
        canvas.drawCircle(o(24, 26), 14 * u, f(0xff8cc95a));
        canvas.drawCircle(o(20, 22), 4 * u, f(0x33ffffff));
        canvas.drawPath(
          Path()
            ..moveTo(25 * u, 12 * u)
            ..quadraticBezierTo(33 * u, 5 * u, 37 * u, 11 * u)
            ..quadraticBezierTo(30 * u, 15 * u, 25 * u, 12 * u),
          f(0xff3d9649),
        );
      case 'corn':
        canvas.save();
        canvas.translate(24 * u, 25 * u);
        canvas.rotate(.5);
        canvas.drawOval(
          Rect.fromCenter(center: Offset.zero, width: 13 * u, height: 32 * u),
          f(0xfff2c94c),
        );
        for (var row = -3; row <= 3; row++) {
          for (final col in const [-3.0, 0.0, 3.0]) {
            canvas.drawCircle(
              Offset(col * u, row * 4.0 * u),
              1.3 * u,
              f(0xffd9a826),
            );
          }
        }
        canvas.drawPath(
          Path()
            ..moveTo(-7 * u, 16 * u)
            ..quadraticBezierTo(-12 * u, 2 * u, -3 * u, -8 * u)
            ..lineTo(-1 * u, 14 * u)
            ..close(),
          f(0xff5fae4f),
        );
        canvas.drawPath(
          Path()
            ..moveTo(7 * u, 16 * u)
            ..quadraticBezierTo(12 * u, 2 * u, 3 * u, -8 * u)
            ..lineTo(1 * u, 14 * u)
            ..close(),
          f(0xff4c9a42),
        );
        canvas.restore();
      case 'oats':
        canvas.drawPath(
          Path()
            ..moveTo(9 * u, 26 * u)
            ..lineTo(39 * u, 26 * u)
            ..quadraticBezierTo(37 * u, 40 * u, 24 * u, 40 * u)
            ..quadraticBezierTo(11 * u, 40 * u, 9 * u, 26 * u),
          f(0xff8a6a4a),
        );
        for (final (x, y, a) in const [
          (15.0, 22.0, .3),
          (21.0, 20.0, -.4),
          (27.0, 21.0, .5),
          (33.0, 23.0, -.2),
          (18.0, 25.0, .9),
          (25.0, 25.0, -.8),
          (31.0, 26.0, .2),
        ]) {
          canvas.save();
          canvas.translate(x * u, y * u);
          canvas.rotate(a);
          canvas.drawOval(
            Rect.fromCenter(center: Offset.zero, width: 6 * u, height: 4 * u),
            f(0xffe9d3a6),
          );
          canvas.restore();
        }
      case 'beef':
        canvas.drawPath(
          Path()
            ..moveTo(10 * u, 22 * u)
            ..quadraticBezierTo(12 * u, 12 * u, 26 * u, 13 * u)
            ..quadraticBezierTo(40 * u, 14 * u, 38 * u, 26 * u)
            ..quadraticBezierTo(36 * u, 37 * u, 22 * u, 36 * u)
            ..quadraticBezierTo(9 * u, 34 * u, 10 * u, 22 * u),
          f(0xffb5473e),
        );
        canvas.drawPath(
          Path()
            ..moveTo(16 * u, 20 * u)
            ..quadraticBezierTo(24 * u, 26 * u, 33 * u, 22 * u),
          s(0xfff3d6cf, 2),
        );
        canvas.drawPath(
          Path()
            ..moveTo(15 * u, 29 * u)
            ..quadraticBezierTo(22 * u, 31 * u, 29 * u, 29 * u),
          s(0x99f3d6cf, 1.4),
        );
      case 'egg':
        canvas.drawOval(
          Rect.fromLTWH(13 * u, 9 * u, 22 * u, 29 * u),
          f(0xfffbf6ea),
        );
        canvas.drawOval(
          Rect.fromLTWH(13 * u, 9 * u, 22 * u, 29 * u),
          s(0x22000000, 1),
        );
        canvas.drawOval(
          Rect.fromLTWH(17 * u, 14 * u, 6 * u, 9 * u),
          f(0x88ffffff),
        );
      case 'carrot':
        canvas.drawPath(
          Path()
            ..moveTo(30 * u, 14 * u)
            ..lineTo(14 * u, 40 * u)
            ..lineTo(36 * u, 20 * u)
            ..close(),
          f(0xfff08a2c),
        );
        canvas.drawLine(o(24, 24), o(28, 25), s(0x66ffffff, 1.4));
        canvas.drawLine(o(20, 31), o(24, 32), s(0x66ffffff, 1.4));
        canvas.drawLine(o(33, 17), o(36, 8), s(0xff4fae5a, 2.6));
        canvas.drawLine(o(33, 17), o(41, 12), s(0xff4fae5a, 2.6));
        canvas.drawLine(o(33, 17), o(30, 9), s(0xff3d9649, 2.2));
      case 'orange':
        canvas.drawCircle(o(24, 26), 14 * u, f(0xfff59a23));
        canvas.drawCircle(o(19, 21), 3.5 * u, f(0x44ffffff));
        canvas.drawCircle(o(24, 12.5), 1.6 * u, f(0xff7a5b23));
        canvas.drawPath(
          Path()
            ..moveTo(25 * u, 12 * u)
            ..quadraticBezierTo(32 * u, 6 * u, 36 * u, 11 * u)
            ..quadraticBezierTo(30 * u, 14 * u, 25 * u, 12 * u),
          f(0xff3d9649),
        );
      case 'water':
        canvas.drawPath(
          Path()
            ..moveTo(14 * u, 10 * u)
            ..lineTo(34 * u, 10 * u)
            ..lineTo(31 * u, 39 * u)
            ..lineTo(17 * u, 39 * u)
            ..close(),
          f(0x3349a8ff),
        );
        canvas.drawPath(
          Path()
            ..moveTo(15.3 * u, 20 * u)
            ..lineTo(32.7 * u, 20 * u)
            ..lineTo(31 * u, 39 * u)
            ..lineTo(17 * u, 39 * u)
            ..close(),
          f(0xff49a8ff),
        );
        canvas.drawPath(
          Path()
            ..moveTo(14 * u, 10 * u)
            ..lineTo(34 * u, 10 * u)
            ..lineTo(31 * u, 39 * u)
            ..lineTo(17 * u, 39 * u)
            ..close(),
          s(0xff2f7fd0, 1.6),
        );
        canvas.drawLine(o(19, 24), o(20, 34), s(0x88ffffff, 1.6));
      case 'mustard-greens':
        for (final (dx, a, c) in const [
          (-6.0, -.45, 0xff3f9b4b),
          (6.0, .45, 0xff4fae5a),
          (0.0, 0.0, 0xff5fbf62),
        ]) {
          canvas.save();
          canvas.translate((24 + dx * .4) * u, 40 * u);
          canvas.rotate(a);
          canvas.drawPath(
            Path()
              ..moveTo(0, 0)
              ..cubicTo(-12 * u, -10 * u, -10 * u, -30 * u, 0, -32 * u)
              ..cubicTo(10 * u, -30 * u, 12 * u, -10 * u, 0, 0),
            f(c),
          );
          canvas.drawLine(Offset.zero, Offset(0, -26 * u), s(0xffe2f2d9, 1.8));
          canvas.restore();
        }
      default:
        canvas.drawPath(
          Path()
            ..moveTo(24 * u, 38 * u)
            ..quadraticBezierTo(8 * u, 22 * u, 24 * u, 10 * u)
            ..quadraticBezierTo(40 * u, 22 * u, 24 * u, 38 * u),
          f(0xff4fae5a),
        );
    }
  }

  @override
  bool shouldRepaint(covariant _FoodPainter old) =>
      old.code != code || old.dark != dark;
}

// ───────────────────────────── Day status glyph ─────────────────────────────

enum DayGlyph {
  workout,
  completed,
  rest,
  recovery,
  missed,
  rescheduled,
  unplanned,
}

/// Calendar day marker; shape (not only colour) differs per status for
/// colour-blind readability.
class DayStatusGlyph extends StatelessWidget {
  const DayStatusGlyph(
    this.glyph, {
    super.key,
    required this.color,
    this.size = 18,
  });
  final DayGlyph glyph;
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: CustomPaint(
      size: Size.square(size),
      painter: _DayPainter(glyph, color),
    ),
  );
}

class _DayPainter extends CustomPainter {
  _DayPainter(this.glyph, this.color);
  final DayGlyph glyph;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final c = Offset(s / 2, s / 2);
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * .14
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final solid = Paint()..color = color;
    switch (glyph) {
      case DayGlyph.workout:
        canvas.drawCircle(c, s * .42, solid);
        canvas.drawPath(
          Path()
            ..moveTo(s * .3, s * .58)
            ..lineTo(s * .5, s * .38)
            ..lineTo(s * .7, s * .58),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * .13
            ..strokeCap = StrokeCap.round,
        );
      case DayGlyph.completed:
        canvas.drawCircle(c, s * .42, solid);
        canvas.drawPath(
          Path()
            ..moveTo(s * .29, s * .5)
            ..lineTo(s * .44, s * .65)
            ..lineTo(s * .72, s * .36),
          Paint()
            ..color = Colors.white
            ..style = PaintingStyle.stroke
            ..strokeWidth = s * .13
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round,
        );
      case DayGlyph.rest:
        canvas.drawCircle(c, s * .36, line);
      case DayGlyph.recovery:
        canvas.drawPath(
          Path()
            ..moveTo(s * .5, s * .9)
            ..quadraticBezierTo(s * .08, s * .5, s * .5, s * .08)
            ..quadraticBezierTo(s * .92, s * .5, s * .5, s * .9),
          solid,
        );
      case DayGlyph.missed:
        canvas.drawCircle(c, s * .36, line);
        canvas.drawLine(
          Offset(s * .36, s * .36),
          Offset(s * .64, s * .64),
          line,
        );
        canvas.drawLine(
          Offset(s * .64, s * .36),
          Offset(s * .36, s * .64),
          line,
        );
      case DayGlyph.rescheduled:
        canvas.drawArc(
          Rect.fromCircle(center: c, radius: s * .34),
          -math.pi * .2,
          math.pi * 1.6,
          false,
          line,
        );
        canvas.drawPath(
          Path()
            ..moveTo(s * .72, s * .12)
            ..lineTo(s * .8, s * .34)
            ..lineTo(s * .58, s * .36),
          line,
        );
      case DayGlyph.unplanned:
        canvas.drawCircle(
          c,
          s * .12,
          Paint()..color = color.withValues(alpha: .6),
        );
    }
  }

  @override
  bool shouldRepaint(covariant _DayPainter old) =>
      old.glyph != glyph || old.color != color;
}

// ───────────────────────────── Level badge ─────────────────────────────

/// Shield badge with 1–3 chevrons for Beginner / Intermediate / Advanced.
class LevelBadge extends StatelessWidget {
  const LevelBadge(this.level, {super.key, this.size = 40});
  final String level;
  final double size;
  int get _rank => switch (level) {
    'Advanced' => 3,
    'Intermediate' => 2,
    _ => 1,
  };
  @override
  Widget build(BuildContext context) {
    final colors = switch (_rank) {
      3 => const [Color(0xffff9b52), Color(0xffd9541e)],
      2 => const [Color(0xff4fb4ff), Color(0xff1468e6)],
      _ => const [Color(0xff4fd1a5), Color(0xff15936c)],
    };
    return ExcludeSemantics(
      child: CustomPaint(
        size: Size(size, size * 1.12),
        painter: _ShieldPainter(_rank, colors),
      ),
    );
  }
}

class _ShieldPainter extends CustomPainter {
  _ShieldPainter(this.rank, this.colors);
  final int rank;
  final List<Color> colors;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final shield = Path()
      ..moveTo(w * .5, 0)
      ..lineTo(w * .95, h * .16)
      ..quadraticBezierTo(w * .95, h * .72, w * .5, h)
      ..quadraticBezierTo(w * .05, h * .72, w * .05, h * .16)
      ..close();
    canvas.drawPath(
      shield,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: colors,
        ).createShader(Offset.zero & size),
    );
    final chevron = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = w * .1
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final start =
        h *
        (rank == 1
            ? .5
            : rank == 2
            ? .42
            : .34);
    for (var i = 0; i < rank; i++) {
      final y = start + i * h * .16;
      canvas.drawPath(
        Path()
          ..moveTo(w * .3, y + h * .08)
          ..lineTo(w * .5, y - h * .04)
          ..lineTo(w * .7, y + h * .08),
        chevron,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ShieldPainter old) => old.rank != rank;
}

// ───────────────────────────── Progress ring ─────────────────────────────

/// Circular progress used by hold/rest timers and summaries. Value 0–1.
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.child,
    this.size = 200,
    this.strokeWidth = 12,
    this.color,
  });
  final double value;
  final Widget child;
  final double size, strokeWidth;
  final Color? color;
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: _RingPainter(
          value.clamp(0, 1).toDouble(),
          color ?? scheme.primary,
          scheme.outlineVariant,
          strokeWidth,
        ),
        child: Center(child: child),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track, this.width);
  final double value, width;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromCircle(
      center: size.center(Offset.zero),
      radius: size.shortestSide / 2 - width / 2,
    );
    canvas.drawArc(
      rect,
      0,
      math.pi * 2,
      false,
      Paint()
        ..color = track
        ..style = PaintingStyle.stroke
        ..strokeWidth = width,
    );
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      math.pi * 2 * value,
      false,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

// ───────────────────────────── Backdrop ─────────────────────────────

/// Subtle concentric arcs for hero cards. Draws nothing heavy; no layers.
class CoreBackdrop extends StatelessWidget {
  const CoreBackdrop({super.key, required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(painter: _BackdropPainter(color), size: Size.infinite),
  );
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 1.02, -size.height * .08);
    for (var i = 1; i <= 4; i++) {
      canvas.drawCircle(
        center,
        size.height * .32 * i,
        Paint()
          ..color = color.withValues(alpha: .10 - i * .018)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 14,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) => old.color != color;
}

// ───────────────────────────── Pointing hand ─────────────────────────────

/// Cartoon hand with an extended index finger (original Core-Up vector).
/// Points right by default; [mirror] points left. Decorative only.
class PointingHand extends StatelessWidget {
  const PointingHand({super.key, this.width = 56, this.mirror = false});
  final double width;
  final bool mirror;
  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: RepaintBoundary(
      child: CustomPaint(
        size: Size(width, width * .7),
        painter: _HandPainter(mirror, Theme.of(context).colorScheme.primary),
      ),
    ),
  );
}

class _HandPainter extends CustomPainter {
  _HandPainter(this.mirror, this.cuff);
  final bool mirror;
  final Color cuff;

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 100;
    if (mirror) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    RRect rr(double x, double y, double w, double h, double r) =>
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x * u, y * u, w * u, h * u),
          Radius.circular(r * u),
        );
    const skin = Color(0xffffc83d);
    const shade = Color(0xffe8a317);
    final outline = Paint()
      ..color = const Color(0xffb97a00)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4 * u
      ..strokeJoin = StrokeJoin.round;
    void part(RRect shape, Color color) {
      canvas.drawRRect(shape, Paint()..color = color);
      canvas.drawRRect(shape, outline);
    }

    // Soft drop shadow.
    canvas.drawRRect(
      rr(20, 30, 60, 30, 12),
      Paint()..color = Colors.black.withValues(alpha: .10),
    );
    // Sleeve cuff in Core-Up blue.
    part(rr(2, 18, 18, 40, 6), cuff);
    canvas.drawRRect(
      rr(6, 20, 4, 36, 2),
      Paint()..color = Colors.white.withValues(alpha: .3),
    );
    // Curled fingers under the index finger.
    part(rr(42, 34, 22, 11, 5.5), shade);
    part(rr(42, 43, 20, 10, 5), shade);
    part(rr(42, 51, 17, 9, 4.5), shade);
    // Palm.
    part(rr(17, 15, 34, 46, 14), skin);
    // Extended index finger.
    part(rr(40, 20, 56, 14, 7), skin);
    canvas.drawLine(
      Offset(84 * u, 23 * u),
      Offset(84 * u, 31 * u),
      Paint()
        ..color = const Color(0xffb97a00)
        ..strokeWidth = 1.6 * u
        ..strokeCap = StrokeCap.round,
    );
    // Thumb resting on top.
    part(rr(28, 9, 24, 13, 6.5), skin);
    // Highlight.
    canvas.drawRRect(
      rr(22, 20, 8, 16, 4),
      Paint()..color = Colors.white.withValues(alpha: .35),
    );
  }

  @override
  bool shouldRepaint(covariant _HandPainter old) =>
      old.mirror != mirror || old.cuff != cuff;
}
