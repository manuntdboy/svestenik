// Снимки „преди/след“: един и същ файл се пуска върху две версии на кода.
// Само примерни имена – хранилището е публично.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/screens/feedback.dart';
import 'package:kairos/screens/login.dart';
import 'package:kairos/screens/survey.dart';
import 'package:kairos/screens/tour.dart';
import 'package:kairos/theme.dart';
import 'package:kairos/widgets/desk_chrome.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

ThemeData _t(Palette pal) {
  final t = buildTheme(pal);
  WidgetStatePropertyAll<TextStyle> f(double sz) =>
      WidgetStatePropertyAll(TextStyle(fontFamily: 'Roboto', fontSize: sz, fontWeight: FontWeight.w700));
  return t.copyWith(
    filledButtonTheme: FilledButtonThemeData(style: t.filledButtonTheme.style!.copyWith(textStyle: f(18))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: t.outlinedButtonTheme.style!.copyWith(textStyle: f(17))),
    textButtonTheme: TextButtonThemeData(style: t.textButtonTheme.style!.copyWith(textStyle: f(16))),
  );
}

Widget _app(Palette pal, Widget home) => AppScope(
      state: AppState()..isCreator = true,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        locale: const Locale('bg'),
        supportedLocales: const [Locale('bg')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        theme: _t(pal),
        home: home,
      ),
    );

Widget _desk() {
  Widget t(String s, {bool b = false}) =>
      Text(s, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontWeight: b ? FontWeight.w700 : null));
  return DeskFrame(
    logoColor: const Color(0xFF2F5D8C),
    onLogo: () {},
    chipIcon: '⛪',
    chipTitle: 'Примерен храм',
    chipSubtitle: 'председател',
    searchHint: 'Търсене – служби, хора, каса…',
    search: (_) => const [],
    userInitials: 'ПС',
    userName: 'Примерен свещеник',
    userMenu: const [],
    items: const [
      DeskNavItem('home', Icons.home_rounded, 'Начало'),
      DeskNavItem('calendar', Icons.calendar_month_rounded, 'Календар'),
      DeskNavItem('chat', Icons.forum_rounded, 'Чат'),
      DeskNavItem('priests', Icons.groups_rounded, 'Свещеници', section: 'Храм'),
      DeskNavItem('leaves', Icons.beach_access_rounded, 'Почивки'),
      DeskNavItem('duties', Icons.event_available_rounded, 'Дежурства'),
      DeskNavItem('cash', Icons.payments_rounded, 'Каса'),
      DeskNavItem('stock', Icons.inventory_2_rounded, 'Склад'),
      DeskNavItem('profile', Icons.person_rounded, 'Профил', section: 'Аз'),
    ],
    current: 'cash',
    onSelect: (_) {},
    footer: 'Кайрос за компютър · Beta',
    body: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Text('Каса', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
        const SizedBox(height: 16),
        DeskTable(
          columns: const [('№', 1), ('Дата', 2), ('Категория', 5), ('Въвел', 3), ('Начин', 2), ('Сума', 2)],
          numeric: const [5],
          rows: [
            [t('П-12', b: true), t('27.12'), t('Свещи'), t('Свещеник 1'), t('в брой'), t('86,40 €')],
            [t('П-11', b: true), t('26.12'), t('Кръщене'), t('Свещеник 2'), t('в брой'), t('50,00 €')],
            [t('Р-4', b: true), t('23.12'), t('Ток'), t('Свещеник 1'), t('банка'), t('112,30 €')],
          ],
        ),
      ]),
    ),
  );
}

void main() {
  final fonts = Platform.environment['FONTS_DIR']!;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final r = Directory(fonts).listSync().whereType<File>().map((f) => f.path).toList();
    await _font('Roboto', r.where((p) => p.contains('Roboto')).toList());
    await _font('MaterialIcons', r.where((p) => p.contains('MaterialIcons')).toList());
  });

  Future<void> shot(WidgetTester t, String name, Widget w, Size size) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 800));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('desk', (t) async => shot(t, 'desk', _app(Palette.light, _desk()), const Size(1200, 640)));
  testWidgets('desk_dark', (t) async => shot(t, 'desk_dark', _app(Palette.darkP, _desk()), const Size(1200, 640)));
  testWidgets('login', (t) async => shot(t, 'login', _app(Palette.light, const LoginScreen()), const Size(400, 860)));
  testWidgets('survey', (t) async => shot(t, 'survey', _app(Palette.light, const SurveyScreen()), const Size(400, 1000)));
  testWidgets('survey_desktop', (t) async {
    await shot(t, 'survey_desktop', _app(Palette.light, const SurveyScreen()), const Size(400, 2900));
    await t.tap(find.text('И двете'));
    await t.pump(const Duration(milliseconds: 300));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/survey_desktop.png'));
  });
  testWidgets('feedback', (t) async =>
      shot(t, 'feedback', _app(Palette.light, const FeedbackScreen(viber: '0')), const Size(400, 760)));
  testWidgets('bank', (t) async =>
      shot(t, 'bank', _app(Palette.light, const TourScreen(role: '', bankOnly: true)), const Size(400, 860)));
}
