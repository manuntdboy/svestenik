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

const _kBankSeen = 'bank_statement_v1';
const _kNewsSeen = 'news_feedback_v1';

/// Картичките „Благодарим за обратната връзка“ (+ касата и канцеларията според ролята) – веднъж.
Future<bool> newsSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_kNewsSeen) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> markNewsSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_kNewsSeen, true);
  } catch (_) {}
}

String _officeKey(String churchId) => 'office_welcome_$churchId';

/// „Профил „Канцелария““ – веднъж, при първото отваряне след смяната.
Future<bool> officeWelcomeSeen(String churchId) async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_officeKey(churchId)) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> openNews(BuildContext context) {
  final s = AppScope.read(context);
  final c = s.currentChurchId;
  return Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TourScreen(
      role: '',
      news: true,
      newsCash: c != null && (s.currentChurch?.cashEnabled ?? false) && s.canSeeCash(c) && !s.isOfficeIn(c),
      newsChair: c != null && s.isManagerOf(c),
    ),
  ));
}

Future<void> openOfficeWelcome(BuildContext context, String churchId) => Navigator.of(context).push(
    MaterialPageRoute(fullscreenDialog: true, builder: (_) => TourScreen(role: '', officeChurch: churchId)));

/// Картата „Ново в касата: банково извлечение“ – веднъж, за всички.
Future<bool> bankIntroSeen() async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_kBankSeen) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> markBankIntroSeen() async {
  try {
    await (await SharedPreferences.getInstance()).setBool(_kBankSeen, true);
  } catch (_) {}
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
Future<void> openTour(BuildContext context, {bool update = false, bool voiceOnly = false, bool bankOnly = false}) {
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
    builder: (_) => TourScreen(role: role, update: update, voiceOnly: voiceOnly, bankOnly: bankOnly),
  ));
}

// ---------------------------------------------------------- Каса

String _cashKey(String churchId) => 'cash_intro_$churchId';

/// Картичките за касата – веднъж за храма, на председателя и на касиера.
Future<bool> cashIntroSeen(String churchId) async {
  try {
    return (await SharedPreferences.getInstance()).getBool(_cashKey(churchId)) ?? false;
  } catch (_) {
    return true;
  }
}

