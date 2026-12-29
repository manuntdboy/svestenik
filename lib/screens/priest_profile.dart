import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:url_launcher/url_launcher.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'event_detail.dart';
import 'my_profile.dart';
import 'tour.dart';
import '../widgets/layout.dart' show tapH;

/// Профил на свещеник в храма: име, роля, цвят и предстоящите му събития.
/// По-късно тук идват рожден ден, имен ден, ръкоположение и снимка.
class PriestProfileScreen extends StatelessWidget {
  final String churchId;
  final String userId;
  const PriestProfileScreen({super.key, required this.churchId, required this.userId});

  Future<void> _editName(BuildContext context, String current) async {
    final s = AppScope.read(context);
    final ctrl = TextEditingController(text: current);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Име'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          textCapitalization: TextCapitalization.words,
          style: const TextStyle(fontSize: 18),
          decoration: const InputDecoration(hintText: 'например Отец Георги'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
          TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Запази')),
        ],
      ),
    );
    ctrl.dispose();
    if (name == null || name.trim() == current) return;
    try {
      await s.updateFullName(name);
      if (context.mounted) showMessage(context, 'Името е сменено.');
    } on AppError catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final entry = s.membersOf(churchId).where((x) => x.$1.id == userId).firstOrNull;
    if (entry == null) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('Свещеникът не е намерен.')));
    }
    final (u, m) = entry;
    final me = u.id == s.currentUser?.id;
    // Своя профил показваме по макета „Моят профил“.
    if (me) return const MyProfileScreen();
    final canRemove = s.isManagerOf(churchId);
    final color = p.priest(s.priestIndex(churchId, u.id));
    final now = DateTime.now();
    final upcoming = s.visibleEvents
        .where((e) => e.churchId == churchId && e.assigneeId == u.id && e.startsAt.isAfter(now))
        .toList();

    return Scaffold(
      appBar: AppBar(title: Text(me ? 'Моят профил' : 'Профил на свещеника')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            Center(child: PriestBadge(name: u.fullName, color: color, size: 120, userId: u.id)),
            const SizedBox(height: 12),
            Text(u.fullName,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
            Text(
                [
                  m.isManager
                      ? 'Председател'
                      : m.isOffice
                          ? 'Канцелария'
                          : (m.isCashier ? 'Свещеник · касиер' : 'Свещеник'),
                  s.churchName(churchId)
                ].join(' · '),
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 16, color: p.textMuted)),
            const SizedBox(height: 8),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(me ? 'Вашият цвят в календара' : 'Цвят в календара',
                  style: TextStyle(fontSize: 16, color: p.textMuted)),
            ]),
            if (me) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => _editName(context, u.name),
                icon: const Icon(Icons.edit_outlined),
                label: const Text('Промени името'),
              ),
            ],
            if (u.phone.isNotEmpty) ...[
              const SizedBox(height: 20),
              SurfaceCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Телефон', style: TextStyle(fontSize: 14, color: p.textMuted)),
                  Text(u.phone, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  ContactButtons(u.phone),
                ]),
              ),
            ],
            const SizedBox(height: 20),
            Builder(builder: (context) {
              final d = s.detailsOf(u.id);
              final days = d?.daysToNameDay();
              Widget line(String label, String value, {String? extra}) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Text(label, style: TextStyle(fontSize: 16, color: p.textMuted))),
                      Flexible(
                        child: Text(extra == null ? value : '$value\n$extra',
                            textAlign: TextAlign.end,
                            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                      ),
                    ]),
                  );
              return SurfaceCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Лични данни',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  if (d == null)
                    Text('Още не е попълнил личния си профил.',
                        style: TextStyle(fontSize: 16, color: p.textMuted))
                  else ...[
                    if (d.threeNames.trim().isNotEmpty) line('Три имена', d.threeNames.trim()),
                    line('Дата на раждане', fmtDateFull(d.birthDate)),
                    line('Дата на ръкоположение', fmtDateFull(d.ordinationDate)),
                    line('Имен ден', fmtNameDay(d), extra: days == null ? null : daysLabel(days)),
                  ],
                ]),
              );
            }),
            const SizedBox(height: 20),
            Text(me ? 'Моите предстоящи събития' : 'Предстоящи събития',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            if (upcoming.isEmpty)
              Text('Няма предстоящи събития, които виждате.',
                  style: TextStyle(fontSize: 16, color: p.textMuted)),
            for (final e in upcoming.take(20))
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Material(
                  color: p.surface,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => Navigator.push(context,
                        MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id))),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Row(children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('${fmtDayLong(e.startsAt)}, ${fmtTime(e.startsAt)}',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                              Text(e.forWhom.isEmpty ? e.placeLabel : '${e.forWhom} · ${e.placeLabel}',
                                  style: TextStyle(fontSize: 14, color: p.textMuted)),
                            ],
                          ),
                        ),
                        KindChip(e.kind),
                      ]),
                    ),
                  ),
                ),
              ),
            if (!me && upcoming.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Личните му събития не се виждат – само споделените с храма.',
                    style: TextStyle(fontSize: 14, color: p.textMuted)),
              ),
            if (canRemove && !m.isManager) ...[
              const SizedBox(height: 20),
              const Text('Роля', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Свещеник')),
                  ButtonSegment(value: true, label: Text('Канцелария')),
                ],
                selected: {m.isOffice},
                onSelectionChanged: (v) async {
                  final on = v.first;
                  if (on) {
                    Map<String, dynamic> plan;
                    try {
                      plan = await s.officePreview(churchId, u.id);
                    } on AppError catch (e) {
                      if (context.mounted) showMessage(context, e.message);
                      return;
                    }
                    if (!context.mounted) return;
                    final df = DateFormat('d.MM');
                    final duties = (plan['duties'] as List? ?? const []).cast<Map>();
                    final events = (plan['events'] as List? ?? const []).cast<Map>();
                    final lines = [
                      for (final d in duties)
                        '${df.format(DateTime.parse(d['start'] as String))}–${df.format(DateTime.parse(d['end'] as String))}: '
                            'дежурен ${s.priestName(d['to'] as String)}',
                      for (final e in events)
                        '${EventKind.fromName(e['kind'] as String).label} ${df.format(DateTime.parse(e['at'] as String).toLocal())}: '
                            '${s.priestName(e['to'] as String)}',
                    ];
                    final ok = await confirm(
                        context,
                        '${u.fullName} – канцелария?',
                        'Профилът ще вижда календара и ще записва служби за всеки свещеник. '
                            'Няма да е в дежурствата, няма да му се възлагат служби и няма да вижда касата и склада.'
                            '${lines.isEmpty ? '' : '\n\nКайрос ще пренареди графика само със свещениците:\n${lines.take(12).join('\n')}'
                                '${lines.length > 12 ? '\n… и още ${lines.length - 12}' : ''}\n\nЗасегнатите получават известие.'}',
                        'Да');
                    if (!ok) return;
                  }
                  try {
                    await s.setMemberOffice(churchId, u.id, on);
                    if (context.mounted) {
                      showMessage(context, on ? '${u.fullName} вече е канцелария.' : '${u.fullName} вече е свещеник.');
                    }
                  } on AppError catch (e) {
                    if (context.mounted) showMessage(context, e.message);
                  }
                },
              ),
              const SizedBox(height: 6),
              Text(
                  'Канцелария – общ профил за записване на служби (например на служебния компютър). '
                  'Не е свещеник: не дежури, не получава служби, не вижда касата и склада.',
                  style: TextStyle(fontSize: 14, color: p.textMuted)),
            ],
            if (canRemove && !m.isManager && !m.isOffice) ...[
              const SizedBox(height: 20),
              const Text('Права', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Container(
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.border),
                ),
                child: SwitchListTile(
                  value: m.isCashier,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                  title: const Text('Касиер',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                  subtitle: Text(
                      'Вижда и води касата на храма. Останалите свещеници нямат достъп. '
                      'В храма може да има само един касиер.',
                      style: TextStyle(fontSize: 16, color: p.textMuted)),
                  onChanged: (v) async {
                    try {
                      await s.setPermission(churchId, u.id, 'cash', v);
                      if (context.mounted) {
                        showMessage(context,
                            v ? '${u.fullName} вече е касиер.' : '${u.fullName} вече не е касиер.');
                      }
                      // Председателят вижда картичките за касата веднага след назначаването.
                      if (v && s.isManagerOf(churchId) && !await cashIntroSeen(churchId) && context.mounted) {
                        await openCashIntro(context, churchId);
                      }
                    } on AppError catch (e) {
                      if (context.mounted) showMessage(context, e.message);
                    }
                  },
                ),
              ),
            ],
            if (canRemove && !m.isManager && !m.isOffice) ...[
              const SizedBox(height: 20),
              const Text('Председателство', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Builder(builder: (context) {
                final church = s.myChurches.firstWhere((c) => c.id == churchId);
                final pendingHere = church.pendingChairId == u.id;
                final pendingOther = church.pendingChairId != null && !pendingHere;
                if (pendingHere) {
                  return SurfaceCard(
                    radius: 18,
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const YellowTag('Чака отговор'),
                      const SizedBox(height: 8),
                      Text('Предложихте ${u.fullName} за председател. Щом приеме, става председател, '
                          'а вие – редови свещеник.',
                          style: TextStyle(fontSize: 16, color: p.textMuted)),
                      const SizedBox(height: 10),
                      OutlinedButton(
                        onPressed: () async {
                          try {
                            await s.cancelChairTransfer(churchId);
                            if (context.mounted) showMessage(context, 'Предложението е оттеглено.');
                          } on AppError catch (e) {
                            if (context.mounted) showMessage(context, e.message);
                          }
                        },
                        child: const Text('Оттегли предложението'),
                      ),
                    ]),
                  );
                }
                return OutlinedButton.icon(
                  icon: const Icon(Icons.workspace_premium_outlined),
                  label: const Text('Направи председател'),
                  onPressed: () async {
                    final ok = await confirm(
                        context,
                        'Смяна на председателя',
                        '${u.fullName} ще получи предложение да стане председател на ${church.name}. '
                            'Ако приеме, той получава председателските права, а вие ставате редови свещеник.'
                            '${pendingOther ? ' Сегашното предложение за ${s.priestName(church.pendingChairId!)} ще бъде заменено.' : ''}',
                        'Изпрати предложението');
                    if (!ok || !context.mounted) return;
                    try {
                      await s.proposeChair(churchId, u.id);
                      if (context.mounted) showMessage(context, 'Предложението е изпратено на ${u.fullName}.');
                    } on AppError catch (e) {
                      if (context.mounted) showMessage(context, e.message);
                    }
                  },
                );
              }),
            ],
            if (canRemove) ...[
              const SizedBox(height: 24),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(52))),
                onPressed: () => showTempPassword(context, churchId, u.id, u.fullName),
                icon: const Icon(Icons.key_rounded),
                label: const Text('Забравена парола – дай временна'),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    minimumSize: Size.fromHeight(tapH(52))),
                onPressed: () async {
                  final nav = Navigator.of(context);
                  final ok = await confirm(
                      context,
                      'Премахване от храма',
                      '${u.fullName} няма да вижда споделените събития на храма. '
                          'Събитията, записани за него, остават в календара.',
                      'Премахни');
                  if (!ok) return;
                  try {
                    await s.removeMember(churchId, u.id);
                    nav.pop();
                  } on AppError catch (e) {
                    if (context.mounted) showMessage(context, e.message);
                  }
                },
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Премахни от храма'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}


