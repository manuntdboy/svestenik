import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/home_widgets.dart';
import '../data/notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import 'diocese.dart';
import '../widgets/cash_lock.dart';
import '../widgets/common.dart';
import '../widgets/desk_news.dart';
import '../widgets/desk_ui.dart';
import '../widgets/layout.dart' show desktopShell, tapH, deskGoTo;
import 'church_connect.dart';
import 'change_password.dart';
import 'creator.dart';
import 'feedback.dart';
import 'help.dart';
import 'invite.dart';
import 'privacy.dart';
import 'my_profile.dart';
import 'tour.dart';
import '../widgets/whats_new.dart' show buildNumber, isTestBuild;

/// Viber на създателя за обратна връзка (само в тестовата версия).
const _feedbackViber = '+359888177738';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    if (desktopShell.value) return const _DeskProfile();
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final u = s.currentUser!;

    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));

    Widget row(IconData icon, String title, String subtitle, VoidCallback onTap, [Color? c]) => ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(color: p.chipBg, shape: BoxShape.circle),
            child: Icon(icon, size: 20, color: c ?? p.text),
          ),
          title: Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          subtitle: subtitle.isEmpty ? null : Text(subtitle, style: TextStyle(fontSize: 14, color: p.textMuted)),
          trailing: Icon(Icons.chevron_right_rounded, color: p.textMuted),
          onTap: onTap,
        );

    final metroLabel = s.isMetropolitan ? 'Митрополитски изглед' : s.isAdmin ? 'Митрополия' : 'Епархия';
    final metroRoles = s.myStaff
        .map((e) => e.role == StaffRole.employee ? (e.title ?? e.role.label) : e.role.label)
        .toSet()
        .join(' · ');
    final rows = <Widget>[
      if (s.myStaff.isNotEmpty && (s.hasDioceseView || s.isAdmin))
        row(Icons.account_balance_outlined, metroLabel, metroRoles,
            () => s.isAdmin ? s.setMetroMode(true) : go(const DioceseScreen())),
      row(Icons.palette_outlined, 'Изглед', 'Тема и размер на буквите', () => go(const _AppearanceScreen()), const Color(0xFF2BA3A3)),
      row(Icons.notifications_outlined, 'Известия и аларма',
          kIsWeb ? 'На това устройство' : 'Проба и уиджети', () => go(const _NotifyScreen()), const Color(0xFFE08A3C)),
      if (s.holdsAnyCash)
        row(Icons.lock_outline_rounded, 'Каса и склад', 'ПИН и напомняне', () => go(const _CashSettingsScreen()), const Color(0xFF3A9D5D)),
      row(Icons.help_outline_rounded, 'Помощ', 'Как работи, обратна връзка', () => go(const _HelpHubScreen()), const Color(0xFF5B8DEF)),
      row(Icons.shield_outlined, 'Профил и сигурност', 'Парола, лични данни', () => go(const _SecurityScreen()), const Color(0xFFD46A9A)),
      row(Icons.add_circle_outline_rounded, 'Добави още един храм', '',
          () => go(const ChurchConnectScreen(pushed: true)), const Color(0xFF6C8CF5)),
    ];

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        const Text('Профил',
            style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
        const SizedBox(height: 12),
        Material(
          color: p.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => go(const MyProfileScreen()),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(u.fullName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                    Text('@${u.username}', style: TextStyle(fontSize: 16, color: p.textMuted)),
                    if (u.email.isNotEmpty) Text(u.email, style: TextStyle(fontSize: 16, color: p.textMuted)),
                    const SizedBox(height: 4),
                    Text('Моят профил', style: TextStyle(fontSize: 16, color: p.primary, fontWeight: FontWeight.w700)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textMuted),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 12),
        SurfaceCard(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, indent: 56, color: p.border),
              rows[i],
            ],
          ]),
        ),
        const SizedBox(height: 24),
        OutlinedButton(
          style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(52))),
          onPressed: () => s.logout(),
          child: const Text('Изход'),
        ),
        const SizedBox(height: 14),
        // За профила на създателя (решава сървърът) дълго натискане тук отваря „Кайрос в числа“.
        GestureDetector(
          onLongPress: s.isCreator ? () => go(const CreatorScreen()) : null,
          onSecondaryTap: s.isCreator ? () => go(const CreatorScreen()) : null,
          child: Text('Кайрос${buildNumber > 0 ? ' · версия $buildNumber' : ''} · данните са в ЕС (Франкфурт)',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.textMuted)),
        ),
      ],
    );
  }
}