Future<void> openCashIntro(BuildContext context, String churchId) {
  final s = AppScope.read(context);
  return Navigator.of(context).push(MaterialPageRoute(
    fullscreenDialog: true,
    builder: (_) => TourScreen(role: s.isManagerOf(churchId) ? 'chair' : 'cashier', cashChurch: churchId),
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
  final bool bankOnly; // само картата за банковото извлечение
  final String? cashChurch; // картичките за касата
  final bool news; // „Благодарим за обратната връзка“ и новото
  final bool newsCash; // + „Ново в касата“ (председател и касиер)
  final bool newsChair; // + „Профил за канцеларията“ (председател)
  final String? officeChurch; // „Профил „Канцелария““ – за самия профил
  const TourScreen(
      {super.key,
      required this.role,
      this.update = false,
      this.voiceOnly = false,
      this.bankOnly = false,
      this.cashChurch,
      this.news = false,
      this.newsCash = false,
      this.newsChair = false,
      this.officeChurch});

  @override
  State<TourScreen> createState() => _TourScreenState();
}

class _TourScreenState extends State<TourScreen> {
  final _page = PageController();
  int _i = 0;

  late final List<_Card> _cards = widget.officeChurch != null
      ? const [_officeCard]
      : widget.news
      ? [
          _thanksCard,
          if (widget.newsCash) _newCashCard,
          if (widget.newsChair) _chairOfficeCard,
        ]
      : widget.cashChurch != null
      ? _cashCards(widget.role == 'chair')
      : widget.bankOnly
      ? const [_bankCard]
      : widget.voiceOnly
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

  static const _thanksCard = _Card(
      'Благодарим за обратната връзка',
      'Четем всичко, което ни пишете. По предложения на свещеници Кайрос вече може:\n\n'
          '• профил „Канцелария“ – записва служби за всички, без да е в дежурствата;\n'
          '• свои видове приход и разход в касата;\n'
          '• поправка на сгрешен запис в касата в същия ден;\n'
          '• „Предал“ при прихода и справка за деня за печат;\n'
          '• дубликати на кръщелни свидетелства в склада.\n\n'
          'Пишете ни от Профил → „Обратна връзка“. Всяка бележка прави Кайрос по-добър.',
      _artThanks);

  static const _newCashCard = _Card(
      'Ново в касата',
      'Свои видове. При запис: „Вид“ → „Добави свой вид“, например Кръщенета или Дарения каси. '
          'Маха се със „–“ вдясно в менюто.\n\n'
          'Поправка в същия ден. Който е въвел записа, натиска го → „Поправи“: номерът остава, '
          'старото се пази в историята. Последният запис в книгата може и да се изтрие. '
          'От следващия ден – само със сторно.\n\n'
          'Кой е предал. При прихода изберете „Предал“ от списъка – името се добавя веднъж. '
          'В „Справки“ → „Приход за деня“ – справка за печат по хора.',
      _artCash);

  static const _chairOfficeCard = _Card(
      'Профил за канцеларията',
      'Ако храмът има общ профил, с който се записват службите (например на служебния компютър), '
          'направете го „Канцелария“: Храм → Свещеници → профилът → „Роля“ → „Канцелария“.\n\n'
          'Канцеларията записва служби за всеки свещеник, а Кайрос избира дежурния за деня. '
          'Не е в дежурствата: графикът се пренарежда само със свещениците и преди това виждате промените. '
          'Не вижда касата и склада.',
      _artOffice);

  static const _officeCard = _Card(
      'Профил „Канцелария“',
      'Председателят направи този профил канцелария на храма.\n\n'
          'Записвате служби за всеки свещеник. Кайрос избира дежурния за деня; ако хората искат '
          'определен свещеник, изберете него.\n\n'
          'Свещеникът получава известие и приема службата.\n\n'
          'Виждате календара на храма и кой свещеник е в почивка. Касата и складът не са достъпни от този профил.',
      _artOffice);

  static const _bankCard = _Card(
      'Ново в касата: банково извлечение',
      'Ако храмът има банкова сметка, веднъж месечно касиерът или председателят преписва от извлечението '
          'само общите суми: постъпления, плащания и наличност в края. Не всеки превод поотделно. '
          'Кайрос сам записва останалото и проверява дали наличността съвпада.\n\n'
          'Банката се включва от Каса → настройки (горе вдясно) → „Храмът има банкова сметка“.',
      _artBank);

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
    if (widget.news) {
      await markNewsSeen();
    } else if (widget.officeChurch != null) {
      try {
        await (await SharedPreferences.getInstance()).setBool(_officeKey(widget.officeChurch!), true);
      } catch (_) {}
    } else if (widget.bankOnly) {
      await markBankIntroSeen();
    } else if (widget.cashChurch != null) {
      try {
        await (await SharedPreferences.getInstance()).setBool(_cashKey(widget.cashChurch!), true);
      } catch (_) {}
    } else {
      await _markSeen();
    }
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
                            style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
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
                          ? (widget.news && _cards.length == 1
                              ? 'Благодаря'
                              : widget.voiceOnly ||
                                      widget.bankOnly ||
                                      widget.news ||
                                      widget.cashChurch != null ||
                                      widget.officeChurch != null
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
        borderRadius: BorderRadius.circular(16),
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

/// Иконка в неутрален кръг – за картичките за новото.
Widget _artIcon(Palette p, IconData icon) => Container(
      width: 170,
      height: 170,
      decoration: BoxDecoration(color: p.chipBg, shape: BoxShape.circle),
      child: Icon(icon, size: 80, color: p.text),
    );

Widget _artThanks(Palette p) => _artIcon(p, Icons.favorite_outline_rounded);

Widget _artOffice(Palette p) => _artIcon(p, Icons.desktop_windows_outlined);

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
                    fontSize: 14, fontWeight: FontWeight.w600, color: sel ? p.onPrimary : p.text)),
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
        const Text('Декември', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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
                child: Text('НП', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.onPrimary))),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Дежурен тази седмица', style: TextStyle(fontSize: 12, color: p.textMuted)),
              const Text('о. Николай Петров', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ]),
          ])),
      const SizedBox(height: 12),
      Container(
        width: 270,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: p.heroBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.heroBorder),
        ),
        child: Row(children: [
          const Text('11:00',
              style: TextStyle(fontSize: 32, fontWeight: FontWeight.w700, color: Colors.white, height: 1)),
          const SizedBox(width: 14),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Утре', style: TextStyle(fontSize: 12, color: p.heroMuted)),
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
                        ? BoxDecoration(color: teal, borderRadius: BorderRadius.circular(8))
                        : null,
                    child: Column(children: [
                      Text(days[k],
                          style: TextStyle(
                              fontSize: 12, color: (k >= 1 && k <= 3) ? Colors.white70 : p.textMuted)),
                      Text('${21 + k}',
                          style: TextStyle(
                              fontSize: 16,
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
                child: Text('ГИ', style: TextStyle(fontWeight: FontWeight.w700, color: Color(0xFF2A0E1C)))),
            Icon(Icons.swap_horiz_rounded, size: 36, color: p.textMuted),
            CircleAvatar(
                radius: 22,
                backgroundColor: p.primary,
                child: Text('НП', style: TextStyle(fontWeight: FontWeight.w700, color: p.onPrimary))),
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
            child: const Text('2', style: TextStyle(fontWeight: FontWeight.w700, color: Colors.white)),
          ),
        ),
      ]),
      const SizedBox(width: 12),
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF2F4F7A), borderRadius: BorderRadius.circular(16)),
            child: _bar(const Color(0xFFCFE0F7), 70)),
        const SizedBox(height: 10),
        Padding(
          padding: const EdgeInsets.only(left: 22),
          child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(16)),
              child: _bar(p.onPrimary.withValues(alpha: .5), 60)),
        ),
        const SizedBox(height: 10),
        Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: const Color(0xFF2E6B52), borderRadius: BorderRadius.circular(16)),
            child: _bar(const Color(0xFFD7EFE3), 52)),
      ]),
    ]);

