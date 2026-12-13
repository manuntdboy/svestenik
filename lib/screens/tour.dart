import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_state.dart';
import '../theme.dart';

const _kTourSeen = 'tour_seen_v2';

/// Посрещането се показва веднъж (и на сегашните потребители след обновяване).
Future<bool> tourSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_kTourSeen) ?? false;
  } catch (_) {
    return true;
  }
}

const _kVoiceSeen = 'voice_intro_v1';

/// Картата „Кажи на Кайрос“ – веднъж, и за тези, които вече са видели обиколката.
Future<bool> voiceIntroSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_kVoiceSeen) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> _markSeen() async {
  try {
    final sp = await SharedPreferences.getInstance();
    await sp.setBool(_kTourSeen, true);
    await sp.setBool(_kVoiceSeen, true);
  } catch (_) {}
}

/// Отваря посрещането (от началото или от „Помощ“ → „Повтори обиколката“).
/// [update] – кратките картички „Нов изглед“ за досегашните потребители.
/// [voiceOnly] – само картата „Кажи на Кайрос“.
Future<void> openTour(BuildContext context, {bool update = false, bool voiceOnly = false}) {
  final s = AppScope.read(context);
  final c = s.currentChurchId;
  final role = c == null
      ? ''
      : s.isManagerOf(c)
          ? 'chair'
          : s.canSeeCash(c)
              ? 'cashier'
              : '';
  return Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TourScreen(role: role, update: update, voiceOnly: voiceOnly),
  ));
}

class _Card {
  final String title;
  final String text;
  final Widget Function(Palette p) art;
  const _Card(this.title, this.text, this.art);
}

