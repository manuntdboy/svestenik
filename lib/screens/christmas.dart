import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme.dart';

// Рождество Христово в Кайрос (одобрено от Митак, 21.12.2026):
//  * картичка „Христос се роди!“ – веднъж, при първото отваряне в празничните дни;
//  * в „Начало“ – звезда до името, лента „Христос се роди!“ и леки снежинки горе.
// Всичко се показва само от 24 декември до 6 януари (по датата на телефона) и
// после изчезва само. Златното е само за митрополита – звездата е бяло-синя.
// Нова година (одобрено 23.12.2026): картичка „Честита Нова … година!“ от 1 до 14
// януари, веднъж; от 1 януари лентата в „Начало“ е новогодишна. Който не е видял
// рождественската до 1 януари, вижда само новогодишната.

/// 24 декември – 6 януари включително.
bool isChristmasSeason([DateTime? now]) {
  final d = now ?? DateTime.now();
  return (d.month == 12 && d.day >= 24) || (d.month == 1 && d.day <= 6);
}

/// Ключът е по година на празниците (декември), за да излиза всяка година веднъж.
String _cardKey(DateTime now) => 'christmas_card_${now.month == 1 ? now.year - 1 : now.year}';

Future<bool> christmasCardSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_cardKey(DateTime.now())) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> openChristmasCard(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const ChristmasCardScreen(),
    ));

const _starBlue = Color(0xFF8AB4F8);

/// Картичката – веднъж.
class ChristmasCardScreen extends StatelessWidget {
  const ChristmasCardScreen({super.key});