Widget _artChair(Palette p) => Column(mainAxisSize: MainAxisSize.min, children: [
      _box(p,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Заявка за почивка', style: TextStyle(fontSize: 12, color: p.textMuted)),
            const SizedBox(height: 4),
            const Text('о. Георги · 22–24 дек.', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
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
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Colors.white)),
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
          borderRadius: BorderRadius.circular(12),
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
                  Text(rows[k].$2, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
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
              child: Text(label, style: TextStyle(fontSize: 14, color: value != null ? p.text : p.textMuted))),
          Expanded(
            child: Text(value ?? '…',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, color: value != null ? p.text : p.textMuted)),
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

// ---------------------------------------------------------- Картички за касата

const _cGreen = Color(0xFF3A9D5D);
const _cRed = Color(0xFFE5484D);
const _cOrange = Color(0xFFE08A3C);
const _cBlue = Color(0xFF5B8DEF);

List<_Card> _cashCards(bool chair) => [
      chair
          ? const _Card(
              'Касиерът е назначен',
              'Касата и складът са само за Вас и касиера. Влизате от „Храм“ → „Каса“ или „Склад“. Ето накратко как работят.',
              _artCashStart)
          : const _Card(
              'Вие сте касиер на храма',
              'Касата и складът са само за Вас и председателя. Влизате от „Храм“ → „Каса“ или „Склад“.',
              _artCashStart),
      const _Card(
          'Приход и разход',
          'Натиснете „Нов запис“, изберете приход или разход, в брой или в банка, сума и вид (свещи, треби, ток…). '
              'Всеки запис получава номер и дата.',
          _artCashRows),
      const _Card(
          'Разходи над 100 €',
          'Разход до 100 € на ден влиза направо. По-голям чака одобрение от другия от двамата – той получава известие.',
          _artCashApprove),
      const _Card(
          'Сгрешен запис',
          'Не се трие. Отворете го и натиснете „Сторнирай“: сумата се връща, а следата остава. После въведете вярната сума.',
          _artCashReverse),
      const _Card(
          'Склад',
          'Свещите (в килограми) и ценните книжа (в брой): „Зареди“ и „Изпиши“. Изписването чака одобрение, както в касата. '
              'Наличността се смята сама, а под минимума Кайрос предупреждава.',
          _artCashStock),
      const _Card(
          'В края на месеца',
          'Последния ден от месеца в 18:00 идва напомняне. Касиерът приключва месеца, председателят одобрява. '
              'От „Справки“ печатате или сваляте Excel. Касата може да се заключи с ПИН от „Профил“ → „Каса и склад“.',
          _artCashMonth),
      const _Card(
          'Ръководство за касата',
          'Забравили сте нещо? Натиснете „?“ горе вдясно в касата. Там е всичко подробно: начално салдо, приходна и '
              'разходна книга, банка, одобрения, сторно, приключване на месеца, справки и склад.',
          _artCashGuide),
      const _Card(
          'Скоро: касови ордери',
          'Предстои в Кайрос да бъдат добавени и бланки за касови ордери – приходни и разходни. '
              'Ще Ви уведомим, когато са готови.',
          _artCashOrders),
    ];

Widget _tintIcon(IconData i, Color c, {double size = 34}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: c.withValues(alpha: .2), borderRadius: BorderRadius.circular(size * .28)),
      child: Icon(i, size: size * .56, color: c),
    );

Widget _rows(Palette p, List<Widget> rows) => _box(p,
    width: 290,
    padding: EdgeInsets.zero,
    child: Column(mainAxisSize: MainAxisSize.min, children: [
      for (var k = 0; k < rows.length; k++) ...[
        if (k > 0) Divider(height: 1, color: p.border),
        Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10), child: rows[k]),
      ],
    ]));