/// Общ вид на подекраните в „Профил“.
class _Sub extends StatelessWidget {
  final String title;
  final List<Widget> children;
  const _Sub(this.title, this.children);

  @override
  Widget build(BuildContext context) => DeskPaneScope.of(context)
      ? ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 28), children: children)
      : Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 32), children: children),
          ),
        ),
      );
}

Widget _heading(String t) => Padding(
      padding: EdgeInsets.only(top: desktopShell.value ? 20 : 18, bottom: 8),
      child: Text(t, style: TextStyle(fontSize: desktopShell.value ? 14 : 18, fontWeight: FontWeight.w700)),
    );

ButtonStyle get _segStyle => SegmentedButton.styleFrom(
      minimumSize: Size(44, desktopShell.value ? 38 : 52),
      textStyle: TextStyle(fontSize: desktopShell.value ? 13.5 : 16, fontWeight: FontWeight.w700),
      shape: desktopShell.value ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)) : null,
    );

class _AppearanceScreen extends StatelessWidget {
  const _AppearanceScreen();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (desktopShell.value) return const _DeskAppearance();
    return _Sub('Изглед', [
      _heading('Тема'),
      SegmentedButton<ThemeMode>(
        showSelectedIcon: false,
        style: _segStyle,
        segments: const [
          ButtonSegment(value: ThemeMode.system, label: Text('Като телефона')),
          ButtonSegment(value: ThemeMode.light, label: Text('Светла')),
          ButtonSegment(value: ThemeMode.dark, label: Text('Тъмна')),
        ],
        selected: {s.themeMode},
        onSelectionChanged: (v) => s.setThemeMode(v.first),
      ),
      _heading('Размер на текста'),
      SegmentedButton<double>(
        showSelectedIcon: false,
        style: _segStyle,
        segments: const [
          ButtonSegment(value: 1.0, label: Text('Обичаен')),
          ButtonSegment(value: 1.15, label: Text('Голям')),
          ButtonSegment(value: 1.3, label: Text('Много голям')),
        ],
        selected: {s.textScale},
        onSelectionChanged: (v) => s.setTextScale(v.first),
      ),
      // Само за хората, които са и в митрополията.
      if (s.isAdmin && s.myChurches.isNotEmpty) ...[
        _heading('Кайрос започва от'),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: _segStyle,
          segments: const [
            ButtonSegment(value: true, label: Text('Митрополия'), icon: Icon(Icons.account_balance_outlined)),
            ButtonSegment(value: false, label: Text('Храм'), icon: Icon(Icons.church_outlined)),
          ],
          selected: {s.startsInMetro},
          onSelectionChanged: (v) => s.setStartMetro(v.first),
        ),
      ],
      _heading('Кайрос се отваря в'),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        style: _segStyle,
        segments: const [
          ButtonSegment(value: false, label: Text('Календар'), icon: Icon(Icons.calendar_month_outlined)),
          ButtonSegment(value: true, label: Text('Начало'), icon: Icon(Icons.home_outlined)),
        ],
        selected: {s.startHome},
        onSelectionChanged: (v) => s.setStartHome(v.first),
      ),
    ]);
  }
}