/// „Добре дошли“ – карти, които се плъзгат: 5 за всички и 1 според ролята.
class TourScreen extends StatefulWidget {
  final String role; // 'chair' | 'cashier' | ''
  final bool update;
  final bool voiceOnly;
  const TourScreen({super.key, required this.role, this.update = false, this.voiceOnly = false});

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> {
  final _page = PageController();
  int _i = 0;

  late final List<_Card> _cards = widget.voiceOnly
      ? const [_voiceCard]
      : widget.update
          ? _updateCards
          : _tourCards;

  static const _voiceCard = _Card(
      'Ново: Кажи на Кайрос',
      'Натиснете микрофона до „Нова служба“ и кажете: вид, ден и час, за кого, адрес и телефон. '
          'Кайрос попълва формата вместо Вас.\n\n'
          'Функцията е нова и още се учи – може да сбърка цифра или име. Преди „Запази“ '
          'прегледайте внимателно какво е разбрал. Засега работи на Android и в Chrome.',
      _artVoice);

  static const _updateCards = [
    _Card(
        'Добре дошли в обновения Кайрос',
        'Подредихме го по-просто и по-прегледно. Нищо не е изтрито – всичко си е тук, само се намира по-лесно.',
        _artNewLook),
    _Card(
        'Пет раздела долу',
        'Начало – какво е днес и какво чака Вас. Календар – службите. Храм – общото за храма. '
            'Чат. Профил – Вашите настройки.',
        _artNav),
    _Card(
        'Храм – всичко на едно място',
        'Свещеници, дежурства, почивки, каса и склад, покана на колега, адрес и календар в Google. '
            'Преди бяха из „Начало“ и „Календар“.',
        _artHub),
    _voiceCard,
    _Card(
        'Профил – само Вашето',
        'Изглед и размер на буквите, известия, помощ. Обиколката можете да видите отново от „Помощ“.',
        _artProfile),
  ];

  late final List<_Card> _tourCards = [
    const _Card(
        'Добре дошли',
        'Кайрос – Вашият верен помощник в храма. Службите, дежурствата, почивките и касата – '
            'подредени и винаги под ръка.',
        _artWelcome),
    const _Card(
        'Календар',
        'Всички служби и треби на храма на едно място. Точката под деня значи, че има събитие – '
            'натиснете деня, за да видите подробностите.',
        _artCalendar),
    const _Card('Начало', 'С един поглед: кой е дежурен тази седмица и коя е следващата Ви служба.', _artHome),
    _voiceCard,
    const _Card(
        'Почивки и дежурства',
        'Ще отсъствате или искате да смените дежурство с колега? Подайте заявка от телефона – '
            'щом председателят я одобри, ще научите веднага. Всичко за храма е в раздел „Храм“.',
        _artLeave),
    const _Card(
        'Известия и чат',
        'Включете известията и няма да изпуснете нова служба или отговор на заявка. '
            'А в чата на храма можете да си пишете с колегите – само между вас.',
        _artNotify),
    if (widget.role == 'chair')
      const _Card(
          'За председателя',
          'Вие одобрявате почивките, размените и новите свещеници. Поканете колегите си с едно докосване – '
              'Кайрос е най-полезен, когато целият храм е вътре.',
          _artChair),
    if (widget.role == 'cashier')
      const _Card(
          'За касиера',
          'Касата и складът са само за Вас и председателя. Защитете ги с ПИН и приключвайте всеки месец '
              'с една заявка.',
          _artCash),
  ];

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _close() async {
    await _markSeen();
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final last = _i == _cards.length - 1;
    return Scaffold(
      backgroundColor: p.bg,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(children: [
              Align(
                alignment: Alignment.centerRight,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                  child: TextButton(onPressed: _close, child: const Text('Пропусни')),
                ),
              ),
              Expanded(
                child: PageView(
                  controller: _page,
                  onPageChanged: (i) => setState(() => _i = i),
                  children: [
                    for (final c in _cards)
                      ListView(padding: const EdgeInsets.fromLTRB(28, 8, 28, 8), children: [
                        SizedBox(height: 260, child: Center(child: c.art(p))),
                        const SizedBox(height: 24),
                        Text(c.title,
                            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                        const SizedBox(height: 10),
                        Text(c.text, style: TextStyle(fontSize: 18, height: 1.45, color: p.textMuted)),
                      ]),
                  ],
                ),
              ),
              Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                for (var k = 0; k < _cards.length; k++)
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    width: k == _i ? 22 : 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: k == _i ? p.primary : p.border,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
              ]),
              Padding(
                padding: const EdgeInsets.fromLTRB(28, 18, 28, 20),
                child: FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: last
                      ? _close
                      : () => _page.nextPage(duration: const Duration(milliseconds: 280), curve: Curves.easeOut),
                  child: Text(
                      last
                          ? (widget.voiceOnly
                              ? 'Разбрах'
                              : widget.update
                                  ? 'Разгледайте'
                                  : 'Започнете')
                          : 'Напред',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ),
              ),
              if (widget.update && last)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: TextButton(
                    onPressed: () async {
                      await _markSeen();
                      if (!mounted) return;
                      Navigator.of(context).pushReplacement(MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (_) => TourScreen(role: widget.role),
                      ));
                    },
                    child: const Text('Покажи цялата обиколка'),
                  ),
                ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- картинки

Widget _box(Palette p, {required Widget child, double width = 270, EdgeInsets? padding}) => Container(
      width: width,
      padding: padding ?? const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: child,
    );

Widget _bar(Color c, double w, {double h = 8}) =>
    Container(width: w, height: h, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(h / 2)));

Widget _pill(String text, Color bg, Color fg, {IconData? icon}) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(mainAxisSize: MainAxisSize.min, mainAxisAlignment: MainAxisAlignment.center, children: [
        if (icon != null) ...[Icon(icon, size: 18, color: fg), const SizedBox(width: 6)],
        Text(text, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: fg)),
      ]),
    );

Widget _artWelcome(Palette p) => Container(
      width: 230,
      height: 230,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [p.primary.withValues(alpha: .35), p.primary.withValues(alpha: 0)]),
      ),
      alignment: Alignment.center,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(30),
        child: Image.asset('assets/logo-kairos.png', width: 140, height: 140),
      ),
    );