Widget _amt(Palette p, String amt, String what, Color c, {bool struck = false}) => Opacity(
      opacity: struck ? .55 : 1,
      child: Row(children: [
        SizedBox(
          width: 104,
          child: Text(amt,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: struck ? p.text : c,
                  decoration: struck ? TextDecoration.lineThrough : null)),
        ),
        Expanded(
            child: Text(what,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: p.textMuted))),
      ]),
    );

Widget _artCashStart(Palette p) => Stack(clipBehavior: Clip.none, children: [
      _tintIcon(Icons.payments_outlined, _cGreen, size: 120),
      Positioned(
        right: -16,
        bottom: -12,
        child: Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(color: p.bg, shape: BoxShape.circle),
          child: _tintIcon(Icons.lock_outline_rounded, _cBlue, size: 42),
        ),
      ),
    ]);

Widget _artCashRows(Palette p) => Stack(clipBehavior: Clip.none, children: [
      _rows(p, [
        _amt(p, '+ 120,00 €', 'Свещи · в брой', _cGreen),
        _amt(p, '+ 50,00 €', 'Треби · в брой', _cGreen),
        _amt(p, '− 45,00 €', 'Ток · банка', _cRed),
      ]),
      Positioned(
        right: -8,
        bottom: -26,
        child: _pill('Нов запис', p.primary, p.onPrimary, icon: Icons.add_rounded),
      ),
    ]);

Widget _artCashApprove(Palette p) => _box(p,
    width: 290,
    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Row(children: [
        const Expanded(
            child: Text('− 230,00 €', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: _cRed))),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(color: _cOrange.withValues(alpha: .2), borderRadius: BorderRadius.circular(8)),
          child: const Text('Чака одобрение',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _cOrange)),
        ),
      ]),
      const SizedBox(height: 4),
      Text('Ремонти и поддръжка · банка', style: TextStyle(fontSize: 14, color: p.textMuted)),
      const SizedBox(height: 12),
      Row(children: [
        Expanded(child: _pill('Одобри', _cGreen, Colors.white)),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 7),
            alignment: Alignment.center,
            decoration:
                BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(20)),
            child: const Text('Върни', style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ),
      ]),
    ]));