class _NotifyScreen extends StatelessWidget {
  const _NotifyScreen();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    return _Sub('Известия и аларма', [
      if (kIsWeb) ...[
        if (s.webPush != 'not-configured') ...[
          _heading('Известия на това устройство'),
          const _WebPushCard(),
        ],
        const SizedBox(height: 12),
        Text('Напомнянията преди служба и алармата са в приложението за Android.',
            style: TextStyle(fontSize: 14, color: p.textMuted)),
      ] else ...[
        _heading('Напомняния'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Напомнянията идват като известия на телефона, дори когато приложението е затворено.',
                  style: TextStyle(fontSize: 16, color: p.textMuted)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  await Notifier.requestPermissions();
                  final on = await Notifier.notificationsEnabled();
                  if (!context.mounted) return;
                  if (on) {
                    await Notifier.test();
                    if (context.mounted) showMessage(context, 'След 10 секунди ще дойде пробно известие.');
                  } else {
                    showMessage(context,
                        'Известията са изключени. Включете ги от Настройки → Приложения → Кайрос → Известия.');
                  }
                },
                child: const Text('Пробно известие'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () async {
                  await Notifier.requestAlarmPermissions();
                  final on = await Notifier.notificationsEnabled();
                  if (!context.mounted) return;
                  if (on) {
                    final ok = await Notifier.testAlarm();
                    if (context.mounted) {
                      showMessage(
                          context,
                          ok
                              ? 'След 10 секунди ще звънне пробна аларма. Спира се с „Спри“.'
                              : 'Алармата не можа да се нагласи.');
                    }
                  } else {
                    showMessage(context,
                        'Известията са изключени. Включете ги от Настройки → Приложения → Кайрос → Известия.');
                  }
                },
                child: const Text('Пробна аларма'),
              ),
            ],
          ),
        ),
        if (HomeWidgets.supported) ...[
          _heading('Уиджети на началния екран'),
          const _WidgetSettings(),
        ],
      ],
    ]);
  }
}

class _CashSettingsScreen extends StatelessWidget {
  const _CashSettingsScreen();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return _Sub('Каса и склад', [
      const SizedBox(height: 8),
      SurfaceCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(s.cashPinSet ? Icons.lock_rounded : Icons.lock_open_rounded),
            title: Text(s.cashPinSet ? 'ПИН за касата и склада: зададен' : 'ПИН за касата и склада'),
            subtitle: const Text('На компютъра касата и складът питат за ПИН. След 5 минути без движение се заключват.'),
            trailing: TextButton(
              onPressed: () => setCashPinDialog(context),
              child: Text(s.cashPinSet ? 'Смени' : 'Задай'),
            ),
          ),
          if (s.cashPinSet)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => resetCashPinDialog(context), child: const Text('Забравих ПИН-а')),
            ),
          if (!kIsWeb && s.cashPinSet)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.cashPinOnPhone,
              title: const Text('Питай за ПИН и на телефона'),
              onChanged: s.setCashPinOnPhone,
            ),
          if (!kIsWeb)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: s.cashCloseRemind,
              title: const Text('Напомняне „Приключете касата“'),
              subtitle: const Text('Последния ден от месеца в 18:00, ако месецът още не е приключен.'),
              onChanged: s.setCashCloseRemind,
            ),
        ]),
      ),
    ]);
  }
}