  Future<void> _close(BuildContext context) async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_cardKey(DateTime.now()), true);
    } catch (_) {}
    if (context.mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return PopScope(
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) {
          try {
            await (await SharedPreferences.getInstance()).setBool(_cardKey(DateTime.now()), true);
          } catch (_) {}
        }
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(children: [
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(26, 20, 26, 8), children: [
                    AspectRatio(
                      aspectRatio: 360 / 300,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: RadialGradient(
                              center: Alignment(0, -0.16),
                              radius: 0.9,
                              colors: [Color(0xFF1B2C4A), Color(0xFF121A2A), Color(0xFF0D1220)],
                              stops: [0, .55, 1],
                            ),
                          ),
                          child: CustomPaint(painter: _NightPainter()),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text('Христос се роди!',
                        style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                    const SizedBox(height: 10),
                    Text(
                        'Светли Рождественски празници! Мир, здраве и благословена Нова година на Вас, '
                        'на семейството Ви и на Вашия храм.',
                        style: TextStyle(fontSize: 18, height: 1.5, color: p.textMuted)),
                    const SizedBox(height: 18),
                    Text('Създателят на Кайрос', style: TextStyle(fontSize: 15.5, color: p.textMuted)),
                    const Text('Димитър Костадинов', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 12, 26, 22),
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    onPressed: () => _close(context),
                    child: const Text('Честито Рождество Христово',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Нощно небе: Витлеемската звезда (леко вдясно), малки звезди, хълм и параклис с кръст.
/// Рисунката е в координати 400×300 (както в одобрения макет) и се мащабира.
class _NightPainter extends CustomPainter {
  const _NightPainter();

  @override
  void paint(Canvas canvas, Size size) {
    // Одобреният макет: рисунка 400 широко от левия край в рамка 360 (дясното се реже)
    // → звездата е ~20 т. вдясно от средата, а параклисът – вляво под нея.
    final k = size.height / 300;
    canvas.save();
    canvas.scale(k);

    final dots = Paint()..color = const Color(0xFFCFE0FF).withValues(alpha: .55);
    for (final o in const [
      Offset(30, 40), Offset(70, 95), Offset(340, 60), Offset(310, 120), Offset(52, 170), Offset(360, 190),
      Offset(110, 30), Offset(280, 30), Offset(24, 226), Offset(380, 230), Offset(140, 80), Offset(255, 95),
    ]) {
      canvas.drawCircle(o, 1.5, dots);
    }

    const c = Offset(200, 128);
    canvas.drawCircle(
        c,
        112,
        Paint()
          ..shader = RadialGradient(colors: [
            const Color(0xFFEAF2FF).withValues(alpha: .95),
            _starBlue.withValues(alpha: .45),
            _starBlue.withValues(alpha: 0),
          ], stops: const [0, .25, 1])
              .createShader(Rect.fromCircle(center: c, radius: 112)));
    final white = Paint()..color = Colors.white;
    Path ray(double len, double w, double angle) {
      final path = Path()
        ..moveTo(0, -len)
        ..lineTo(w, -12 * len / 86)
        ..lineTo(0, 0)
        ..lineTo(-w, -12 * len / 86)
        ..close();
      return path.transform((Matrix4.identity()..rotateZ(angle)).storage);
    }

    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.drawPath(ray(86, 9, 0), white);
    canvas.drawPath(ray(86, 9, math.pi), white..color = Colors.white.withValues(alpha: .9));
    white.color = Colors.white;
    canvas.drawPath(ray(58, 7, -math.pi / 2), white);
    canvas.drawPath(ray(58, 7, math.pi / 2), white);
    final soft = Paint()..color = Colors.white.withValues(alpha: .75);
    for (final a in [math.pi / 4, 3 * math.pi / 4, 5 * math.pi / 4, 7 * math.pi / 4]) {
      canvas.drawPath(ray(36, 5, a), soft);
    }
    canvas.drawCircle(Offset.zero, 7, white);
    canvas.restore();

    // Хълм и параклис.
    final ground = Paint()..color = const Color(0xFF0A0F19);
    final hill = Path()
      ..moveTo(-40, 272)
      ..quadraticBezierTo(100, 238, 200, 260)
      ..quadraticBezierTo(300, 282, 440, 250)
      ..lineTo(440, 320)
      ..lineTo(-40, 320)
      ..close();
    canvas.drawPath(hill, ground);
    canvas.drawRect(const Rect.fromLTWH(150, 228, 44, 40), ground);
    canvas.drawPath(
        Path()
          ..moveTo(146, 230)
          ..lineTo(172, 208)
          ..lineTo(198, 230)
          ..close(),
        ground);
    canvas.drawRect(const Rect.fromLTWH(168, 190, 8, 22), ground);
    canvas.drawRect(const Rect.fromLTWH(163, 195, 18, 5), ground);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

/// Малката бяло-синя звезда (до името и в лентата).
class FestiveStar extends StatelessWidget {
  final double size;
  final bool onDark; // вече стои върху тъмен фон (лентата)
  const FestiveStar({super.key, this.size = 30, this.onDark = false});

  @override
  // На светла тема бялата звезда стои върху тъмносин кръг (като в лентата), иначе не се вижда.
  Widget build(BuildContext context) => SizedBox.square(
      dimension: size, child: CustomPaint(painter: _SmallStar(backing: !onDark && !Palette.of(context).dark)));
}

class _SmallStar extends CustomPainter {
  final bool backing;
  const _SmallStar({this.backing = false});

  @override
  void paint(Canvas canvas, Size size) {
    final r = size.shortestSide / 2;
    final c = size.center(Offset.zero);
    if (backing) {
      canvas.drawCircle(
          c,
          r,
          Paint()
            ..shader = const RadialGradient(colors: [Color(0xFF2A3A5E), Color(0xFF0D1424)])
                .createShader(Rect.fromCircle(center: c, radius: r)));
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = RadialGradient(colors: [
            Colors.white.withValues(alpha: .9),
            _starBlue.withValues(alpha: 0),
          ]).createShader(Rect.fromCircle(center: c, radius: r)));
    final white = Paint()..color = Colors.white;
    canvas.save();
    canvas.translate(c.dx, c.dy);
    final s = r / 46;
    for (var i = 0; i < 4; i++) {
      final len = (i.isEven ? 44 : 30) * s;
      final w = (i.isEven ? 5 : 4) * s;
      canvas.save();
      canvas.rotate(i * math.pi / 2);
      canvas.drawPath(
          Path()
            ..moveTo(0, -len)
            ..lineTo(w, -6 * s)
            ..lineTo(0, 0)
            ..lineTo(-w, -6 * s)
            ..close(),
          white);
      canvas.restore();
    }
    canvas.drawCircle(Offset.zero, 4 * s, white);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _SmallStar oldDelegate) => oldDelegate.backing != backing;
}

/// Лентата „Христос се роди!“ в „Начало“.
class ChristmasBanner extends StatelessWidget {
  const ChristmasBanner({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 14, 10),
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: [
            p.dark ? const Color(0xFF16233A) : const Color(0xFFE6EEFB),
            p.surface,
          ]),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: _starBlue.withValues(alpha: .45)),
        ),
        child: Row(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: p.dark ? const Color(0xFF0F1A2C) : const Color(0xFF1B2C4A),
            ),
            child: const Center(child: FestiveStar(size: 36, onDark: true)),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              // От 1 януари лентата става новогодишна (звездата и снежинките остават до 6-и).
              Text(DateTime.now().month == 1 ? 'Честита Нова ${DateTime.now().year} година!' : 'Христос се роди!',
                  style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800)),
              Text(DateTime.now().month == 1 ? 'Мир, здраве и благословия' : 'Светли Рождественски празници',
                  style: TextStyle(fontSize: 13.5, color: p.textMuted)),
            ]),
          ),
        ]),
      ),
    );
  }
}