Widget _artCalendar(Palette p) {
  const dots = <int, List<Color>>{
    2: [Color(0xFFB39BF0)],
    5: [Color(0xFFB39BF0), Color(0xFFE7A06A)],
    8: [Color(0xFF6FCF97)],
    12: [Color(0xFFB39BF0), Color(0xFF8AB4F8)],
    13: [Color(0xFFB39BF0)],
    16: [Color(0xFFEF86B8)],
    19: [Color(0xFFB39BF0)],
    20: [Color(0xFF8AB4F8)],
    23: [Color(0xFFB39BF0)],
    26: [Color(0xFF6FCF97)],
    27: [Color(0xFFB39BF0)],
  };
  Widget cell(int n) {
    final sel = n == 13;
    return Expanded(
      child: SizedBox(
        height: 36,
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: sel ? BoxDecoration(color: p.primary, shape: BoxShape.circle) : null,
            child: Text('$n',
                style: TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: sel ? p.onPrimary : p.text)),
          ),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            for (final c in dots[n] ?? const <Color>[])
              Container(
                  width: 5,
                  height: 5,
                  margin: const EdgeInsets.symmetric(horizontal: 1.5),
                  decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
          ]),
        ]),
      ),
    );
  }

  return _box(p,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Декември', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        for (var r = 0; r < 4; r++) Row(children: [for (var c = 1; c <= 7; c++) cell(r * 7 + c)]),
      ]));
}

Widget _artHome(Palette p) => Column(mainAxisSize: MainAxisSize.min, children: [
      _box(p,
          child: Row(children: [
            CircleAvatar(
                radius: 18,
                backgroundColor: p.primary,
                child: Text('НП', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, color: p.onPrimary))),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Дежурен тази седмица', style: TextStyle(fontSize: 12, color: p.textMuted)),
              const Text('о. Николай Петров', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ]),
          ])),
      const SizedBox(height: 12),
      Container(
        width: 270,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.heroBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: p.heroBorder),
        ),
        child: Row(children: [
          const Text('11:00',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, color: Colors.white, height: 1)),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('УТРЕ', style: TextStyle(fontSize: 11, letterSpacing: 1.2, color: p.heroMuted)),
            const Text('Кръщене',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: Colors.white)),
          ]),
        ]),
      ),
    ]);

Widget _artLeave(Palette p) {
  const teal = Color(0xFF1F7A7A);
  const days = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'];
  return Stack(clipBehavior: Clip.none, children: [
    Column(mainAxisSize: MainAxisSize.min, children: [
      _box(p,
          padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
          child: Column(children: [
            Row(children: [
              for (var k = 0; k < 7; k++)
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 2),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    decoration: (k >= 1 && k <= 3)
                        ? BoxDecoration(color: teal, borderRadius: BorderRadius.circular(10))
                        : null,
                    child: Column(children: [
                      Text(days[k],
                          style: TextStyle(
                              fontSize: 11, color: (k >= 1 && k <= 3) ? Colors.white70 : p.textMuted)),
                      Text('${21 + k}',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: (k >= 1 && k <= 3) ? Colors.white : p.text)),
                    ]),
                  ),
                ),
            ]),
            const SizedBox(height: 4),
            const Text('Почивка', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: teal)),
          ])),
      const SizedBox(height: 12),
      _box(p,
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            const CircleAvatar(
                radius: 22,
                backgroundColor: Color(0xFFEF86B8),
                child: Text('ГИ', style: TextStyle(fontWeight: FontWeight.w800, color: Color(0xFF2A0E1C)))),
            Icon(Icons.swap_horiz_rounded, size: 36, color: p.textMuted),
            CircleAvatar(
                radius: 22,
                backgroundColor: p.primary,
                child: Text('НП', style: TextStyle(fontWeight: FontWeight.w800, color: p.onPrimary))),
          ])),
    ]),
    Positioned(
      right: -6,
      top: -18,
      child: _pill('Одобрено', const Color(0xFF6FCF97), const Color(0xFF123B25), icon: Icons.check_rounded),
    ),
  ]);
}