class _HelpHubScreen extends StatelessWidget {
  const _HelpHubScreen();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return _Sub('Помощ', [
      const SizedBox(height: 8),
      SurfaceCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          ListTile(
            leading: Icon(Icons.help_outline_rounded, color: p.primary),
            title: const Text('Как работи Кайрос'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => go(const HelpScreen()),
          ),
          Divider(height: 1, indent: 56, color: p.border),
          ListTile(
            leading: Icon(Icons.slideshow_rounded, color: p.primary),
            title: const Text('Повтори обиколката'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => openTour(context),
          ),
          if (desktopShell.value) ...[
            Divider(height: 1, indent: 56, color: p.border),
            ListTile(
              leading: Icon(Icons.auto_awesome_outlined, color: p.primary),
              title: const Text('Какво е новото на компютъра'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final d = await showDeskNews(context, const {'calendar', 'cash', 'stock', 'leaves', 'chat'});
                if (d != null && d != 'search') deskGoTo.value = d;
              },
            ),
          ],
          Divider(height: 1, indent: 56, color: p.border),
          ListTile(
            leading: Icon(Icons.share_outlined, color: p.primary),
            title: const Text('Препоръчай Кайрос'),
            subtitle: const Text('На свещеници от други храмове – по Viber или с QR код.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => go(const InviteScreen()),
          ),
          Divider(height: 1, indent: 56, color: p.border),
          ListTile(
            leading: Icon(Icons.chat_bubble_outline_rounded, color: p.primary),
            title: const Text('Обратна връзка'),
            subtitle: const Text('Грешка, идея или въпрос – пишете на създателя.'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => go(FeedbackScreen(viber: isTestBuild ? _feedbackViber : null)),
          ),
        ]),
      ),
      const SizedBox(height: 16),
      // „За приложението“ – създател и версия. За профила на създателя дълго натискане отваря „Кайрос в числа“.
      GestureDetector(
        onLongPress: s.isCreator ? () => go(const CreatorScreen()) : null,
        onSecondaryTap: s.isCreator ? () => go(const CreatorScreen()) : null,
        child: SurfaceCard(
          child: Row(children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.asset('assets/logo-kairos.png', width: 52, height: 52),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('За приложението', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                const SizedBox(height: 2),
                Text('Кайрос${buildNumber > 0 ? ' · версия $buildNumber' : ''}',
                    style: TextStyle(fontSize: 16, color: p.textMuted)),
                const SizedBox(height: 4),
                const Text('Димитър Костадинов (създател)',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
              ]),
            ),
          ]),
        ),
      ),
    ]);
  }
}

class _SecurityScreen extends StatelessWidget {
  const _SecurityScreen();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    return _Sub('Профил и сигурност', [
      const SizedBox(height: 8),
      SurfaceCard(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Column(children: [
          ListTile(
            leading: Icon(Icons.key_rounded, color: p.primary),
            title: const Text('Смени паролата'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => go(const ChangePasswordScreen()),
          ),
          Divider(height: 1, indent: 56, color: p.border),
          ListTile(
            leading: Icon(Icons.privacy_tip_outlined, color: p.primary),
            title: const Text('Лични данни и поверителност'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => go(const PrivacyScreen()),
          ),
        ]),
      ),
    ]);
  }
}

/// Уиджетите: как се слагат и „Скрий за кого е“.
class _WidgetSettings extends StatefulWidget {
  const _WidgetSettings();

  @override
  State<_WidgetSettings> createState() => _WidgetSettingsState();
}

class _WidgetSettingsState extends State<_WidgetSettings> {
  bool _hide = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _hide = p.getBool(HomeWidgets.kHideNames) ?? false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(
            'Задръжте пръст на празно място на началния екран → „Уиджети“ → Кайрос. '
            'Има три: „Следващо“, „Днес и утре“ (с дежурния) и „Месец“. Докосване отваря деня.',
            style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.35)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: _hide,
          title: const Text('Скрий за кого е събитието'),
          subtitle: const Text('На началния екран се виждат само видът, часът и свещеникът.'),
          onChanged: (v) async {
            setState(() => _hide = v);
            final prefs = await SharedPreferences.getInstance();
            await prefs.setBool(HomeWidgets.kHideNames, v);
            if (context.mounted) await HomeWidgets.publish(AppScope.read(context));
          },
        ),
      ]),
    );
  }
}

/// Сайтът: известия в браузъра (компютър, iPhone от началния екран).
class _WebPushCard extends StatefulWidget {
  const _WebPushCard();