/// Няколко бавни снежинки горе в „Начало“. Спират, ако телефонът е с намалени анимации.
class SnowOverlay extends StatefulWidget {
  final double height;
  const SnowOverlay({super.key, this.height = 130});

  @override
  State<SnowOverlay> createState() => _SnowOverlayState();
}

class _SnowOverlayState extends State<SnowOverlay> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(seconds: 14));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _c.stop();
    } else if (!_c.isAnimating) {
      _c.repeat();
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return IgnorePointer(
      child: SizedBox(
        height: widget.height,
        width: double.infinity,
        child: RepaintBoundary(
          child: AnimatedBuilder(
            animation: _c,
            builder: (context, _) =>
                CustomPaint(painter: _SnowPainter(_c.value, p.dark ? const Color(0xFFDFE9FF) : const Color(0xFF8AA4C8))),
          ),
        ),
      ),
    );
  }
}

class _SnowPainter extends CustomPainter {
  final double t;
  final Color color;
  _SnowPainter(this.t, this.color);

  // x (0–1), начална височина (0–1), размер, скорост
  static const _flakes = [
    (0.08, 0.05, 9.0, 1.0), (0.24, 0.40, 7.0, 0.8), (0.40, 0.10, 10.0, 1.1), (0.55, 0.55, 8.0, 0.9),
    (0.70, 0.20, 9.0, 1.0), (0.86, 0.65, 7.0, 0.85), (0.95, 0.30, 8.0, 1.05), (0.16, 0.80, 8.0, 0.95),
    (0.63, 0.88, 7.0, 0.9),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color.withValues(alpha: .55)
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (final (x, y0, s, v) in _flakes) {
      final y = ((y0 + t * v) % 1.0) * size.height;
      final xx = x * size.width + math.sin((t * v + y0) * 2 * math.pi) * 6;
      // Към долния край снежинките избледняват, за да не стоят върху текста.
      final fade = (1 - y / size.height).clamp(0.0, 1.0);
      paint.color = color.withValues(alpha: .55 * fade);
      final r = s / 2;
      for (var i = 0; i < 3; i++) {
        final a = i * math.pi / 3;
        final d = Offset(math.cos(a) * r, math.sin(a) * r);
        canvas.drawLine(Offset(xx, y) - d, Offset(xx, y) + d, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _SnowPainter old) => old.t != t || old.color != color;
}


// ------------------------------------------------------------ Нова година

/// 1 – 14 януари включително (до Стара Нова година).
bool isNewYearSeason([DateTime? now]) {
  final d = now ?? DateTime.now();
  return d.month == 1 && d.day <= 14;
}

String _nyKey(DateTime now) => 'newyear_card_${now.year}';

Future<bool> newYearCardSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_nyKey(DateTime.now())) ?? false;
  } catch (_) {
    return true;
  }
}

/// Рождественската не се показва след 1 януари – само новогодишната.
Future<void> markChristmasCardSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_cardKey(DateTime.now()), true);
  } catch (_) {}
}

Future<void> openNewYearCard(BuildContext context) => Navigator.of(context).push(MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const NewYearCardScreen(),
    ));

class NewYearCardScreen extends StatelessWidget {
  const NewYearCardScreen({super.key});