Widget _artNotify(Palette p) => Row(mainAxisSize: MainAxisSize.min, children: [
      Stack(clipBehavior: Clip.none, children: [
        Icon(Icons.notifications_rounded, size: 110, color: p.primary),
        Positioned(
          right: 8,
          top: 6,
          child: Container(
            width: 26,
            height: 26,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: Color(0xFFE57373), shape: BoxShape.circle),
            child: const Text('2', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white)),
          ),
        ),
      ]),
      const SizedBox(width: 12),
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF2F4F7A), borderRadius: BorderRadius.circular(18)),
            child: _bar(const Color(0xFFCFE0F7), 70)),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(left: 22),
          child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(18)),
              child: _bar(p.onPrimary.withValues(alpha: .5), 60)),
        ),
        const SizedBox(height: 10),
        Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF2E6B52), borderRadius: BorderRadius.circular(18)),
            child: _bar(const Color(0xFFD7EFE3), 52)),
      ]),
    ]);

Widget _artChair(Palette p) => Column(mainAxisSize: MainAxisSize.min, children: [
      _box(p,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('ЗАЯВКА ЗА ПОЧИВКА', style: TextStyle(fontSize: 11, letterSpacing: 1.2, color: p.textMuted)),
            const SizedBox(height: 4),
            const Text('о. Георги · 22–24 дек.', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(child: _pill('Откажи', p.surfaceAlt, p.textMuted)),
              const SizedBox(width: 10),
              Expanded(child: _pill('Одобри', p.primary, p.onPrimary)),
            ]),
          ])),
      const SizedBox(height: 14),
      _pill('Покани колеги', p.heroBg, Colors.white, icon: Icons.person_add_alt_1_rounded),
    ]);

Widget _artCash(Palette p) => Stack(clipBehavior: Clip.none, children: [
      Container(
        width: 200,
        decoration: BoxDecoration(color: const Color(0xFFEEF1F6), borderRadius: BorderRadius.circular(12)),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: const BoxDecoration(
                color: Color(0xFF3F6FB5), borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
            child: const Text('Касова книга',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: Colors.white)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            child: Column(children: [
              for (var k = 0; k < 5; k++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 5),
                  child: Row(children: [
                    _bar(const Color(0xFFB8C0CE), 90, h: 7),
                    const Spacer(),
                    _bar(k == 3 ? const Color(0xFFB5473F) : const Color(0xFF2E7D4F), 44, h: 7),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      Positioned(right: -34, bottom: -22, child: Icon(Icons.lock_rounded, size: 72, color: p.primary)),
    ]);

// ---------------------------------------------------------- „Нов изглед“

Widget _tint(IconData icon, Color c, {double size = 30}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: .2), borderRadius: BorderRadius.circular(size * .28)),
      child: Icon(icon, size: size * .58, color: c),
    );

Widget _artNewLook(Palette p) => Stack(clipBehavior: Clip.none, children: [
      _artWelcome(p),
      Positioned(
        right: 0,
        top: 30,
        child: _pill('Нов изглед', Palette.yellow, const Color(0xFF3A2A00), icon: Icons.auto_awesome_rounded),
      ),
    ]);

Widget _artNav(Palette p) {
  const items = [
    (Icons.home_rounded, 'Начало', Color(0xFF4FD1C5)),
    (Icons.calendar_month_rounded, 'Календар', Color(0xFF7AA7FF)),
    (Icons.church_rounded, 'Храм', Color(0xFFE2B52F)),
    (Icons.chat_bubble_rounded, 'Чат', Color(0xFFF08DB8)),
    (Icons.person_rounded, 'Профил', Color(0xFFF5A55C)),
  ];
  return _box(p,
      width: 320,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 14),
      child: Row(children: [
        for (final (icon, label, c) in items)
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 48,
                height: 32,
                decoration: BoxDecoration(color: c.withValues(alpha: .2), borderRadius: BorderRadius.circular(16)),
                child: Icon(icon, size: 20, color: c),
              ),
              const SizedBox(height: 6),
              Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: c)),
            ]),
          ),
      ]));
}

