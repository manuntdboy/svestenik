import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../data/home_widgets.dart';
import '../data/notifier.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme.dart';
import '../widgets/church_address.dart';
import 'diocese.dart';
import '../widgets/cash_lock.dart';
import '../widgets/common.dart';
import 'church_code.dart';
import 'church_connect.dart';
import 'church_priests.dart';
import 'change_password.dart';
import 'creator.dart';
import 'feedback.dart';
import 'calendar_feed.dart';
import 'help.dart';
import 'invite.dart';
import 'privacy.dart';
import 'my_profile.dart';
import '../widgets/whats_new.dart' show buildNumber, isTestBuild;

/// Viber на създателя за обратна връзка (само в тестовата версия).
const _feedbackViber = '+359888177738';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final u = s.currentUser!;
    final church = s.currentChurch!;

    Widget heading(String t) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
      children: [
        const Text('Профил',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.w800, letterSpacing: -0.5)),
        const SizedBox(height: 12),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(u.fullName, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
              Text('@${u.username}', style: TextStyle(fontSize: 16, color: p.textMuted)),
              if (u.email.isNotEmpty)
                Text(u.email, style: TextStyle(fontSize: 16, color: p.textMuted)),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const MyProfileScreen())),
                child: const Text('Моят профил'),
              ),
            ],
          ),
        ),
        if (s.myStaff.isNotEmpty) ...[
          heading('Митрополия'),
          SurfaceCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final e in s.myStaff)
                Text(
                    [
                      e.role == StaffRole.employee ? (e.title ?? e.role.label) : e.role.label,
                      s.dioceseName(e.dioceseId) ?? '',
                      if (e.vicariateId != null) s.vicariateName(e.vicariateId) ?? '',
                    ].where((x) => x.isNotEmpty).join(' · '),
                    style: TextStyle(fontSize: 15, color: p.textMuted)),
              const SizedBox(height: 10),
              if (s.hasDioceseView || s.isAdmin)
              FilledButton.icon(
                style: s.isMetropolitan
                    ? FilledButton.styleFrom(
                        backgroundColor: Palette.metro.heroBg, foregroundColor: Palette.metro.primary)
                    : s.isAdmin
                        ? FilledButton.styleFrom(
                            backgroundColor: Palette.admin.surfaceAlt, foregroundColor: Palette.admin.primary)
                        : null,
                icon: const Icon(Icons.account_balance_outlined),
                label: Text(s.isMetropolitan ? 'Митрополитски изглед' : s.isAdmin ? 'Митрополия' : 'Епархия'),
                onPressed: () => s.isAdmin
                    ? s.setMetroMode(true)
                    : Navigator.push(context, MaterialPageRoute(builder: (_) => const DioceseScreen())),
              ),
            ]),
          ),
        ],
        heading('Храм'),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(church.name, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              Text(church.place, style: TextStyle(fontSize: 15, color: p.textMuted)),
              Text(s.isManagerOf(church.id) ? 'Вие сте председател' : 'Свещеник',
                  style: TextStyle(fontSize: 15, color: p.textMuted)),
              const SizedBox(height: 12),
              ChurchAddressBlock(church, canEdit: s.isManagerOf(church.id)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ChurchCodeScreen(churchId: church.id))),
                child: Text('Код за присъединяване: ${church.joinCode}'),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => ChurchPriestsScreen(churchId: church.id))),
                child: Text('Свещеници в храма (${s.priestsOf(church.id).length})'),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const ChurchConnectScreen(pushed: true))),
                child: const Text('Добави още един храм'),
              ),
            ],
          ),
        ),
        heading('Тема'),
        SegmentedButton<ThemeMode>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(44, 52),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('Като телефона')),
            ButtonSegment(value: ThemeMode.light, label: Text('Светла')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Тъмна')),
          ],
          selected: {s.themeMode},
          onSelectionChanged: (v) => s.setThemeMode(v.first),
        ),
        heading('Размер на текста'),
        SegmentedButton<double>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(44, 52),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          segments: const [
            ButtonSegment(value: 1.0, label: Text('Обичаен')),
            ButtonSegment(value: 1.15, label: Text('Голям')),
            ButtonSegment(value: 1.3, label: Text('Много голям')),
          ],
          selected: {s.textScale},
          onSelectionChanged: (v) => s.setTextScale(v.first),
        ),
        if (s.isAdmin && s.myChurches.isNotEmpty) ...[
          heading('Кайрос започва от'),
          SegmentedButton<bool>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              minimumSize: const Size(44, 52),
              textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
            segments: const [
              ButtonSegment(value: true, label: Text('Митрополия'), icon: Icon(Icons.account_balance_outlined)),
              ButtonSegment(value: false, label: Text('Храм'), icon: Icon(Icons.church_outlined)),
            ],
            selected: {s.startsInMetro},
            onSelectionChanged: (v) => s.setStartMetro(v.first),
          ),
        ],
        heading('Кайрос се отваря в'),
        SegmentedButton<bool>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            minimumSize: const Size(44, 52),
            textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          segments: const [
            ButtonSegment(value: false, label: Text('Календар'), icon: Icon(Icons.calendar_month_outlined)),
            ButtonSegment(value: true, label: Text('Начало'), icon: Icon(Icons.home_outlined)),
          ],
          selected: {s.startHome},
          onSelectionChanged: (v) => s.setStartHome(v.first),
        ),
        if (s.holdsAnyCash) ...[
          heading('Каса и склад'),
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
        ],
        if (HomeWidgets.supported) ...[
          heading('Уиджети на началния екран'),
          const _WidgetSettings(),
        ],
        if (kIsWeb && s.webPush != 'not-configured') ...[
          heading('Известия на това устройство'),
          const _WebPushCard(),
        ],
        heading('Напомняния'),
        if (kIsWeb)
          SurfaceCard(
            child: Text('Напомнянията и алармата работят в приложението на телефона. На компютъра ги няма.',
                style: TextStyle(fontSize: 15, color: p.textMuted)),
          )
        else
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'Напомнянията идват като известия на телефона, дори когато приложението е затворено.',
                  style: TextStyle(fontSize: 15, color: p.textMuted)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () async {
                  await Notifier.requestPermissions();
                  final on = await Notifier.notificationsEnabled();
                  if (!context.mounted) return;
                  if (on) {
                    await Notifier.test();
                    if (context.mounted) {
                      showMessage(context, 'След 10 секунди ще дойде пробно известие.');
                    }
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
        const SizedBox(height: 20),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ChangePasswordScreen())),
          icon: const Icon(Icons.key_rounded),
          label: const Text('Смени паролата'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const HelpScreen())),
          icon: const Icon(Icons.help_outline_rounded),
          label: const Text('Как работи Кайрос'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InviteScreen())),
          icon: const Icon(Icons.qr_code_2_rounded),
          label: const Text('Покани колега'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CalendarFeedScreen())),
          icon: const Icon(Icons.event_available_rounded),
          label: const Text('Календар в Google и iPhone'),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacyScreen())),
          icon: const Icon(Icons.privacy_tip_outlined),
          label: const Text('Лични данни и поверителност'),
        ),
        const SizedBox(height: 20),
        // „За приложението“ – създател и версия. За профила на създателя
        // (решава сървърът) дълго натискане тук отваря „Кайрос в числа“.
        GestureDetector(
          onLongPress: s.isCreator
              ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CreatorScreen()))
              : null,
          onSecondaryTap: s.isCreator
              ? () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const CreatorScreen()))
              : null,
          child: SurfaceCard(
            child: Row(children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: Image.asset('assets/logo-kairos.png', width: 52, height: 52),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('За приложението',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 2),
                  Text('Кайрос${buildNumber > 0 ? ' · версия $buildNumber' : ''}',
                      style: TextStyle(fontSize: 15, color: p.textMuted)),
                  const SizedBox(height: 4),
                  const Text('Димитър Костадинов (създател)',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ]),
              ),
            ]),
          ),
        ),
        // Обратна връзка: в приложението (до създателя), а в тестовата версия – и Viber.
        const SizedBox(height: 12),
        Material(
          color: const Color(0xFF7360F2).withValues(alpha: .12),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
            side: const BorderSide(color: Color(0xFF7360F2), width: 1.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => FeedbackScreen(viber: isTestBuild ? _feedbackViber : null))),
            child: const Padding(
              padding: EdgeInsets.fromLTRB(16, 14, 12, 14),
              child: Row(children: [
                Icon(Icons.chat_bubble_outline_rounded, color: Color(0xFF7360F2), size: 30),
                SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Обратна връзка', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                    SizedBox(height: 2),
                    Text('Грешка, идея или въпрос – пишете на създателя.', style: TextStyle(fontSize: 15)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded),
              ]),
            ),
          ),
        ),
        const SizedBox(height: 28),
        FilledButton(
          onPressed: () => s.logout(),
          child: const Text('Изход'),
        ),
        const SizedBox(height: 16),
        Text('Тестова версия · данните са на сървъра в ЕС (Франкфурт).',
            textAlign: TextAlign.center, style: TextStyle(fontSize: 14, color: p.textMuted)),
      ],
    );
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
            style: TextStyle(fontSize: 15, color: p.textMuted, height: 1.35)),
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
          Expanded(child: Text(text, style: TextStyle(fontSize: 15, color: p.textMuted, height: 1.35))),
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
