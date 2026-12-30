// Снимки на изгледа за компютър с примерни данни (само измислени имена).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/screens/calendar.dart';
import 'package:kairos/screens/home.dart';
import 'package:kairos/screens/duties.dart';
import 'package:kairos/screens/leaves.dart';
import 'package:kairos/screens/desk_priests.dart';
import 'package:kairos/screens/church_hub.dart';
import 'package:kairos/screens/event_form.dart';
import 'package:kairos/screens/profile.dart';
import 'package:kairos/screens/chat.dart';
import 'package:kairos/widgets/desk_pickers.dart';
import 'package:kairos/widgets/desk_news.dart';
import 'package:kairos/widgets/desk_ui.dart';
import 'package:kairos/theme.dart';
import 'package:kairos/widgets/desk_chrome.dart';
import 'package:kairos/widgets/layout.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

String _d(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

AppState _state() {
  final now = DateTime.now();
  final m0 = DateTime(now.year, now.month, 1);
  final mon = m0.subtract(Duration(days: m0.weekday - 1));
  const ch = '00000000-0000-0000-0000-0000000000c1';
  const a = '00000000-0000-0000-0000-0000000000a1', b = '00000000-0000-0000-0000-0000000000b1';
  final duties = <Map<String, dynamic>>[];
  for (var w = 0; w < 6; w++) {
    final st = mon.add(Duration(days: w * 7));
    duties.add({'id': 'd$w', 'church_id': ch, 'user_id': w.isEven ? a : b, 'start_date': _d(st), 'end_date': _d(st.add(const Duration(days: 6)))});
  }
  final kinds = ['krashtene', 'krashtene', 'vodosvet', 'maslosvet', 'krashtene', 'panihida', 'krashtene', 'venchavka'];
  final events = <Map<String, dynamic>>[
    for (var i = 0; i < kinds.length; i++)
      {
        'id': 'e$i',
        'owner_id': a,
        'church_id': ch,
        'assignee_id': i.isEven ? a : b,
        'kind': kinds[i],
        'starts_at': DateTime(now.year, now.month, 3 + i * 3, 10 + (i % 3)).toUtc().toIso8601String(),
        'visibility': 'church',
        'status': 'active',
      },
  ];
  return AppState()
    ..isCreator = true
    ..debugSeedCalendar(
      meId: a,
      profiles: [
        {'id': a, 'username': 'svesht1', 'full_name': 'Свещеник Първи', 'rank': 'priest'},
        {'id': b, 'username': 'svesht2', 'full_name': 'Свещеник Втори', 'rank': 'priest'},
      ],
      churches: [
        {'id': ch, 'name': 'Примерен храм', 'settlement': 'Примерно село', 'municipality': 'Примерна', 'join_code': 'X'},
      ],
      members: [
        {'church_id': ch, 'user_id': a, 'role': 'manager', 'status': 'active'},
        {'church_id': ch, 'user_id': b, 'role': 'priest', 'status': 'active'},
      ],
      events: events,
      duties: duties,
      leaves: [
        {'id': 'l1', 'church_id': ch, 'user_id': b, 'start_date': _d(now.add(const Duration(days: 2))), 'end_date': _d(now.add(const Duration(days: 4))), 'status': 'approved'},
      ],
    );
}

Widget _frame(Widget body) => Builder(builder: (context) {
      final p = Palette.of(context);
      return DeskFrame(
        logoColor: Palette.yellow,
        onLogo: () {},
        chipIcon: '⛪',
        chipTitle: 'Примерен храм',
        chipSubtitle: 'Председател · Примерно село',
        searchHint: 'Търсене: събитие, човек, телефон, раздел…',
        search: (_) => const [],
        bell: 1,
        onBell: () {},
        userInitials: 'СП',
        userName: 'Свещеник Първи',
        userMenu: const [],
        items: const [
          DeskNavItem('home', Icons.home_outlined, 'Начало'),
          DeskNavItem('calendar', Icons.calendar_month_outlined, 'Календар'),
          DeskNavItem('chat', Icons.chat_bubble_outline_rounded, 'Чат'),
          DeskNavItem('church', Icons.church_outlined, 'Храм', section: 'Храм'),
          DeskNavItem('priests', Icons.groups_outlined, 'Свещеници'),
          DeskNavItem('leaves', Icons.beach_access_outlined, 'Почивки'),
          DeskNavItem('duties', Icons.shield_outlined, 'Дежурства'),
          DeskNavItem('cash', Icons.payments_outlined, 'Каса'),
          DeskNavItem('stock', Icons.inventory_2_outlined, 'Склад'),
          DeskNavItem('profile', Icons.person_outline_rounded, 'Профил', section: 'Аз'),
        ],
        current: 'calendar',
        onSelect: (_) {},
        footer: 'Кайрос за компютър · Beta',
        greeting: 'Добър вечер, Свещеник',
        statusText: 'обновено в 22:35',
        body: Theme(
          data: deskTheme(Theme.of(context), p),
          child: MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(.92)),
            child: Container(color: p.bg, child: body),
          ),
        ),
      );
    });

Widget _app(Palette pal, Widget home) => AppScope(
      state: _state(),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('bg'),
        supportedLocales: const [Locale('bg')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: buildTheme(pal),
        home: home,
      ),
    );

