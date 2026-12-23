// Снимки на новите екрани (не е част от обикновените тестове).
// Пуска се ръчно от работния процес „Снимки“.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/screens/christmas.dart';
import 'package:kairos/screens/tour.dart';
import 'package:kairos/screens/survey.dart';
import 'package:kairos/screens/feedback.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

Widget _app(Palette pal, Widget home) => MaterialApp(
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
    );

// В тестовете бутоните иначе са с тестовия шрифт (квадратчета).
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

void main() {
  final fonts = Platform.environment['FONTS_DIR']!;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final r = Directory(fonts).listSync().whereType<File>().map((f) => f.path).toList();
    await _font('Roboto', r.where((p) => p.contains('Roboto')).toList());
    await _font('FlutterTest', r.where((p) => p.contains('Roboto-Medium') || p.contains('Roboto-Bold')).toList());
    await _font('MaterialIcons', r.where((p) => p.contains('MaterialIcons')).toList());
  });

  Future<void> shot(WidgetTester t, String name, Widget w, {Size size = const Size(400, 860)}) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 1500));
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  for (final (n, pal) in [('dark', Palette.darkP), ('light', Palette.light)]) {
    testWidgets('christmas_$n', (t) async {
      await shot(t, 'christmas_card_$n', _app(pal, const ChristmasCardScreen()));
    });
    testWidgets('newyear_$n', (t) async {
      await shot(t, 'newyear_card_$n', _app(pal, const NewYearCardScreen()));
    });
    testWidgets('bank_tour_$n', (t) async {
      await shot(t, 'bank_card_$n', _app(pal, const TourScreen(role: '', bankOnly: true)));
    });
    testWidgets('survey_$n', (t) async {
      final st = AppState()..isCreator = true;
      await shot(t, 'survey_$n', AppScope(state: st, child: _app(pal, const SurveyScreen())),
          size: const Size(360, 2700));
    });
    testWidgets('feedback_$n', (t) async {
      await shot(t, 'feedback_$n', AppScope(state: AppState(), child: _app(pal, const FeedbackScreen(viber: '0'))),
          size: const Size(400, 760));
    });
    testWidgets('home_bits_$n', (t) async {
      await shot(
          t,
          'home_bits_$n',
          _app(
              pal,
              Scaffold(
                body: Stack(children: [
                  ListView(padding: const EdgeInsets.fromLTRB(20, 24, 20, 20), children: const [
                    Text('Добър ден', style: TextStyle(fontSize: 15)),
                    Row(children: [
                      Flexible(
                          child: Text('Димитър Костадинов',
                              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800))),
                      SizedBox(width: 6),
                      FestiveStar(size: 30),
                    ]),
                    SizedBox(height: 16),
                    ChristmasBanner(),
                  ]),
                  const Positioned(top: 0, left: 0, right: 0, child: SnowOverlay()),
                ]),
              )),
          size: const Size(400, 400));
    });
  }
}
