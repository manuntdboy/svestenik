import 'package:flutter/material.dart';

import '../widgets/desk_ui.dart';
import '../widgets/layout.dart' show desktopShell;
import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/church_address.dart';
import '../widgets/church_banner.dart';
import '../widgets/common.dart';
import 'calendar_feed.dart';
import 'cash.dart';
import 'church_code.dart';
import 'church_priests.dart';
import 'duties.dart';
import 'invite.dart';
import 'leaves.dart';
import 'stock.dart';

/// „Храм“ – всичко общо за храма на едно място: свещеници, дежурства,
/// почивки, каса, склад, покани и календар навън.
/// [onOpen] – на компютъра разделите се отварят от лявото меню
/// ('priests', 'duties', 'leaves', 'cash', 'stock'); на телефона – отгоре.
class ChurchHubScreen extends StatelessWidget {
  final void Function(String id)? onOpen;
  const ChurchHubScreen({super.key, this.onOpen});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final church = s.currentChurch;
    if (church == null) return const SizedBox.shrink();
    final id = church.id;

    void open(String key, Widget Function() page) {
      if (onOpen != null) {
        onOpen!(key);
      } else {
        Navigator.push(context, MaterialPageRoute(builder: (_) => page()));
      }
    }

    final priests = s.priestsOf(id);
    final duty = s.currentDuty(id);
    final nextDuty = s.nextDuty(id);
    final dutyText = duty != null
        ? '${s.priestName(duty.userId)} до ${fmtDutyEnd(duty.end)}'
        : nextDuty != null
            ? 'Следващ: ${s.priestName(nextDuty.userId)}'
            : (s.isManagerOf(id) ? 'Направете график' : 'Няма график');
    final leavesWaiting = s.pendingLeaves(id).length;
    final holder = s.canSeeCash(id);