void main() {
  final fonts = Platform.environment['FONTS_DIR']!;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await initializeDateFormatting('bg');
    final r = Directory(fonts).listSync().whereType<File>().map((f) => f.path).toList();
    await _font('Roboto', r.where((p) => p.contains('Roboto')).toList());
    await _font('MaterialIcons', r.where((p) => p.contains('MaterialIcons')).toList());
  });

  Future<void> shot(WidgetTester t, String name, Widget w, Size size, {bool desk = true}) async {
    desktopShell.value = desk;
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 800));
    await t.pump(const Duration(milliseconds: 400));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('desk_calendar', (t) async =>
      shot(t, 'desk_calendar', _app(Palette.darkP, _frame(const CalendarScreen())), const Size(1600, 900)));
  testWidgets('desk_calendar_light', (t) async =>
      shot(t, 'desk_calendar_light', _app(Palette.light, _frame(const CalendarScreen())), const Size(1600, 900)));
  testWidgets('desk_home', (t) async =>
      shot(t, 'desk_home', _app(Palette.darkP, _frame(HomeScreen(openCalendar: () {}))), const Size(1600, 900)));
  testWidgets('desk_duties', (t) async =>
      shot(t, 'desk_duties', _app(Palette.darkP, _frame(const DutyScreen())), const Size(1600, 900)));
  testWidgets('desk_leaves', (t) async =>
      shot(t, 'desk_leaves', _app(Palette.darkP, _frame(const LeavesScreen())), const Size(1600, 900)));
  testWidgets('desk_priests', (t) async =>
      shot(t, 'desk_priests', _app(Palette.darkP, _frame(const DeskPriestsScreen())), const Size(1600, 900)));
  testWidgets('desk_hub', (t) async =>
      shot(t, 'desk_hub', _app(Palette.darkP, _frame(const ChurchHubScreen())), const Size(1600, 900)));
  testWidgets('desk_narrow', (t) async =>
      shot(t, 'desk_narrow', _app(Palette.darkP, _frame(const CalendarScreen())), const Size(1280, 760)));
  testWidgets('desk_form', (t) async {
    final st = _state();
    await shot(
        t,
        'desk_form',
        AppScope(
          state: st,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            locale: const Locale('bg'),
            supportedLocales: const [Locale('bg')],
            localizationsDelegates: const [
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            theme: buildTheme(Palette.darkP),
            home: _frame(Center(
                child: SizedBox(width: 760, height: 760, child: EventFormScreen(draft: st.newEventDraft(DateTime.now()))))),
          ),
        ),
        const Size(1600, 900));
  });
  testWidgets('desk_profile', (t) async =>
      shot(t, 'desk_profile', _app(Palette.darkP, _frame(const ProfileScreen())), const Size(1600, 900)));
  testWidgets('desk_chat', (t) async => shot(
      t,
      'desk_chat',
      _app(
          Palette.darkP,
          _frame(Builder(builder: (context) {
            final p = Palette.of(context);
            return DeskPage(
              title: 'Чат',
              subtitle: 'Чатът на храма и личните разговори с колегите',
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Container(
                  width: 330,
                  decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
                  child: ChatListScreen(selected: 'c', onOpen: (_) {}),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
                    clipBehavior: Clip.antiAlias,
                    child: const ChatScreen(thread: 'c'),
                  ),
                ),
              ]),
            );
          }))),
      const Size(1600, 900)));
  testWidgets('desk_leave_pick', (t) async {
    await shot(
        t,
        'desk_leave_pick',
        _app(
            Palette.darkP,
            _frame(Builder(builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                final n = DateTime.now();
                pickDateRangeWithNote(context,
                    firstDate: n,
                    lastDate: DateTime(n.year + 2),
                    initial: DateTimeRange(start: n.add(const Duration(days: 3)), end: n.add(const Duration(days: 9))),
                    title: 'Заявка за почивка',
                    saveText: 'Изпрати',
                    notePlaceholder: 'Бележка (по желание)');
              });
              return const SizedBox.expand();
            }))),
        const Size(1600, 900));
  });
  testWidgets('desk_time_pick', (t) async {
    await shot(
        t,
        'desk_time_pick',
        _app(
            Palette.darkP,
            _frame(Builder(builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                pickTime(context, initial: const TimeOfDay(hour: 10, minute: 0));
              });
              return const SizedBox.expand();
            }))),
        const Size(1600, 900));
  });
  testWidgets('desk_profile_look', (t) async {
    await shot(t, 'desk_profile_look', _app(Palette.darkP, _frame(const ProfileScreen())), const Size(1600, 900));
    await t.tap(find.text('Изглед'));
    await t.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/desk_profile_look.png'));
  });
  testWidgets('desk_news', (t) async {
    await shot(
        t,
        'desk_news',
        _app(
            Palette.darkP,
            _frame(Builder(builder: (context) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                showDeskNews(context, const {'calendar', 'cash', 'stock', 'leaves', 'chat'});
              });
              return const SizedBox.expand();
            }))),
        const Size(1600, 900));
  });
  testWidgets('mob_calendar', (t) async =>
      shot(t, 'mob_calendar', _app(Palette.darkP, const Scaffold(body: CalendarScreen())), const Size(400, 900), desk: false));
}