Widget _artCashReverse(Palette p) => _rows(p, [
      _amt(p, '− 80,00 €', '№ 13 · сгрешена сума', _cRed, struck: true),
      _amt(p, '+ 80,00 €', '№ 14 · сторно на № 13', _cGreen),
      _amt(p, '− 8,00 €', '№ 15 · вярната сума', _cRed),
    ]);

Widget _artCashStock(Palette p) {
  Widget row(String name, String qty, {bool low = false}) => Row(children: [
        _tintIcon(Icons.inventory_2_outlined, _cOrange, size: 30),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            if (low)
              const Text('под минимума',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: _cRed)),
          ]),
        ),
        Text(qty,
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: low ? _cRed : p.text)),
      ]);
  return _rows(p, [
    row('Свещи 0,50 €', '14 кг'),
    row('Свещи 1 €', '2 кг', low: true),
    row('Кръщелни свидетелства', '25 бр'),
  ]);
}

Widget _artCashMonth(Palette p) => SizedBox(
      width: 290,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _box(p,
            width: 290,
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              _tintIcon(Icons.notifications_outlined, _cOrange, size: 38),
              const SizedBox(width: 12),
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Приключете касата', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                Text('31 декември · 18:00', style: TextStyle(fontSize: 14, color: p.textMuted)),
              ]),
            ])),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(
              child: _box(p,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: const Center(child: Text('Печат', style: TextStyle(fontWeight: FontWeight.w700))))),
          const SizedBox(width: 8),
          Expanded(
              child: _box(p,
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  child: const Center(child: Text('Excel', style: TextStyle(fontWeight: FontWeight.w700))))),
          const SizedBox(width: 8),
          _box(p,
              width: 52,
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Icon(Icons.lock_outline_rounded, color: p.primary)),
        ]),
      ]),
    );

Widget _artCashGuide(Palette p) => SizedBox(
      width: 290,
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        _box(p,
            width: 290,
            padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
            child: Row(children: [
              const Expanded(
                  child: Text('Каса на храма', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                    border: Border.all(color: p.primary, width: 2), borderRadius: BorderRadius.circular(13)),
                child: _tintIcon(Icons.help_outline_rounded, p.primary, size: 36),
              ),
            ])),
        const SizedBox(height: 10),
        _rows(p, [
          for (final (i, t, c) in const [
            (Icons.groups_outlined, 'Кой води касата', _cBlue),
            (Icons.add_rounded, 'Приходна книга', _cGreen),
            (Icons.flag_outlined, 'Приключване на месеца…', Color(0xFFD46A9A)),
          ])
            Row(children: [
              _tintIcon(i, c, size: 28),
              const SizedBox(width: 10),
              Text(t, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
            ]),
        ]),
      ]),
    );

Widget _artCashOrders(Palette p) => Stack(clipBehavior: Clip.none, children: [
      Container(
        width: 200,
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
        decoration: BoxDecoration(
          color: const Color(0xFFF4EFE3),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFD8CFBB)),
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Center(
            child: Text('КАСОВ ОРДЕР',
                style: TextStyle(
                    fontSize: 14, fontWeight: FontWeight.w700, letterSpacing: .5, color: Color(0xFF2A2A2A))),
          ),
          const SizedBox(height: 10),
          Container(height: 1, color: const Color(0xFFC9BFA8)),
          for (final w in const [140.0, 105.0, 125.0, 80.0]) ...[
            const SizedBox(height: 9),
            _bar(const Color(0xFFD9D0BC), w),
          ],
        ]),
      ),
      Positioned(right: -26, top: -14, child: _pill('Скоро', Palette.yellow, const Color(0xFF3A2A00))),
    ]);

Widget _artBank(Palette p) => Stack(clipBehavior: Clip.none, children: [
      _rows(p, [
        _amt(p, '+ 2 000,00 €', 'Други постъпления', _cGreen),
        _amt(p, '− 250,00 €', 'Други плащания', _cRed),
        _amt(p, '5 650,00 €', 'Наличност · съвпада', _cBlue),
      ]),
      Positioned(
        right: -8,
        bottom: -26,
        child: _pill('Банково извлечение', p.primary, p.onPrimary, icon: Icons.account_balance_rounded),
      ),
    ]);
