import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// 机身上的环和四颗指示灯显示同一份剩余电量。待连接时只显示橙色闪电。
class PowerBankFigure extends StatelessWidget {
  const PowerBankFigure({super.key, this.level, this.size = 166});

  final int? level;
  final double size;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return RepaintBoundary(
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: (level ?? 0).clamp(0, 100) / 100),
          duration: const Duration(milliseconds: 550),
          curve: Curves.easeOutCubic,
          builder: (context, value, _) =>
              CustomPaint(painter: _PowerBankPainter(level == null ? null : value, dark)),
        ),
      ),
    );
  }
}

class _PowerBankPainter extends CustomPainter {
  const _PowerBankPainter(this.charge, this.dark);

  final double? charge;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 216);
    canvas.translate(108, 97);
    canvas.rotate(.36);
    canvas.skew(-.1, .03);
    canvas.scale(1, .91);

    const face = Rect.fromLTRB(-55, -86, 55, 86);
    final body = RRect.fromRectAndRadius(face, const Radius.circular(21));
    final paint = Paint();
    // 底部阴影和金属侧边共用机身轮廓。
    canvas.drawRRect(
      body.shift(const Offset(3, 18)),
      Paint()
        ..color = dark ? const Color(0x99000000) : const Color(0x493d526e)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
    );
    paint.shader = const LinearGradient(
      colors: [
        Color(0xff8996a6),
        Color(0xffeaf0f7),
        Color(0xffbec8d5),
        Color(0xffa8b4c4),
        Color(0xfff4f7fc),
        Color(0xff8492a3),
      ],
      stops: [0, .1, .25, .78, .92, 1],
    ).createShader(face);
    canvas.drawRRect(body.shift(const Offset(0, 10)), paint);
    canvas.drawRRect(body.shift(const Offset(0, 5)), paint);
    canvas.drawRRect(
      RRect.fromLTRBR(-11, 88, 11, 94, const Radius.circular(3)),
      Paint()..color = const Color(0xff37404e),
    );
    canvas.drawRRect(
      RRect.fromLTRBR(-7, 90, 7, 92, const Radius.circular(1)),
      Paint()..color = const Color(0xff8794a2),
    );

    paint.shader = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: dark
          ? const [Color(0xffa7b3c5), Color(0xff5f6b80), Color(0xff3f485b)]
          : const [Color(0xffffffff), Color(0xffeff4fb), Color(0xffc2cddb)],
    ).createShader(face);
    canvas.drawRRect(body, paint);
    canvas.drawRRect(
      body.deflate(.75),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Colors.white, Color(0x66ffffff), Color(0x1a213764)],
        ).createShader(face),
    );

    const center = Offset(0, -8);
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round
      ..color = dark ? const Color(0x47383e4e) : const Color(0xffd3dce7);
    canvas.drawCircle(center, 37, ring);
    final colors = switch (charge) {
      null => const [Color(0xffffa333), Color(0xffff5b0a)],
      < .16 => const [Color(0xffff8e6c), Color(0xffef4143)],
      < .36 => const [Color(0xffffcf43), Color(0xffff8a0d)],
      _ => const [Color(0xff54e89d), Color(0xff00b582)],
    };
    if (charge != null && charge! > 0) {
      final bounds = Rect.fromCircle(center: center, radius: 37);
      ring.color = Colors.white;
      ring.shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors,
      ).createShader(bounds);
      canvas.drawArc(bounds, -math.pi / 2, 2 * math.pi * charge!, false, ring);
    }
    final bolt = Path()
      ..moveTo(5, -31)
      ..quadraticBezierTo(8, -34, 7, -29)
      ..lineTo(3, -13)
      ..lineTo(14, -13)
      ..quadraticBezierTo(18, -13, 15, -9)
      ..lineTo(-5, 15)
      ..quadraticBezierTo(-8, 18, -7, 13)
      ..lineTo(-3, -4)
      ..lineTo(-14, -4)
      ..quadraticBezierTo(-18, -4, -15, -8)
      ..close();
    paint.shader = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: colors,
    ).createShader(bolt.getBounds());
    canvas.drawPath(bolt, paint);

    for (var i = 0; i < 4; i++) {
      final lit = charge != null && charge! * 4 > i;
      canvas.drawCircle(
        Offset(-15 + 10.0 * i, 61),
        2.2,
        Paint()..color = lit ? colors.last : const Color(0xff7c8797),
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PowerBankPainter oldDelegate) =>
      charge != oldDelegate.charge || dark != oldDelegate.dark;
}