Widget _artHub(Palette p) {
  const tiles = [
    (Icons.groups_outlined, 'Свещеници', Color(0xFF7AA7FF)),
    (Icons.shield_outlined, 'Дежурства', Color(0xFFF08DB8)),
    (Icons.beach_access_outlined, 'Почивки', Color(0xFF4FD1C5)),
    (Icons.payments_outlined, 'Каса', Color(0xFF5FD08A)),
    (Icons.inventory_2_outlined, 'Склад', Color(0xFFF5A55C)),
    (Icons.person_add_alt_1_outlined, 'Покани', Color(0xFF7AA7FF)),
  ];
  Widget tile((IconData, String, Color) t) => Container(
        height: 50,
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: Row(children: [
          Container(width: 4, color: t.$3),
          const SizedBox(width: 9),
          _tint(t.$1, t.$3),
          const SizedBox(width: 8),
          Expanded(
            child: Text(t.$2,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ]),
      );
  return SizedBox(
    width: 320,
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (var k = 0; k < tiles.length; k += 2)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(child: tile(tiles[k])),
            const SizedBox(width: 8),
            Expanded(child: tile(tiles[k + 1])),
          ]),
        ),
    ]),
  );
}

Widget _artProfile(Palette p) {
  const rows = [
    (Icons.palette_outlined, 'Изглед', 'размер на буквите', Color(0xFF2BA3A3)),
    (Icons.notifications_outlined, 'Известия и аларма', '', Color(0xFFE08A3C)),
    (Icons.help_outline_rounded, 'Помощ', 'обиколката отново', Color(0xFF5B8DEF)),
    (Icons.shield_outlined, 'Профил и сигурност', '', Color(0xFFD46A9A)),
  ];
  return _box(p,
      width: 320,
      padding: EdgeInsets.zero,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (var k = 0; k < rows.length; k++) ...[
          if (k > 0) Divider(height: 1, color: p.border),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            child: Row(children: [
              _tint(rows[k].$1, rows[k].$4),
              const SizedBox(width: 11),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(rows[k].$2, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                  if (rows[k].$3.isNotEmpty)
                    Text(rows[k].$3, style: TextStyle(fontSize: 12, color: p.textMuted)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: p.textMuted),
            ]),
          ),
        ],
      ]));
}

// ---------------------------------------------------------- „Кажи на Кайрос“

Widget _artVoice(Palette p) {
  const red = Color(0xFFE5484D);
  const green = Color(0xFF3A9D5D);
  Widget row(String label, String? value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Icon(value != null ? Icons.check_circle_rounded : Icons.radio_button_unchecked_rounded,
              size: 18, color: value != null ? green : p.textMuted),
          const SizedBox(width: 8),
          SizedBox(
              width: 62,
              child: Text(label, style: TextStyle(fontSize: 13, color: value != null ? p.text : p.textMuted))),
          Expanded(
            child: Text(value ?? '…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 13.5, fontWeight: FontWeight.w700, color: value != null ? p.text : p.textMuted)),
          ),
        ]),
      );
  return Column(mainAxisSize: MainAxisSize.min, children: [
    Container(
      width: 74,
      height: 74,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: red,
        boxShadow: [BoxShadow(color: red.withValues(alpha: .4), blurRadius: 22, spreadRadius: 4)],
      ),
      child: const Icon(Icons.mic_rounded, size: 38, color: Colors.white),
    ),
    const SizedBox(height: 16),
    _box(p,
        width: 280,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          row('Вид', 'Кръщене'),
          row('Ден', 'събота, 19 декември'),
          row('Час', '11:30'),
          row('За кого', 'Мария, 6 месеца'),
          row('Телефон', null),
        ])),
  ]);
}
