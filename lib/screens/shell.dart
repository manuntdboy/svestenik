import 'dart:async';

import 'package:alarm/alarm.dart';
import 'package:alarm/utils/alarm_set.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_state.dart';
import '../data/error_report.dart';
import '../data/models.dart';
import '../data/notifier.dart';
import '../theme.dart';
import '../widgets/desk_ui.dart';
import '../widgets/desk_news.dart';
import '../widgets/desk_chrome.dart';
import '../widgets/layout.dart';
import 'alarm_ring.dart';
import 'calendar.dart';
import 'cash.dart';
import 'church_connect.dart';
import 'church_hub.dart';
import 'desk_priests.dart';
import 'stock.dart';
import 'event_detail.dart';
import 'leaves.dart';
import 'chat.dart';
import 'duties.dart';
import 'help.dart';
import 'invite.dart';
import 'home.dart';
import 'profile.dart';
import 'program_draft.dart';
import 'tour.dart';
import 'christmas.dart';
import 'survey.dart';
import 'diocese.dart' show metroTheme, adminTheme;
import 'metro_chat.dart';

/// Основната рамка с долната лента: Начало, Календар, Храм, Чат, Профил.
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  // 0 Календар (отваря се при стартиране), 1 Начало, 2 Профил, 3 Чат, 4 Храм.
  int _tab = 0;
  Timer? _tick;
  StreamSubscription<AlarmSet>? _ringing;
  int? _ringingShown; // номерът на алармата, чийто екран е отворен

  @override
  void initState() {
    super.initState();
    // Началният раздел – по избор в Профил (Календар или Начало).
    if (AppScope.read(context).startHome) {
      _tab = 1;
      _dest = 'home';
      _visited.add('home');
    }
    WidgetsBinding.instance.addObserver(this);
    // Обновява „след 2 часа“ и следващото събитие всяка минута.
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() {});
    });
    // При първото отваряне Android пита дали да се показват известия.
    if (!kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        Notifier.requestPermissions();
        _openFromNotification();
      });
      Notifier.opened.addListener(_openFromNotification);
      _ringing = Alarm.ringing.listen(_onRinging);
    }
    calendarOpenDay.addListener(_openDay);
    if (calendarOpenDay.value != null) _openDay();
    WidgetsBinding.instance.addPostFrameCallback((_) => _welcome());
    deskGoTo.addListener(_deskGoTo);
  }

  /// Посрещането (веднъж) и покана в храма, дошла с ?kod= в сайта.
  /// Сайтът (екранът за зареждане) е отбелязал бавно стартиране – пращаме го в „Грешки“.
  Future<void> _reportSlowStart() async {
    if (!kIsWeb) return;
    try {
      final sp = await SharedPreferences.getInstance();
      final v = sp.getString('kairos_slow_start');
      if (v == null || v.isEmpty) return;
      await sp.remove('kairos_slow_start');
      if (mounted) AppScope.read(context).count('slow_start');
      ErrorReport.send('Бавно стартиране на сайта: $v', null);
    } catch (_) {}
  }

  Future<void> _welcome() async {
    if (!mounted) return;
    unawaited(_reportSlowStart());
    final s = AppScope.read(context);
    s.count('open');
    s.count(kIsWeb ? 'open:web' : 'open:android');
    final code = await peekPendingJoinCode();
    if (!mounted) return;
    if (code != null) {
      if (s.myChurches.any((c) => c.joinCode == code)) {
        await takePendingJoinCode(); // вече съм в този храм
      } else {
        await Navigator.of(context)
            .push(MaterialPageRoute(builder: (_) => const ChurchConnectScreen(pushed: true)));
        if (!mounted) return;
      }
    }
    var tourNow = false;
    if (!await tourSeen() && mounted) {
      // Досегашните (имат служби) виждат само „Нов изглед“; новите – цялата обиколка.
      for (var k = 0; k < 20 && s.loading; k++) {
        await Future.delayed(const Duration(milliseconds: 500));
      }
      if (!mounted) return;
      tourNow = true;
      await openTour(context, update: s.visibleEvents.isNotEmpty);
    } else if (!await voiceIntroSeen() && mounted) {
      await openTour(context, voiceOnly: true);
    } else {
      // Картичките за касата – веднъж, щом храмът има касиер (за председателя и касиера).
      final cid = s.currentChurchId;
      if (cid != null &&
          (s.currentChurch?.cashEnabled ?? false) &&
          s.cashierOf(cid) != null &&
          s.canSeeCash(cid) &&
          !await cashIntroSeen(cid) &&
          mounted) {
        await openCashIntro(context, cid);
      }
    }
    if (!mounted) return;
    // „Ново в касата: банково извлечение“ – веднъж, за всички (новите, току-що видели
    // обиколката, не я получават отделно). После – рождественската картичка.
    if (!await bankIntroSeen()) {
      if (tourNow) {
        await markBankIntroSeen();
      } else if (mounted) {
        await openTour(context, bankOnly: true);
      }
    }
    if (!mounted) return;
    // „Благодарим за обратната връзка“ и новото според ролята – веднъж, за всички
    // (новите, току-що видели обиколката, не я получават).
    if (!await newsSeen()) {
      if (tourNow) {
        await markNewsSeen();
      } else if (mounted) {
        await openNews(context);
      }
    }
    if (!mounted) return;
    // Профилът „Канцелария“ – какво може, веднъж.
    final oc = s.currentChurchId;
    if (oc != null && s.isOfficeIn(oc) && !await officeWelcomeSeen(oc) && mounted) {
      await openOfficeWelcome(context, oc);
    }
    if (!mounted) return;
    // Новият вид на компютъра – веднъж, при първото отваряне от компютър
    // (новите, току-що видели обиколката, не го получават).
    final v = View.of(context);
    if (v.physicalSize.width / v.devicePixelRatio >= 1000 && !await deskNewsSeen() && mounted) {
      if (tourNow) {
        await markDeskNewsSeen();
      } else {
        await _openDeskNews();
      }
    }
    if (!mounted) return;
    if (isChristmasSeason() && !await christmasCardSeen() && mounted) {
      // След 1 януари – само новогодишната (двете една след друга са много).
      if (isNewYearSeason()) {
        await markChristmasCardSeen();
      } else {
        await openChristmasCard(context);
      }
    }
    if (!mounted) return;
    if (isNewYearSeason() && !await newYearCardSeen() && mounted) {
      await openNewYearCard(context);
    }
    if (!mounted) return;
    // Анкетата: сама, веднъж – 30 дни след регистрацията, не преди 7 януари 2027.
    if (await s.surveyDue() && mounted) {
      await s.surveyMarkShown();
      if (mounted) await openSurvey(context);
    }
  }

  /// Докосване на уиджет → към календара (денят се избира в самия календар).
  void _openDay() {
    if (calendarOpenDay.value == null || !mounted) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    setState(() => _tab = 0);
    _go('calendar');
  }

  /// Звъни аларма → отваряме екрана с „Спри“; спряна от известието →
  /// затваряме го.
  void _onRinging(AlarmSet set) {
    if (!mounted) return;
    final nav = Navigator.of(context);
    final shown = _ringingShown;
    if (shown != null && !set.alarms.any((a) => a.id == shown)) {
      _ringingShown = null;
      nav.popUntil((r) => r.settings.name != 'alarm');
    }
    if (_ringingShown != null || set.alarms.isEmpty) return;
    final alarm = set.alarms.first;
    _ringingShown = alarm.id;
    nav
        .push(MaterialPageRoute(
          settings: const RouteSettings(name: 'alarm'),
          fullscreenDialog: true,
          builder: (_) => AlarmRingScreen(alarm: alarm),
        ))
        .then((_) {
      if (_ringingShown == alarm.id) _ringingShown = null;
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) => desktopShell.value = false);
    Notifier.opened.removeListener(_openFromNotification);
    calendarOpenDay.removeListener(_openDay);
    deskGoTo.removeListener(_deskGoTo);
    _ringing?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  /// Натиснато известие → обновяваме и отваряме мястото, за което е.
  Future<void> _openFromNotification() async {
    final data = Notifier.opened.value;
    if (data == null || !mounted) return;
    Notifier.opened.value = null;
    final s = AppScope.read(context);
    final nav = Navigator.of(context);
    await s.refresh();
    if (!mounted) return;
    final type = data['type'] ?? '';
    final eventId = data['event_id'];
    if (type == 'cash') {
      nav.push(MaterialPageRoute(builder: (_) => const CashScreen()));
    } else if (type == 'stock') {
      nav.push(MaterialPageRoute(builder: (_) => const StockScreen()));
    } else if (type == 'chat') {
      final thread = data['thread'] ?? 'c';
      // Съобщение от друг храм – първо минаваме в него.
      final cid = data['church_id'];
      if (cid != null && cid.isNotEmpty && cid != s.currentChurchId && s.myChurches.any((c) => c.id == cid)) {
        await s.selectChurch(cid);
      }
      nav.push(MaterialPageRoute(builder: (_) => ChatScreen(thread: thread)));
    } else if (type.startsWith('metro_task') && s.isAdmin) {
      // Задача от митрополита (или изпълнена) → към митрополията, „Начало“.
      s.setMetroMode(true);
    } else if (type == 'metro_call' || type == 'metro_call_answer') {
      // Повикването се показва само (CallWatcher) – тук нищо не отваряме.
    } else if (type == 'metro_chat' && s.isAdmin) {
      final thread = data['thread'] ?? 'c';
      await s.loadMetroPeople();
      final x = s.metroPeople.where((e) => e['user_id'] == thread).firstOrNull;
      nav.push(MaterialPageRoute(
          builder: (_) => (s.isMetropolitan ? metroTheme : adminTheme)(MetroThreadScreen(
              thread: thread,
              title: thread == 'c' ? 'Администрация' : withRank(ClergyRank.fromCode(x?['rank']), '${x?['name'] ?? ''}')))));
    } else if (type == 'version') {
      // Напомняне за нова версия → „Начало“ (раздел 1), където е голямото „Обнови“.
      setState(() => _tab = 1);
    } else if (type.startsWith('duty')) {
      nav.push(MaterialPageRoute(builder: (_) => const DutyScreen()));
    } else if (type.startsWith('leave_')) {
      final rid = data['request_id'];
      nav.push(MaterialPageRoute(
          builder: (_) => rid == null ? const LeavesScreen() : LeaveRequestScreen(requestId: rid)));
    } else if (eventId != null && s.eventById(eventId) != null) {
      // Молба за потвърждение и др. – детайлите имат „Приемам / Отказвам“.
      setState(() => _tab = 0);
      nav.push(MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: eventId)));
    } else {
      setState(() => _tab = 1); // заявка за присъединяване, одобрение и т.н.
    }
  }

  /// При връщане в приложението изтегля новостите от сървъра.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) AppScope.read(context).refresh();
  }

  // ---------------------------------------------------------- компютър
  // Широк екран: меню отстрани, а всеки раздел има своя навигация, така че
  // отворените екрани остават в дясната част и менюто винаги се вижда.
  String _dest = 'calendar';
  final _visited = <String>{'calendar'};
  final _navKeys = <String, GlobalKey<NavigatorState>>{};
  String? _chatThread;

  /// „Кайрос за компютър има нов вид“; щракване на плочка води в раздела.
  Future<void> _openDeskNews() async {
    final s = AppScope.read(context);
    final ids = _deskItems(s).map((i) => i.id).toSet();
    final d = await showDeskNews(context, ids);
    if (!mounted || d == null) return;
    if (d == 'search') {
      await showDeskSearch(context, 'Търсене: събитие, човек, телефон, раздел…', (q) => _deskSearch(context, s, q));
    } else if (ids.contains(d)) {
      _go(d);
    }
  }

  void _deskGoTo() {
    final d = deskGoTo.value;
    if (d == null || !mounted) return;
    deskGoTo.value = null;
    if (_deskItems(AppScope.read(context)).any((i) => i.id == d)) _go(d);
  }

  void _go(String d) {
    if (d == _dest) {
      _navKeys[d]?.currentState?.popUntil((r) => r.isFirst);
      return;
    }
    // Излизане от касата/склада – заключват се (ако има ПИН).
    if (_dest == 'cash' || _dest == 'stock') AppScope.read(context).cashLeave();
    AppScope.read(context).count('screen:$d');
    setState(() {
      _dest = d;
      _visited.add(d);
    });
  }

  Widget _deskPage(String d, AppState s) {
    switch (d) {
      case 'calendar':
        return const CalendarScreen();
      case 'home':
        return HomeScreen(openCalendar: () => _go('calendar'));
      case 'chat':
        return const SizedBox.shrink(); // чатът е на две колони, без вътрешна навигация
      case 'church':
        return ChurchHubScreen(onOpen: _go);
      case 'priests':
        return const DeskPriestsScreen();
      case 'leaves':
        return const LeavesScreen();
      case 'duties':
        return const DutyScreen();
      case 'cash':
        return const CashScreen();
      case 'stock':
        return const StockScreen();
      case 'program':
        return const ProgramDraftScreen();
      default:
        return const ProfileScreen();
    }
  }

  List<DeskNavItem> _deskItems(AppState s) {
    final church = s.currentChurch;
    final office = church != null && s.isOfficeIn(church.id);
    return <DeskNavItem>[
      DeskNavItem('home', Icons.home_outlined, 'Начало', badge: church == null ? 0 : s.waitingIn(church.id)),
      const DeskNavItem('calendar', Icons.calendar_month_outlined, 'Календар'),
      if (s.chatOn) DeskNavItem('chat', Icons.chat_bubble_outline_rounded, 'Чат', badge: s.chatUnreadAll()),
      const DeskNavItem('church', Icons.church_outlined, 'Храм', section: 'Храм'),
      const DeskNavItem('priests', Icons.groups_outlined, 'Свещеници'),
      if (!office) const DeskNavItem('leaves', Icons.beach_access_outlined, 'Почивки'),
      const DeskNavItem('duties', Icons.shield_outlined, 'Дежурства'),
      if (church?.cashEnabled != false && !office) const DeskNavItem('cash', Icons.payments_outlined, 'Каса'),
      if (church?.stockEnabled != false && !office) const DeskNavItem('stock', Icons.inventory_2_outlined, 'Склад'),
      const DeskNavItem('profile', Icons.person_outline_rounded, 'Профил', section: 'Аз'),
      // Проба на програмите за архиерейски служения – само за създателя, само в уеб.
      if (kIsWeb && s.isCreator) const DeskNavItem('program', Icons.directions_car_outlined, 'Програма (проба)'),
    ];
  }

  Widget _desktop(BuildContext context, AppState s) {
    final p = Palette.of(context);
    final church = s.currentChurch;
    final items = _deskItems(s);
    if (!items.any((i) => i.id == _dest)) _dest = 'home';
    Widget pane(String d) {
      if (d == 'chat') {
        // Чат на компютъра: вляво разговорите, вдясно отвореният – като в програма за съобщения.
        final th = _chatThread ?? 'c';
        return DeskPage(
          title: 'Чат',
          subtitle: 'Чатът на храма и личните разговори с колегите',
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              width: 330,
              decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
              clipBehavior: Clip.antiAlias,
              child: ChatListScreen(selected: th, onOpen: (t) => setState(() => _chatThread = t)),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Container(
                decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
                clipBehavior: Clip.antiAlias,
                child: ChatScreen(key: ValueKey(th), thread: th),
              ),
            ),
          ]),
        );
      }
      final key = _navKeys.putIfAbsent(d, () => GlobalKey<NavigatorState>());
      // Работните раздели (календар, каса…) са на две колони и заемат ширината;
      // профилът и всички отворени отгоре екрани (събитие, форми, „Кайрос в числа“)
      // стоят в по-тясна колона в средата.
      final t = const _DeskTransitions(wideRoot: true);
      return Theme(
        data: Theme.of(context).copyWith(
          pageTransitionsTheme: PageTransitionsTheme(builders: {
            for (final pl in TargetPlatform.values) pl: t,
          }),
        ),
        child: Navigator(
          key: key,
          onGenerateRoute: (_) => MaterialPageRoute(builder: (_) => _deskPage(d, s)),
        ),
      );
    }

    final me = s.currentUser;
    final role = church == null
        ? ''
        : s.isManagerOf(church.id)
            ? 'Председател'
            : s.canSeeCash(church.id)
                ? 'Касиер'
                : 'Свещеник';
    final others = s.myChurches.where((c) => c.id != church?.id).toList();
    return DeskFrame(
      logoColor: Palette.yellow,
      onLogo: () {
        _go('calendar');
        _navKeys['calendar']?.currentState?.popUntil((r) => r.isFirst);
        calendarToday.value++;
        s.refresh();
      },
      chipIcon: '⛪',
      chipTitle: church?.name ?? 'Кайрос',
      chipSubtitle: [role, if (church != null) church.settlement].where((x) => x.isNotEmpty).join(' · '),
      chipMenu: [
        for (final c in others)
          DeskMenuAction(Icons.swap_horiz_rounded, 'Към „${c.name}“', () => s.selectChurch(c.id)),
      ],
      searchHint: 'Търсене: събитие, човек, телефон, раздел…',
      search: (q) => _deskSearch(context, s, q),
      bell: church == null ? 0 : s.waitingIn(church.id),
      bellTooltip: 'Чака вас',
      onBell: () => _go('home'),
      userInitials: _initials(me?.name ?? ''),
      userName: me == null ? '' : withRank(me.rank, me.name),
      userMenu: [
        DeskMenuAction(Icons.person_outline_rounded, 'Профил', () => _go('profile')),
        if (s.isAdmin) DeskMenuAction(Icons.account_balance_outlined, s.isMetropolitan ? 'Митрополитски изглед' : 'Митрополия', () => s.setMetroMode(true)),
        DeskMenuAction(Icons.help_outline_rounded, 'Как работи Кайрос',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpScreen()))),
        DeskMenuAction(Icons.qr_code_2_rounded, 'Покани колега',
            () => Navigator.push(
                context, MaterialPageRoute(builder: (_) => InviteScreen(churchId: s.currentChurchId)))),
        DeskMenuAction(Icons.refresh_rounded, 'Обнови', s.refresh),
        DeskMenuAction(Icons.logout_rounded, 'Изход', s.logout),
      ],
      items: items,
      current: _dest,
      onSelect: _go,
      footer: 'Кайрос за компютър · Beta',
      greeting: me == null ? null : '${_hello()}, ${me.name.trim().split(RegExp(r'\s+')).first}',
      statusOk: s.syncError == null,
      statusText: s.syncError ??
          (s.lastSyncAt == null
              ? null
              : 'обновено в ${s.lastSyncAt!.hour.toString().padLeft(2, '0')}:${s.lastSyncAt!.minute.toString().padLeft(2, '0')}'),
      banner: s.syncError == null
          ? null
          : Material(
              color: Palette.yellow,
              child: InkWell(
                onTap: s.refresh,
                child: Padding(
                  padding: const EdgeInsets.all(10),
                  child: Text('${s.syncError} Натиснете, за да опитате пак.',
                      style: const TextStyle(color: Palette.onYellow, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
      body: Theme(
        data: deskTheme(Theme.of(context), p),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(.92)),
          child: Container(
        color: p.bg,
        child: IndexedStack(
          index: items.indexWhere((i) => i.id == _dest),
          children: [
            for (final it in items)
              _visited.contains(it.id)
                  ? (it.id == 'chat'
                      ? pane(it.id)
                      : Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 1320),
                            child: pane(it.id),
                          ),
                        ))
                  : const SizedBox.shrink(),
          ],
        ),
      ),
        ),
      ),
    );
  }

  static String _hello() {
    final h = DateTime.now().hour;
    return h < 5 ? 'Добър вечер' : h < 11 ? 'Добро утро' : h < 18 ? 'Добър ден' : 'Добър вечер';
  }

  static String _initials(String name) {
    final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    if (w.isEmpty) return '?';
    return (w.first.characters.first + (w.length > 1 ? w.last.characters.first : '')).toUpperCase();
  }

  /// Търсачката горе: разделите, хората в храма и събитията.
  List<SearchHit> _deskSearch(BuildContext context, AppState s, String query) {
    final q = query.trim().toLowerCase();
    final church = s.currentChurch;
    final hits = <SearchHit>[];
    const sections = [
      ('calendar', Icons.calendar_month_outlined, 'Календар'),
      ('home', Icons.home_outlined, 'Начало'),
      ('chat', Icons.chat_bubble_outline_rounded, 'Чат'),
      ('church', Icons.church_outlined, 'Храм'),
      ('leaves', Icons.beach_access_outlined, 'Почивки'),
      ('duties', Icons.shield_outlined, 'Дежурства'),
      ('cash', Icons.payments_outlined, 'Каса'),
      ('stock', Icons.inventory_2_outlined, 'Склад'),
      ('profile', Icons.person_outline_rounded, 'Профил'),
    ];
    for (final (id, icon, label) in sections) {
      if (q.isEmpty || label.toLowerCase().contains(q)) {
        if (id == 'cash' && church?.cashEnabled == false) continue;
        if (id == 'stock' && church?.stockEnabled == false) continue;
        if (id == 'chat' && !s.chatOn) continue;
        hits.add(SearchHit(icon, label, 'Раздел', () => _go(id)));
      }
    }
    if (q.isEmpty || church == null) return hits;
    final qd = q.replaceAll(' ', '');
    for (final (u, m) in s.membersOf(church.id)) {
      final name = withRank(u.rank, u.name);
      if (name.toLowerCase().contains(q) || (qd.length >= 3 && u.phone.replaceAll(' ', '').contains(qd))) {
        hits.add(SearchHit(Icons.person_outline_rounded, name,
            [if (m.isManager) 'председател', if (m.isCashier) 'касиер', if (u.phone.isNotEmpty) u.phone].join(' · '),
            () => _go('profile')));
      }
    }
    final df = DateFormat('d MMM y, HH:mm', 'bg');
    for (final e in s.search(q).take(25)) {
      hits.add(SearchHit(Icons.event_outlined, e.forWhom.isEmpty ? e.kind.label : '${e.kind.label} · ${e.forWhom}',
          [df.format(e.startsAt), s.priestName(e.assigneeId)].where((x) => x.isNotEmpty).join(' · '), () {
        _go('calendar');
        WidgetsBinding.instance.addPostFrameCallback((_) => _navKeys['calendar']
            ?.currentState
            ?.push(MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id))));
      }));
    }
    return hits;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    // Истинската ширина на прозореца (не на колоната в средата).
    final view = View.of(context);
    final wide = view.physicalSize.width / view.devicePixelRatio >= 1000;
    if (desktopShell.value != wide) {
      WidgetsBinding.instance.addPostFrameCallback((_) => desktopShell.value = wide);
    }
    if (wide) return _desktop(context, s);
    final pages = [
      RefreshIndicator(onRefresh: s.refresh, child: const CalendarScreen()),
      RefreshIndicator(
        onRefresh: s.refresh,
        child: HomeScreen(openCalendar: () => setState(() => _tab = 0)),
      ),
      const ProfileScreen(),
      RefreshIndicator(onRefresh: s.refresh, child: const ChatListScreen()),
      RefreshIndicator(onRefresh: s.refresh, child: const ChurchHubScreen()),
    ];
    final chat = s.chatOn;
    if (!chat && _tab == 3) _tab = 1;
    final unread = chat ? s.chatUnreadAll() : 0;
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            if (s.syncError != null)
              Material(
                color: Palette.yellow,
                child: InkWell(
                  onTap: s.refresh,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                    child: Row(children: [
                      const Icon(Icons.cloud_off_rounded, color: Palette.onYellow),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('${s.syncError} Натиснете, за да опитате пак.',
                            style: const TextStyle(
                                fontSize: 16,
                                color: Palette.onYellow,
                                fontWeight: FontWeight.w600)),
                      ),
                    ]),
                  ),
                ),
              ),
            Expanded(child: IndexedStack(index: _tab, children: pages)),
          ],
        ),
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: p.surface,
          border: Border(top: BorderSide(color: p.border)),
        ),
        child: SafeArea(
          top: false,
          child: SizedBox(
            height: 72,
            child: Row(
              children: [
                _NavItem(Icons.home_outlined, 'Начало', _tab == 1, () => setState(() => _tab = 1),
                    badge: s.currentChurchId == null ? 0 : s.waitingIn(s.currentChurchId!)),
                _NavItem(Icons.calendar_month_outlined, 'Календар', _tab == 0,
                    () => setState(() => _tab = 0)),
                _NavItem(Icons.church_outlined, 'Храм', _tab == 4, () => setState(() => _tab = 4)),
                if (chat)
                  _NavItem(Icons.chat_bubble_outline_rounded, 'Чат', _tab == 3, () => setState(() => _tab = 3),
                      badge: unread),
                _NavItem(Icons.person_outline_rounded, 'Профил', _tab == 2,
                    () => setState(() => _tab = 2)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int badge;
  const _NavItem(this.icon, this.label, this.active, this.onTap, {this.badge = 0});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final color = active ? p.primary : p.textMuted;
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: InkWell(
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 3),
                decoration: BoxDecoration(
                  color: active ? p.primary.withValues(alpha: p.dark ? .22 : .16) : Colors.transparent,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Badge(
                  isLabelVisible: badge > 0,
                  label: Text(badge > 99 ? '99+' : '$badge'),
                  child: Icon(icon, size: 24, color: color),
                ),
              ),
              const SizedBox(height: 4),
              Text(label,
                  style: TextStyle(
                      fontSize: 14,
                      color: color,
                      fontWeight: active ? FontWeight.w700 : FontWeight.w500)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Преходи в изгледа за компютър: всеки екран, освен първия на работен раздел,
/// се показва в колона до 760 точки в средата.
class _DeskTransitions extends PageTransitionsBuilder {
  final bool wideRoot;
  const _DeskTransitions({required this.wideRoot});

  @override
  Widget buildTransitions<T>(PageRoute<T> route, BuildContext context, Animation<double> animation,
      Animation<double> secondaryAnimation, Widget child) {
    final inner = const FadeUpwardsPageTransitionsBuilder()
        .buildTransitions(route, context, animation, secondaryAnimation, child);
    if (route.isFirst && wideRoot) return inner;
    // Отворените отгоре екрани (форми, подробности) – като прозорец в средата:
    // с рамка, заобляне и сянка, а не като залепена телефонна страница.
    final p = Palette.of(context);
    return Align(
      alignment: Alignment.topCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 760),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.border),
              boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: p.dark ? .45 : .12), blurRadius: 30, offset: const Offset(0, 10))],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              // Екраните, правени за телефон, са с едри букви (18–28). В прозореца
              // едрите се смаляват повече от дребните, за да изглеждат като в програма.
              child: Builder(builder: (context) {
                final mq = MediaQuery.of(context);
                return MediaQuery(data: mq.copyWith(textScaler: _DeskScaler(mq.textScaler)), child: inner);
              }),
            ),
          ),
        ),
      ),
    );
  }
}


/// Смаляване на текста в прозорците на компютъра: до 14 – както е,
/// над 14 – с по-малка стъпка (18 → ~15,5; 22 → ~18; 28 → ~22).
class _DeskScaler extends TextScaler {
  final TextScaler base;
  const _DeskScaler(this.base);

  @override
  double scale(double fontSize) {
    final f = fontSize <= 14 ? fontSize : 14 + (fontSize - 14) * .62;
    return base.scale(f);
  }

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor;

  @override
  bool operator ==(Object other) => other is _DeskScaler && other.base == base;

  @override
  int get hashCode => Object.hash(_DeskScaler, base);
}
