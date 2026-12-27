// Снимки на личното съобщение от Кайрос (с примерен текст).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/theme.dart';
import 'package:kairos/screens/tour.dart';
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
    textTheme: t.textTheme.apply(fontFamily: 'Roboto'),
    primaryTextTheme: t.primaryTextTheme.apply(fontFamily: 'Roboto'),
    appBarTheme: t.appBarTheme.copyWith(
        titleTextStyle: (t.appBarTheme.titleTextStyle ?? t.textTheme.titleLarge)?.copyWith(fontFamily: 'Roboto')),
    filledButtonTheme: FilledButtonThemeData(style: t.filledButtonTheme.style!.copyWith(textStyle: f(18))),
    outlinedButtonTheme: OutlinedButtonThemeData(style: t.outlinedButtonTheme.style!.copyWith(textStyle: f(17))),
    textButtonTheme: TextButtonThemeData(style: t.textButtonTheme.style!.copyWith(textStyle: f(16))),
  );
}



Widget _app(Palette pal, Widget home) => AppScope(
      state: AppState(),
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

void main() {
  final fonts = Platform.environment['FONTS_DIR']!;
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    final r = Directory(fonts).listSync().whereType<File>().map((f) => f.path).toList();
    await _font('Roboto', r.where((p) => p.contains('Roboto')).toList());
    await _font('MaterialIcons', r.where((p) => p.contains('MaterialIcons')).toList());
  });

  Future<void> pages(WidgetTester t, String name, Widget w, int n) async {
    t.view.physicalSize = const Size(400, 860) * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 500));
    for (var i = 0; i < n; i++) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/${name}_$i.png'));
      if (i < n - 1) {
        await t.tap(find.text('Напред'));
        await t.pumpAndSettle();
      }
    }
  }

  testWidgets('news', (t) async => pages(
      t, 'news', _app(Palette.light, const TourScreen(role: '', news: true, newsCash: true, newsChair: true)), 3));
  testWidgets('office', (t) async => pages(t, 'office', _app(Palette.light, const TourScreen(role: '', officeChurch: 'c1')), 1));
}