    final tiles = <Widget>[
      HubTile(
        icon: Icons.groups_outlined,
        color: const Color(0xFF5B8DEF),
        title: 'Свещеници',
        subtitle: priests.length == 1 ? '1 в храма' : '${priests.length} в храма',
        onTap: () => open('priests', () => ChurchPriestsScreen(churchId: id)),
      ),
      HubTile(
        icon: Icons.shield_outlined,
        color: const Color(0xFFD46A9A),
        title: 'Дежурства',
        subtitle: dutyText,
        onTap: () => open('duties', () => const DutyScreen()),
      ),
      if (!s.isOfficeIn(id))
      HubTile(
        icon: Icons.beach_access_outlined,
        color: const Color(0xFF2BA3A3),
        title: 'Почивки',
        subtitle: leavesWaiting > 0 ? '$leavesWaiting чака решение' : 'Заявка за почивка',
        warn: leavesWaiting > 0,
        onTap: () => open('leaves', () => const LeavesScreen()),
      ),
      if (church.cashEnabled && !s.isOfficeIn(id)) _cashTile(context, s, id, holder, () => open('cash', () => const CashScreen())),
      if (church.stockEnabled && !s.isOfficeIn(id)) _stockTile(context, s, id, holder, () => open('stock', () => const StockScreen())),
      HubTile(
        icon: Icons.person_add_alt_1_outlined,
        color: const Color(0xFF6C8CF5),
        title: 'Покани колега',
        subtitle: 'по Viber · код ${church.joinCode}',
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InviteScreen(churchId: id))),
      ),
    ];

    if (desktopShell.value) {
      void addr() => Navigator.push(
          context,
          MaterialPageRoute(
              builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(church.name)),
                    body: ListView(padding: const EdgeInsets.all(20), children: [
                      ChurchAddressBlock(church, canEdit: s.isManagerOf(id)),
                    ]),
                  )));
      final all = <Widget>[
        ...tiles,
        HubTile(
          icon: Icons.place_outlined,
          color: const Color(0xFF8E7CF0),
          title: 'Адрес, Google Maps и Waze',
          subtitle: church.place,
          onTap: addr,
        ),
        HubTile(
          icon: Icons.event_available_rounded,
          color: const Color(0xFF3FA7D6),
          title: 'Календар в Google и iPhone',
          subtitle: 'требите в календара на телефона',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CalendarFeedScreen())),
        ),
        HubTile(
          icon: Icons.share_outlined,
          color: const Color(0xFF3FA7D6),
          title: 'Препоръчай Кайрос',
          subtitle: 'на свещеници от други храмове',
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InviteScreen())),
        ),
      ];
      final chair = priests.where((x) => x.$2.isManager).map((x) => s.priestName(x.$1.id)).firstOrNull;
      return DeskPage(
        title: 'Храм',
        subtitle: [church.name, church.settlement].where((x) => x.isNotEmpty).join(' · '),
        scroll: true,
        actions: [
          DeskButton('Код за присъединяване', icon: Icons.qr_code_2_rounded,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ChurchCodeScreen(churchId: id)))),
        ],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 3.6,
            children: all,
          ),
          const SizedBox(height: 16),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: DeskPanel(
                title: 'Данни на храма',
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(children: [
                  DeskRow('Име', Text(church.name, style: const TextStyle(fontSize: 13))),
                  DeskRow('Населено място', Text(church.place, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                  DeskRow('Председател', Text(chair ?? '—', style: const TextStyle(fontSize: 13))),
                  DeskRow('Код за присъединяване', SelectableText(church.joinCode, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700)), last: true),
                ]),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: DeskPanel(
                title: 'Какво е включено',
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                child: Column(children: [
                  DeskRow('Каса', church.cashEnabled ? DeskPill('включена', Colors.green.shade400) : DeskPill('изключена', p.textMuted)),
                  DeskRow('Склад', church.stockEnabled ? DeskPill('включен', Colors.green.shade400) : DeskPill('изключен', p.textMuted)),
                  DeskRow('Свещеници', Text('${priests.length}', style: const TextStyle(fontSize: 13))),
                  DeskRow('Канцелария', Text(s.officeOf(id).isEmpty ? 'няма профил' : s.officeOf(id).map((x) => s.priestName(x.$1.id)).join(', '),
                      style: const TextStyle(fontSize: 13)), last: true),
                ]),
              ),
            ),
          ]),
        ]),
      );
    }

    // Височината расте с размера на буквите, за да не се реже текстът.
    final ts = MediaQuery.textScalerOf(context).scale(16) / 16;
    final rows = <Widget>[];
    for (var i = 0; i < tiles.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: SizedBox(
          height: 54 + 40 * ts,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(child: tiles[i]),
            const SizedBox(width: 8),
            Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
          ]),
        ),
      ));
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 32),
          children: [
            const Text('Храм', style: TextStyle(fontSize: 28, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
            const SizedBox(height: 12),
            const ChurchBanner(),
            const SizedBox(height: 8),
            ...rows,
            // Обща препоръка – без кода на храма, за свещеници от други храмове.
            // На цялата ширина: не е част от храма, а препоръка навън.
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: WideHubTile(
                icon: Icons.share_outlined,
                color: const Color(0xFF3FA7D6),
                title: 'Препоръчай Кайрос',
                subtitle: 'на свещеници от други храмове',
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const InviteScreen())),
              ),
            ),
            SurfaceCard(
              padding: EdgeInsets.zero,
              child: Column(children: [
                ListTile(
                  leading: const Icon(Icons.place_outlined),
                  title: const Text('Адрес, Google Maps и Waze'),
                  subtitle: Text(church.place, maxLines: 1, overflow: TextOverflow.ellipsis),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => Scaffold(
                                appBar: AppBar(title: Text(church.name)),
                                body: ListView(padding: const EdgeInsets.all(20), children: [
                                  ChurchAddressBlock(church, canEdit: s.isManagerOf(id)),
                                ]),
                              ))),
                ),
                Divider(height: 1, color: p.border),
                ListTile(
                  leading: const Icon(Icons.qr_code_2_rounded),
                  title: Text('Код за присъединяване: ${church.joinCode}'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => ChurchCodeScreen(churchId: id))),
                ),
                Divider(height: 1, color: p.border),
                ListTile(
                  leading: const Icon(Icons.event_available_rounded),
                  title: const Text('Календар в Google и iPhone'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () =>
                      Navigator.push(context, MaterialPageRoute(builder: (_) => const CalendarFeedScreen())),
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cashTile(BuildContext context, AppState s, String id, bool holder, VoidCallback onTap) {
    if (!holder) {
      return HubTile(
          icon: Icons.payments_outlined, color: _green, title: 'Каса', subtitle: 'Предай приход', onTap: onTap);
    }
    final waiting = s.cashToDecide(id).length;
    final (cash, bank) = cashBalance(s.cashEntries(id));
    final negative = cash + bank < 0;
    return HubTile(
      icon: Icons.payments_outlined,
      color: _green,
      title: 'Каса',
      subtitle: waiting > 0 ? '$waiting чака решение' : 'в брой ${fmtEur(cash)}',
      warn: waiting > 0,
      danger: negative,
      locked: true,
      onTap: onTap,
    );
  }

  Widget _stockTile(BuildContext context, AppState s, String id, bool holder, VoidCallback onTap) {
    if (!holder) {
      return const HubTile(
          icon: Icons.inventory_2_outlined,
          color: _orange,
          title: 'Склад',
          subtitle: 'Председател и касиер',
          locked: true);
    }
    final low = s.lowStock(id);
    final bal = s.stockOf(id);
    final out = low.any((i) => bal[i]! <= 0);
    final waiting = s.stockToDecide(id).length;
    return HubTile(
      icon: Icons.inventory_2_outlined,
      color: _orange,
      title: 'Склад',
      subtitle: waiting > 0
          ? '$waiting чака одобрение'
          : low.isEmpty
              ? 'Всичко е налично'
              : 'Заредете: ${low.length} ${low.length == 1 ? 'вид' : 'вида'}',
      warn: waiting > 0 || low.isNotEmpty,
      danger: out,
      locked: true,
      onTap: onTap,
    );
  }
}

const _green = Color(0xFF3A9D5D);
const _orange = Color(0xFFE08A3C);

/// „до 21 дек.“
String fmtDutyEnd(DateTime d) {
  const m = ['ян.', 'февр.', 'март', 'апр.', 'май', 'юни', 'юли', 'авг.', 'септ.', 'окт.', 'ноем.', 'дек.'];
  return '${d.day} ${m[d.month - 1]}';
}

/// Плочка в „Храм“: иконка горе, заглавие и един ред отдолу.
class HubTile extends StatelessWidget {
  final IconData icon;
  final Color? color;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final bool warn;
  final bool danger;
  final bool locked;
  const HubTile({
    super.key,
    required this.icon,
    this.color,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.warn = false,
    this.danger = false,
    this.locked = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    const red = Color(0xFFB23A3A);
    final edge = danger ? red : (warn ? Palette.yellow : p.border);
    return Semantics(
      button: onTap != null,
      label: '$title, $subtitle',
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: edge, width: danger || warn ? 3 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: EdgeAccent(
            color: danger || warn ? Colors.transparent : (color ?? p.border),
            child: Padding(
            padding: const EdgeInsets.fromLTRB(13, 10, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(children: [
                  Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(color: p.chipBg, shape: BoxShape.circle),
                    child: Icon(icon, size: 18, color: color ?? p.chipText),
                  ),
                  const Spacer(),
                  if (locked) Icon(Icons.lock_outline_rounded, size: 18, color: p.textMuted),
                ]),
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 14,
                          color: danger ? red : p.textMuted,
                          fontWeight: danger || warn ? FontWeight.w700 : FontWeight.w400)),
                ]),
              ],
            ),
          ),
          ),
        ),
      ),
    );
  }
}

/// Плочка на цялата ширина – иконка, заглавие и подзаглавие на един ред, стрелка вдясно.
class WideHubTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  const WideHubTile({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      button: true,
      label: '$title, $subtitle',
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: p.border),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: EdgeAccent(
            color: color,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(15, 12, 10, 12),
              child: Row(children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(color: p.chipBg, shape: BoxShape.circle),
                  child: Icon(icon, size: 21, color: p.text),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    Text(subtitle, style: TextStyle(fontSize: 14, color: p.textMuted)),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textMuted),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
