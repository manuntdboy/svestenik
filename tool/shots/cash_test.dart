// Снимки на личното съобщение от Кайрос (с примерен текст).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/data/models.dart';
import 'package:kairos/theme.dart';
import 'package:kairos/screens/cash.dart';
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


const _ch = 'c1';
final _cats = [
  for (final n in ['Кръщенета', 'Венчания', 'Опела', 'Тамян и брикети', 'Дарения каси'])
    CashCategory(id: n, churchId: _ch, book: CashBook.income, name: n),
];

final _entry = CashEntry(
  id: 'e1',
  churchId: _ch,
  book: CashBook.income,
  number: 48,
  amount: 30,
  category: 'Кръщенета',
  note: 'кръщене',
  date: DateTime(2026, 12, 28),
  createdBy: 'u1',
  createdAt: DateTime(2026, 12, 28, 9, 12),
  status: 'approved',
);

Widget _app(Palette pal, Widget home) => AppScope(
      state: AppState()..debugSeedCash(_ch, _cats, [CashHander(id: 'h1', churchId: _ch, name: 'Пангар 1')]),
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

  Future<void> shot(WidgetTester t, String name, Widget w, {bool open = false}) async {
    t.view.physicalSize = const Size(400, 900) * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 500));
    if (open) {
      await t.tap(find.byType(DropdownButtonFormField<String>).first);
      await t.pumpAndSettle();
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  Widget dflt(Widget w) => DefaultTextStyle.merge(style: const TextStyle(fontFamily: 'Roboto'), child: w);
  // ignore: unused_element
  void _x() {
  }

  testWidgets('cash_new', (t) async => shot(t, 'cash_new', _app(Palette.darkP, const CashEntryForm(holder: true))));
  testWidgets('cash_menu',
      (t) async => shot(t, 'cash_menu', _app(Palette.darkP, const CashEntryForm(holder: true)), open: true));
  testWidgets('cash_edit',
      (t) async => shot(t, 'cash_edit', _app(Palette.light, CashEntryForm(holder: true, editing: _entry))));
}
