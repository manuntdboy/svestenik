// Снимки на личното съобщение от Кайрос (с примерен текст).
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/app_state.dart';
import 'package:kairos/data/models.dart';
import 'package:kairos/theme.dart';
import 'package:kairos/widgets/requests.dart';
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

final _msg = Announcement(
  id: 'x',
  recipientId: 'y',
  title: 'Как върви работата с Кайрос?',
  body: 'Здравейте, отче. Виждам, че ползвате касата и склада. Има ли нещо, което Ви пречи или липсва?',
  createdAt: DateTime(2026, 12, 27, 18, 40),
  canReply: true,
);

Widget _app(Palette pal) => AppScope(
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
        home: Scaffold(
          appBar: AppBar(title: const Text('Начало')),
          body: ListView(padding: const EdgeInsets.all(16), children: [AnnouncementCard(item: _msg)]),
        ),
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

  Future<void> shot(WidgetTester t, String name, Widget w, {bool reply = false}) async {
    t.view.physicalSize = const Size(400, 560) * 2;
    t.view.devicePixelRatio = 2;
    await t.pumpWidget(w);
    await t.pump(const Duration(milliseconds: 500));
    if (reply) {
      await t.tap(find.text('Отговори'));
      await t.pump(const Duration(milliseconds: 500));
      await t.enterText(find.byType(TextField), 'Всичко е наред, благодаря.');
      await t.pump(const Duration(milliseconds: 300));
    }
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('out/$name.png'));
  }

  testWidgets('msg', (t) async => shot(t, 'msg', _app(Palette.light)));
  testWidgets('msg_dark', (t) async => shot(t, 'msg_dark', _app(Palette.darkP)));
  testWidgets('msg_reply', (t) async => shot(t, 'msg_reply', _app(Palette.light), reply: true));
}