  Future<void> _mark() async {
    try {
      await (await SharedPreferences.getInstance()).setBool(_nyKey(DateTime.now()), true);
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final now = DateTime.now();
    final year = now.month == 12 ? now.year + 1 : now.year; // показва се в януари
    return PopScope(
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) await _mark();
      },
      child: Scaffold(
        backgroundColor: p.bg,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Column(children: [
                Expanded(
                  child: ListView(padding: const EdgeInsets.fromLTRB(26, 20, 26, 8), children: [
                    AspectRatio(
                      aspectRatio: 360 / 300,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF0D1424), Color(0xFF1B2C4A), Color(0xFF4A6A9A), Color(0xFFBFD4F2)],
                              stops: [0, .42, .74, 1],
                            ),
                          ),
                          // Годината – обикновен текст върху рисунката (горе, в небето).
                          child: Stack(fit: StackFit.expand, children: [
                            const CustomPaint(painter: _DawnPainter()),
                            Align(
                              alignment: const Alignment(0, -0.42),
                              child: FractionallySizedBox(
                                widthFactor: .5,
                                child: FittedBox(
                                  child: Text('$year',
                                      style: TextStyle(
                                          fontSize: 64,
                                          fontWeight: FontWeight.w300,
                                          letterSpacing: 6,
                                          color: Colors.white.withValues(alpha: .92))),
                                ),
                              ),
                            ),
                          ]),
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text('Честита Нова $year година!',
                        style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                    const SizedBox(height: 10),
                    Text('Нека новата година бъде мирна, здрава и благословена – за Вас, за близките Ви и за Вашия храм.',
                        style: TextStyle(fontSize: 18, height: 1.5, color: p.textMuted)),
                    const SizedBox(height: 18),
                    Text('Създателят на Кайрос', style: TextStyle(fontSize: 15.5, color: p.textMuted)),
                    const Text('Димитър Костадинов', style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(26, 12, 26, 22),
                  child: FilledButton(
                    style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                    onPressed: () async {
                      await _mark();
                      if (context.mounted) Navigator.of(context).pop();
                    },
                    child: const Text('Честита Нова година!',
                        textAlign: TextAlign.center, style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// Първата зора на годината: гаснещи звезди, годината в небето, светлина зад
/// хълма и същият параклис. Студени сини тонове (без злато – то е за митрополита).
class _DawnPainter extends CustomPainter {
  const _DawnPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.height / 300;
    canvas.save();
    canvas.scale(k);

    final dots = Paint()..color = const Color(0xFFCFE0FF).withValues(alpha: .45);
    for (final o in const [
      Offset(30, 30), Offset(70, 70), Offset(340, 40), Offset(300, 86), Offset(110, 22), Offset(270, 22),
      Offset(380, 110), Offset(18, 110),
    ]) {
      canvas.drawCircle(o, 1.4, dots);
    }

    // Светлината на изгрева зад хълма (вдясно от параклиса).
    const sun = Offset(262, 272);
    canvas.drawCircle(
        sun,
        130,
        Paint()
          ..shader = RadialGradient(colors: [
            Colors.white.withValues(alpha: .95),
            const Color(0xFFDCE8FF).withValues(alpha: .55),
            const Color(0xFFDCE8FF).withValues(alpha: 0),
          ], stops: const [0, .22, 1])
              .createShader(Rect.fromCircle(center: sun, radius: 130)));
    canvas.drawCircle(sun, 17, Paint()..color = Colors.white);

    // Хълм и параклис – като в рождественската.
    final ground = Paint()..color = const Color(0xFF0A0F19);
    final hill = Path()
      ..moveTo(-40, 272)
      ..quadraticBezierTo(100, 238, 200, 260)
      ..quadraticBezierTo(300, 282, 440, 250)
      ..lineTo(440, 320)
      ..lineTo(-40, 320)
      ..close();
    canvas.drawPath(hill, ground);
    canvas.drawRect(const Rect.fromLTWH(150, 228, 44, 40), ground);
    canvas.drawPath(
        Path()
          ..moveTo(146, 230)
          ..lineTo(172, 208)
          ..lineTo(198, 230)
          ..close(),
        ground);
    canvas.drawRect(const Rect.fromLTWH(168, 190, 8, 22), ground);
    canvas.drawRect(const Rect.fromLTWH(163, 195, 18, 5), ground);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