/// Председателят дава временна парола на свещеник, който е забравил своята.
Future<void> showTempPassword(BuildContext context, String churchId, String userId, String name,
    {String? username}) async {
  final s = AppScope.read(context);
  final ok = await confirm(
      context,
      'Временна парола',
      '$name ще получи нова временна парола. Старата спира да работи. '
          'При първия вход приложението ще го накара да си избере своя парола.',
      'Дай временна парола');
  if (!ok || !context.mounted) return;
  String pass;
  try {
    pass = await s.resetPassword(churchId, userId);
  } on AppError catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return;
  }
  if (!context.mounted) return;
  final uname = username ?? s.priestsOf(churchId).where((x) => x.$1.id == userId).firstOrNull?.$1.username ?? '';
  final text = 'Кайрос – вход\nПотребител: $uname\nВременна парола: $pass\n'
      'След входа приложението ще ви помоли да изберете своя парола.';
  await showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Временна парола'),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Кажете на $name:', style: const TextStyle(fontSize: 16)),
        const SizedBox(height: 10),
        if (uname.isNotEmpty) Text('Потребител: $uname', style: const TextStyle(fontSize: 18)),
        SelectableText(pass,
            style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: 3)),
        const SizedBox(height: 8),
        const Text('Паролата се показва само сега.', style: TextStyle(fontSize: 14)),
      ]),
      actions: [
        TextButton(
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: text));
            if (ctx.mounted) showMessage(ctx, 'Копирано.');
          },
          child: const Text('Копирай'),
        ),
        TextButton(
          onPressed: () async {
            try {
              await launchUrl(Uri.parse('viber://forward?text=${Uri.encodeComponent(text)}'),
                  mode: LaunchMode.externalApplication);
            } catch (_) {}
          },
          child: const Text('Прати по Viber'),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Готово')),
      ],
    ),
  );
}