  @override
  State<_WebPushCard> createState() => _WebPushCardState();
}

class _WebPushCardState extends State<_WebPushCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    final (icon, text) = switch (s.webPush) {
      'granted' => (Icons.notifications_active_rounded, 'Включени – известията идват на това устройство.'),
      'denied' => (Icons.notifications_off_rounded,
          'Блокирани в браузъра. Разрешете ги от иконата вляво от адреса на сайта и презаредете.'),
      'ios-install' => (Icons.ios_share_rounded,
          'На iPhone: Сподели → „Добави към началния екран“. Отворете Кайрос оттам и натиснете „Включи известията“.'),
      'unsupported' => (Icons.notifications_off_outlined, 'Този браузър не поддържа известия.'),
      _ => (Icons.notifications_none_rounded,
          'Нови събития, одобрения, чат и повиквания – като известия, и когато сайтът е затворен.'),
    };
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, color: s.webPush == 'granted' ? p.primary : p.textMuted),
          const SizedBox(width: 12),
          Expanded(child: Text(text, style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.35))),
        ]),
        if (s.webPush == 'default') ...[
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.notifications_active_rounded),
            label: const Text('Включи известията'),
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final ok = await s.registerWebPush(ask: true);
                    if (mounted) setState(() => _busy = false);
                    if (context.mounted) {
                      showMessage(context, ok ? 'Известията са включени.' : 'Известията не са включени.');
                    }
                  },
          ),
        ],
      ]),
    );
  }
}


// ─────────────────────────── компютър ───────────────────────────

/// „Профил“ на компютъра: вляво – кой сте и менюто с настройките,
/// вдясно – избраната настройка, без да се отваря нов екран.
class _DeskProfile extends StatefulWidget {
  const _DeskProfile();
  @override
  State<_DeskProfile> createState() => _DeskProfileState();
}

