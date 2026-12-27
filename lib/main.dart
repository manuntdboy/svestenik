import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'data/app_state.dart';
import 'data/error_report.dart';
import 'data/home_widgets.dart';
import 'data/web_update.dart';
import 'data/notifier.dart';
import 'data/push.dart';
import 'widgets/layout.dart';
import 'screens/change_password.dart';
import 'screens/church_connect.dart';
import 'screens/diocese.dart';
import 'screens/login.dart';
import 'screens/metro_shell.dart';
import 'widgets/call_watcher.dart';
import 'screens/privacy.dart';
import 'screens/shell.dart';
import 'theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // В браузъра десният бутон отваря менюто на Кайрос (напр. за съобщение), не това на браузъра.
  if (kIsWeb) unawaited(BrowserContextMenu.disableContextMenu());
  await initializeDateFormatting('bg');
  Intl.defaultLocale = 'bg';
  // В браузъра няма будилник и известия на телефона – само на Android.
  if (!kIsWeb) {
    await Notifier.init();
    await Push.init();
    await HomeWidgets.init();
  }
  WebUpdate.start();
  // Покана в храма: сайтът е отворен с ?kod=… – пазим кода до регистрацията.
  if (kIsWeb) await rememberJoinCodeFromUrl(Uri.base.queryParameters['kod']);
  // Откъде е дошъл (от „Свали Кайрос“: ?src=google|share|…&r=…) – записва се веднъж след регистрацията.
  if (kIsWeb) await rememberSignupSource(Uri.base.queryParameters['src'], Uri.base.queryParameters['r']);
  if (!supabaseConfigured) {
    runApp(const _NotConfiguredApp());
    return;
  }
  await Supabase.initialize(url: supabaseUrl, publishableKey: supabasePublishableKey);
  ErrorReport.install();
  final state = AppState();
  await state.load();
  runApp(AppScope(state: state, child: const SvestenikApp()));
}

class SvestenikApp extends StatelessWidget {
  const SvestenikApp({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return MaterialApp(
      title: 'Кайрос',
      debugShowCheckedModeBanner: false,
      locale: const Locale('bg'),
      supportedLocales: const [Locale('bg')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: s.themeMode,
      theme: buildTheme(Palette.light),
      darkTheme: buildTheme(Palette.darkP),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        // Шрифтът се съобразява с ширината на екрана: на тесни телефони
        // (или при голям системен шрифт) се смалява, за да не се чупят
        // бутоните на два реда. Основа – 400 логически точки ширина.
        final widthFactor = (mq.size.width / 400).clamp(0.8, 1.0);
        // Системният шрифт се приема до 1.0× на тесен екран (320) и до 1.3× на широк (400+);
        // настройката „Размер на текста“ в Кайрос се прилага отгоре.
        final systemCap = 1.0 + (widthFactor - 0.8) * 1.5;
        final scale = mq.textScaler.scale(1).clamp(0.8, systemCap) * s.textScale * widthFactor;
        final body = MediaQuery(
          data: mq.copyWith(
            alwaysUse24HourFormat: true,
            textScaler: TextScaler.linear(scale.toDouble()),
          ),
          child: kIsWeb
              ? Stack(children: [
                  child!,
                  // Нова версия на сайта – бутон „Обнови“ долу вляво.
                  ValueListenableBuilder<bool>(
                    valueListenable: WebUpdate.available,
                    builder: (context, on, _) => !on
                        ? const SizedBox.shrink()
                        : Positioned(
                            left: 16,
                            bottom: 16,
                            child: Material(
                              elevation: 6,
                              borderRadius: BorderRadius.circular(12),
                              color: const Color(0xFFF2C230),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: WebUpdate.reload,
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                                    Icon(Icons.refresh_rounded, color: Color(0xFF12161C)),
                                    SizedBox(width: 8),
                                    Text('Има нова версия – Обнови',
                                        style: TextStyle(
                                            color: Color(0xFF12161C), fontWeight: FontWeight.w700, fontSize: 16)),
                                  ]),
                                ),
                              ),
                            ),
                          ),
                  ),
                ])
              : child!,
        );
        // Широк екран: изгледът за компютър (меню отстрани) заема целия прозорец,
        // а всичко останало (вход, регистрация, тесен прозорец) стои в колона в средата.
        if (mq.size.width <= 700) return body;
        return ValueListenableBuilder<bool>(
          valueListenable: desktopShell,
          builder: (context, desk, _) => desk
              ? body
              : ColoredBox(
                  color: const Color(0xFF0B0E13),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: body,
                    ),
                  ),
                ),
        );
      },
      home: const RootGate(),
    );
  }
}

/// Избира началния екран според състоянието: вход, свързване с храм или табло.
class RootGate extends StatelessWidget {
  const RootGate({super.key});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.loading) {
      return const Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Зареждане…', style: TextStyle(fontSize: 18)),
          ]),
        ),
      );
    }
    if (!s.isLoggedIn) return const LoginScreen();
    if (s.currentUser?.suspended == true) return const _SuspendedScreen();
    if (s.mustChangePassword) return const ChangePasswordScreen(forced: true);
    if (s.needsPrivacy) return const PrivacyConsentScreen();
    // Митрополитът – собствен изглед в пурпур и злато (може да мине към храма си).
    // Пурпурът е само за митрополита; останалите от митрополията – мастилено
    // синьо и сребро. CallWatcher показва „Митрополитът ви вика“.
    if (s.showMetro) {
      return CallWatcher(child: s.isMetropolitan ? metroTheme(const MetroShell()) : adminTheme(const MetroShell()));
    }
    if (s.currentChurch == null) return const ChurchConnectScreen();
    // Ключът кара таблото да започне отначало при смяна на потребител или храм.
    return CallWatcher(child: Shell(key: ValueKey('${s.currentUser!.id}-${s.currentChurch!.id}')));
  }
}

/// Показва се само ако приложението е изградено без адрес на сървъра.
class _NotConfiguredApp extends StatelessWidget {
  const _NotConfiguredApp();

  @override
  Widget build(BuildContext context) => const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          body: Padding(
            padding: EdgeInsets.all(24),
            child: Center(
              child: Text(
                'Тази версия е изградена без връзка към сървъра (липсват SUPABASE_URL '
                'и SUPABASE_PUBLISHABLE_KEY в GitHub Secrets).',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18),
              ),
            ),
          ),
        ),
      );
}

/// Профилът е временно спрян от създателя. Проверява сам на 20 секунди,
/// така че след „Пусни профила“ приложението продължава без рестарт.
class _SuspendedScreen extends StatefulWidget {
  const _SuspendedScreen();

  @override
  State<_SuspendedScreen> createState() => _SuspendedScreenState();
}

class _SuspendedScreenState extends State<_SuspendedScreen> {
  Timer? _t;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 20), (_) => _check());
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    if (_busy || !mounted) return;
    setState(() => _busy = true);
    try {
      await AppScope.read(context).refresh();
    } catch (_) {}
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Icon(Icons.pause_circle_rounded, size: 56),
            const SizedBox(height: 16),
            const Text('Профилът е временно спрян', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            const Text('Свържете се с председателя на храма или със създателя на Кайрос. '
                'Щом профилът бъде пуснат, приложението продължава само.', style: TextStyle(fontSize: 18)),
            const SizedBox(height: 24),
            Wrap(spacing: 12, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: _busy ? null : _check,
                icon: _busy
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh_rounded),
                label: const Text('Провери отново'),
              ),
              OutlinedButton.icon(
                onPressed: () => AppScope.read(context).logout(),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('Изход'),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}
