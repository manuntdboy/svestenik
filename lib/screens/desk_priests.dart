import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/desk_chrome.dart';
import '../widgets/desk_ui.dart';
import 'invite.dart';
import 'priest_profile.dart';

/// Компютър: „Свещеници“ – таблица на свещениците в храма с дежурствата,
/// почивките и събитията им за месеца.
class DeskPriestsScreen extends StatefulWidget {
  const DeskPriestsScreen({super.key});

  @override
  State<DeskPriestsScreen> createState() => _DeskPriestsScreenState();
}

class _DeskPriestsScreenState extends State<DeskPriestsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    final cid = s.currentChurchId;
    if (cid == null) return const SizedBox.shrink();
    final church = s.currentChurch;
    final priests = [...s.priestsOf(cid), ...s.officeOf(cid)];
    final days = [
      for (var d = month; d.month == month.month; d = DateTime(d.year, d.month, d.day + 1)) d,
    ];
    final now = DateTime.now();
    final title = DateFormat('LLLL yyyy', 'bg').format(month);

    final rows = <List<Widget>>[];
    final taps = <VoidCallback?>[];
    for (final (u, m) in priests) {
      final duties = days.where((d) => s.dutyOn(cid, d)?.userId == u.id).length;
      final leave = days
          .where((d) => s.leavesOn(cid, d).any((l) => l.userId == u.id && l.status == LeaveStatus.approved))
          .length;
      final events = s.visibleEvents
          .where((e) =>
              e.assigneeId == u.id &&
              !e.isCancelled &&
              e.startsAt.year == month.year &&
              e.startsAt.month == month.month)
          .length;
      final next = s.visibleEvents
          .where((e) => e.assigneeId == u.id && !e.isCancelled && e.startsAt.isAfter(now))
          .length;
      rows.add([
        Row(children: [
          Container(
            width: 12,
            height: 12,
            decoration: BoxDecoration(color: p.priest(s.priestIndex(cid, u.id)), shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(u.id == s.currentUser?.id ? '${u.fullName} (аз)' : u.fullName,
                overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ]),
        Align(
          alignment: Alignment.centerLeft,
          child: m.isManager
              ? const DeskPill('председател', Palette.yellow)
              : m.isOffice
                  ? DeskPill('канцелария', p.textMuted)
                  : DeskPill(m.isCashier ? 'свещеник · касиер' : 'свещеник', p.primary),
        ),
        SelectableText(u.phone.isEmpty ? '—' : u.phone),
        Text('$duties'),
        Text(leave == 0 ? '—' : '$leave'),
        Text('$events'),
        Text('$next'),
      ]);
      taps.add(() => Navigator.push(
          context, MaterialPageRoute(builder: (_) => PriestProfileScreen(churchId: cid, userId: u.id))));
    }

    return Scaffold(
      body: DeskPage(
        title: 'Свещеници',
        subtitle: '${church?.name ?? ''} · ${priests.length} ${priests.length == 1 ? 'човек' : 'души'} в храма',
        scroll: true,
        actions: [
          DeskIconButton(Icons.chevron_left_rounded, 'Предишен месец',
              () => setState(() => month = DateTime(month.year, month.month - 1))),
          SizedBox(
            width: 140,
            child: Text(capitalize(title),
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
          ),
          DeskIconButton(Icons.chevron_right_rounded, 'Следващ месец',
              () => setState(() => month = DateTime(month.year, month.month + 1))),
          const SizedBox(width: 8),
          DeskButton('Покани колега', icon: Icons.qr_code_2_rounded, primary: true,
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => InviteScreen(churchId: cid)))),
        ],
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          DeskTable(
            columns: const [
              ('Свещеник', 5),
              ('Роля', 3),
              ('Телефон', 3),
              ('Дежурства', 2),
              ('Дни почивка', 2),
              ('Събития', 2),
              ('Предстоящи', 2),
            ],
            numeric: const [3, 4, 5, 6],
            rows: rows,
            onTap: taps,
          ),
          const SizedBox(height: 10),
          Text('Дежурства, почивки и събития – за избрания месец; „Предстоящи“ – всички напред. '
              'Натиснете ред за профила на свещеника.',
              style: TextStyle(fontSize: 12.5, color: p.textMuted)),
        ]),
      ),
    );
  }
}