class _DeskProfileState extends State<_DeskProfile> {
  String _sel = 'me';

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final u = s.currentUser!;
    void go(Widget page) => Navigator.push(context, MaterialPageRoute(builder: (_) => page));
    final metroLabel = s.isMetropolitan ? 'Митрополитски изглед' : s.isAdmin ? 'Митрополия' : 'Епархия';
    final metroRoles = s.myStaff
        .map((e) => e.role == StaffRole.employee ? (e.title ?? e.role.label) : e.role.label)
        .toSet()
        .join(' · ');
    // (ключ, икона, цвят, заглавие, пояснение, екран)
    final items = <(String, IconData, Color, String, String, Widget)>[
      ('me', Icons.badge_outlined, p.primary, 'Моят профил', 'Снимка, телефон, имен ден', const MyProfileScreen()),
      ('look', Icons.palette_outlined, const Color(0xFF2BA3A3), 'Изглед', 'Тема и размер на текста', const _AppearanceScreen()),
      ('notify', Icons.notifications_outlined, const Color(0xFFE08A3C), 'Известия', 'На този компютър', const _NotifyScreen()),
      if (s.holdsAnyCash)
        ('cash', Icons.lock_outline_rounded, const Color(0xFF3A9D5D), 'Каса и склад', 'ПИН и заключване', const _CashSettingsScreen()),
      ('security', Icons.shield_outlined, const Color(0xFFD46A9A), 'Профил и сигурност', 'Парола, лични данни', const _SecurityScreen()),
      ('help', Icons.help_outline_rounded, const Color(0xFF5B8DEF), 'Помощ', 'Как работи, обратна връзка', const _HelpHubScreen()),
    ];
    if (!items.any((x) => x.$1 == _sel)) _sel = 'me';
    final cur = items.firstWhere((x) => x.$1 == _sel);
    final initials = u.fullName.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).take(2).map((x) => x[0]).join().toUpperCase();
    final photo = s.myPhoto;

    final left = SizedBox(
      width: 290,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DeskPanel(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: p.primary.withValues(alpha: .18),
                image: photo == null ? null : DecorationImage(image: MemoryImage(photo), fit: BoxFit.cover),
              ),
              alignment: Alignment.center,
              child: photo == null
                  ? Text(initials, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.primary))
                  : null,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(withRank(u.rank, u.fullName),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                Text('@${u.username}', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                if (u.email.isNotEmpty)
                  Text(u.email, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        DeskPanel(
          padding: const EdgeInsets.all(6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final it in items)
              DeskNavTile(
                icon: it.$2,
                color: it.$3,
                title: it.$4,
                subtitle: it.$5,
                selected: it.$1 == _sel,
                onTap: () => setState(() => _sel = it.$1),
              ),
            Divider(height: 13, color: p.border),
            if (s.myStaff.isNotEmpty && (s.hasDioceseView || s.isAdmin))
              DeskNavTile(
                icon: Icons.account_balance_outlined,
                color: p.textMuted,
                title: metroLabel,
                subtitle: metroRoles,
                external: true,
                onTap: () => s.isAdmin ? s.setMetroMode(true) : go(const DioceseScreen()),
              ),
            DeskNavTile(
              icon: Icons.add_circle_outline_rounded,
              color: const Color(0xFF6C8CF5),
              title: 'Добави още един храм',
              external: true,
              onTap: () => go(const ChurchConnectScreen(pushed: true)),
            ),
            DeskNavTile(
              icon: Icons.logout_rounded,
              color: const Color(0xFFB23A3A),
              title: 'Изход',
              onTap: () async {
                if (await confirm(context, 'Изход от Кайрос?', 'Ще трябва да влезете отново с потребителско име и парола.', 'Изход')) {
                  s.logout();
                }
              },
            ),
          ]),
        ),
        const Spacer(),
        GestureDetector(
          onLongPress: s.isCreator ? () => go(const CreatorScreen()) : null,
          onSecondaryTap: s.isCreator ? () => go(const CreatorScreen()) : null,
          child: Text('Кайрос${buildNumber > 0 ? ' · версия $buildNumber' : ''}\nданните са в ЕС (Франкфурт)',
              textAlign: TextAlign.center, style: TextStyle(fontSize: 11.5, height: 1.4, color: p.textMuted)),
        ),
      ]),
    );

    final right = Container(
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 14),
          child: Row(children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(color: cur.$3.withValues(alpha: p.dark ? .18 : .14), borderRadius: BorderRadius.circular(8)),
              child: Icon(cur.$2, size: 19, color: cur.$3),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(cur.$4, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              Text(cur.$5, style: TextStyle(fontSize: 12.5, color: p.textMuted)),
            ]),
          ]),
        ),
        Divider(height: 1, color: p.border),
        Expanded(
          child: DeskPaneScope(
            child: Material(
              type: MaterialType.transparency,
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 720),
                  child: KeyedSubtree(key: ValueKey(_sel), child: cur.$6),
                ),
              ),
            ),
          ),
        ),
      ]),
    );

    return DeskPage(
      title: 'Профил',
      subtitle: 'Вашите данни и настройките на Кайрос',
      child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        left,
        const SizedBox(width: 16),
        Expanded(child: right),
      ]),
    );
  }
}

/// „Изглед“ на компютъра: темата като три картинки, размерът на текста – с пример.
class _DeskAppearance extends StatelessWidget {
  const _DeskAppearance();

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    Widget themeCard(ThemeMode m, String label, String sub) {
      final on = s.themeMode == m;
      Widget mini(Palette x) => Container(
            decoration: BoxDecoration(color: x.bg, borderRadius: BorderRadius.circular(5), border: Border.all(color: x.border)),
            padding: const EdgeInsets.all(5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(width: 18, decoration: BoxDecoration(color: x.surface, borderRadius: BorderRadius.circular(3))),
              const SizedBox(width: 5),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Container(height: 7, width: 30, decoration: BoxDecoration(color: x.text.withValues(alpha: .7), borderRadius: BorderRadius.circular(2))),
                  const SizedBox(height: 5),
                  Expanded(child: Container(decoration: BoxDecoration(color: x.surface, borderRadius: BorderRadius.circular(3), border: Border.all(color: x.border)))),
                  const SizedBox(height: 4),
                  Align(alignment: Alignment.centerRight, child: Container(height: 7, width: 22, decoration: BoxDecoration(color: x.primary, borderRadius: BorderRadius.circular(2)))),
                ]),
              ),
            ]),
          );
      final preview = switch (m) {
        ThemeMode.light => mini(Palette.light),
        ThemeMode.dark => mini(Palette.darkP),
        _ => Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: mini(Palette.light)),
            const SizedBox(width: 4),
            Expanded(child: mini(Palette.darkP)),
          ]),
      };
      return Expanded(
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => s.setThemeMode(m),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: on ? p.primary.withValues(alpha: .08) : p.surfaceAlt,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: on ? p.primary : p.border, width: on ? 1.6 : 1),
              ),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(height: 74, child: preview),
                const SizedBox(height: 10),
                Row(children: [
                  Icon(on ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                      size: 17, color: on ? p.primary : p.textMuted),
                  const SizedBox(width: 7),
                  Text(label, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 24, top: 1),
                  child: Text(sub, style: TextStyle(fontSize: 11.5, color: p.textMuted)),
                ),
              ]),
            ),
          ),
        ),
      );
    }

    return ListView(padding: const EdgeInsets.fromLTRB(24, 4, 24, 28), children: [
      _heading('Тема'),
      Row(children: [
        themeCard(ThemeMode.system, 'Като системата', 'Следва компютъра'),
        const SizedBox(width: 10),
        themeCard(ThemeMode.light, 'Светла', 'Удобна през деня'),
        const SizedBox(width: 10),
        themeCard(ThemeMode.dark, 'Тъмна', 'По-меко за очите вечер'),
      ]),
      _heading('Размер на текста'),
      Row(children: [
        Expanded(
          child: SegmentedButton<double>(
            showSelectedIcon: false,
            style: _segStyle,
            segments: const [
              ButtonSegment(value: 1.0, label: Text('Обичаен')),
              ButtonSegment(value: 1.15, label: Text('Голям')),
              ButtonSegment(value: 1.3, label: Text('Много голям')),
            ],
            selected: {s.textScale},
            onSelectionChanged: (v) => s.setTextScale(v.first),
          ),
        ),
      ]),
      const SizedBox(height: 8),
      Text('Важи за целия Кайрос на този компютър. Може и с Ctrl + и Ctrl − в браузъра.',
          style: TextStyle(fontSize: 12, color: p.textMuted)),
      if (s.isAdmin && s.myChurches.isNotEmpty) ...[
        _heading('Кайрос започва от'),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: _segStyle,
          segments: const [
            ButtonSegment(value: true, label: Text('Митрополия'), icon: Icon(Icons.account_balance_outlined, size: 17)),
            ButtonSegment(value: false, label: Text('Храм'), icon: Icon(Icons.church_outlined, size: 17)),
          ],
          selected: {s.startsInMetro},
          onSelectionChanged: (v) => s.setStartMetro(v.first),
        ),
      ],
      _heading('Кайрос се отваря в'),
      SegmentedButton<bool>(
        showSelectedIcon: false,
        style: _segStyle,
        segments: const [
          ButtonSegment(value: false, label: Text('Календар'), icon: Icon(Icons.calendar_month_outlined, size: 17)),
          ButtonSegment(value: true, label: Text('Начало'), icon: Icon(Icons.home_outlined, size: 17)),
        ],
        selected: {s.startHome},
        onSelectionChanged: (v) => s.setStartHome(v.first),
      ),
    ]);
  }
}
