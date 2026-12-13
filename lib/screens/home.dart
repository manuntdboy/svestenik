import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'event_detail.dart';
import 'my_profile.dart';
import '../widgets/requests.dart';
import '../widgets/whats_new.dart';
import '../widgets/church_banner.dart';
import '../widgets/update_banner.dart';
import 'event_form.dart';
import 'voice.dart';
import 'duties.dart';
import '../widgets/layout.dart';
import 'invite.dart';

/// Начален екран – табло, вариант Б.
class HomeScreen extends StatelessWidget {
  final VoidCallback openCalendar;
  const HomeScreen({super.key, required this.openCalendar});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final now = DateTime.now();
    final next = s.nextEvent;

    return Stack(
      children: [
        SplitList(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 100),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(fmtDayLong(now),
                          style: TextStyle(
                              fontSize: 15, color: p.textMuted, fontWeight: FontWeight.w500)),
                      const SizedBox(height: 2),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => Navigator.push(context,
                            MaterialPageRoute(builder: (_) => const MyProfileScreen())),
                        child: Text(s.currentUser!.fullName,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: -0.3)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                // Камбанката „Какво е новото“ – само в тестовите версии.
                if (isTestBuild) ...[
                  const WhatsNewBell(),
                  const SizedBox(width: 8),
                ],
              ],
            ),
            const SizedBox(height: 12),
            const ChurchBanner(),
            const SizedBox(height: 8),
            // Нова версия – „Обнови“ с едно натискане (или напомняне от създателя).
            UpdateBanner(required: buildNumber > 0 && buildNumber < s.minBuild),
            // Чака мен: моля, потвърдете · отказани събития · заявки – най-отгоре.
            ...requestCards(s),
            if (s.isManagerOf(s.currentChurchId!))
              for (final (u, _) in s.pendingRequests(s.currentChurchId!))
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: _PendingCard(churchId: s.currentChurchId!, user: u),
                ),
            // Дежурен тази седмица – видимо за всички в храма.
            const DutyNowCard(compact: true),
            const SplitHere(),
            _NextEventCard(event: next),
            const SizedBox(height: 10),
            Row(children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Нова служба', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  onPressed: () => Navigator.push(
                      context, MaterialPageRoute(builder: (_) => EventFormScreen(draft: s.newEventDraft(DateTime.now())))),
                ),
              ),
              const SizedBox(width: 8),
              Tooltip(
                message: 'Кажи на Кайрос',
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(minimumSize: const Size(58, 50), padding: EdgeInsets.zero),
                  onPressed: () => openVoice(context, s.newEventDraft(DateTime.now())),
                  child: const Icon(Icons.mic_rounded, size: 26),
                ),
              ),
            ]),
            const SizedBox(height: 14),
            _AloneCard(churchId: s.currentChurchId!),
          ],
        ),
      ],
    );
  }
}

class _NextEventCard extends StatelessWidget {
  final ChurchEvent? event;
  const _NextEventCard({required this.event});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final e = event;
    final until = e == null ? null : timeUntil(e.startsAt);
    return Material(
      color: p.heroBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.heroBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (e != null) {
            Navigator.push(
                context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id)));
          } else {
            final s = AppScope.read(context);
            Navigator.push(
                context,
                MaterialPageRoute(
                    builder: (_) => EventFormScreen(draft: s.newEventDraft(DateTime.now()))));
          }
        },
        child: EdgeAccent(
          color: const Color(0xFF7AA7FF),
          child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 14, 12),
          child: DefaultTextStyle.merge(
            style: const TextStyle(color: Colors.white),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('СЛЕДВАЩО СЪБИТИЕ',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: p.heroMuted,
                              letterSpacing: 0.4)),
                    ),
                    if (until != null) YellowTag(until),
                  ],
                ),
                const SizedBox(height: 10),
                if (e == null) ...[
                  const Text('Няма предстоящи събития',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('Натиснете тук, за да добавите събитие.',
                      style: TextStyle(fontSize: 15, color: p.heroMuted)),
                ] else
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(fmtTime(e.startsAt),
                          style: const TextStyle(
                              fontSize: 32, height: 1, fontWeight: FontWeight.w800, letterSpacing: -1)),
                      const SizedBox(width: 16),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(e.forWhom.isEmpty ? e.kind.label : '${e.kind.label} · ${e.forWhom}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                          Text(
                              sameDay(e.startsAt, DateTime.now())
                                  ? e.placeLabel
                                  : '${fmtDayLong(e.startsAt)} · ${e.placeLabel}',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 14, color: p.heroMuted)),
                        ]),
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ),
        ),
      ),
    );
  }
}

/// „Чакат одобрение“: свещеник, въвел кода на храма (вижда го председателят).
class _PendingCard extends StatefulWidget {
  final String churchId;
  final AppUser user;
  const _PendingCard({required this.churchId, required this.user});

  @override
  State<_PendingCard> createState() => _PendingCardState();
}

class _PendingCardState extends State<_PendingCard> {
  bool _busy = false;

  Future<void> _act(bool approve) async {
    final s = AppScope.read(context);
    final messenger = ScaffoldMessenger.of(context);
    if (!approve) {
      final ok = await confirm(context, 'Отказ',
          '${widget.user.fullName} няма да бъде добавен в храма.', 'Откажи');
      if (!ok) return;
    }
    setState(() => _busy = true);
    try {
      if (approve) {
        await s.approveMember(widget.churchId, widget.user.id);
        messenger.showSnackBar(SnackBar(content: Text('${widget.user.fullName} е одобрен.')));
      } else {
        await s.declineMember(widget.churchId, widget.user.id);
      }
    } on AppError catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Palette.yellow, width: 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(children: [
            const YellowTag('Чака одобрение'),
            const Spacer(),
            Icon(Icons.person_add_alt_1_rounded, color: p.textMuted),
          ]),
          const SizedBox(height: 10),
          Text(widget.user.fullName,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          if (widget.user.username.isNotEmpty)
            Text('@${widget.user.username}', style: TextStyle(fontSize: 15, color: p.textMuted)),
          Text('въведе кода на храма и иска да се присъедини',
              style: TextStyle(fontSize: 15, color: p.textMuted)),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(
              child: OutlinedButton(
                onPressed: _busy ? null : () => _act(false),
                child: const Text('Откажи'),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: FilledButton(
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _busy ? null : () => _act(true),
                child: const Text('Одобри'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// „Сами сте в храма“ – докато в храма няма друг; „Само аз служа тук“ я скрива.
class _AloneCard extends StatefulWidget {
  final String churchId;
  const _AloneCard({required this.churchId});

  @override
  State<_AloneCard> createState() => _AloneCardState();
}

class _AloneCardState extends State<_AloneCard> {
  bool? _hidden;

  String get _key => 'alone_ok_${widget.churchId}';

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (mounted) setState(() => _hidden = p.getBool(_key) ?? false);
    }).catchError((_) {
      if (mounted) setState(() => _hidden = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    if (_hidden != false || s.membersOf(widget.churchId).length > 1) return const SizedBox.shrink();
    return SurfaceCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.groups_outlined, color: p.primary, size: 28),
          const SizedBox(width: 10),
          const Expanded(
            child: Text('Поканете колегите си', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
          ),
        ]),
        const SizedBox(height: 8),
        Text('Кайрос е най-полезен, когато целият храм е вътре. Поканете колегите си с едно докосване.',
            style: TextStyle(fontSize: 15, color: p.textMuted, height: 1.4)),
        const SizedBox(height: 12),
        FilledButton.icon(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(50)),
          icon: const Icon(Icons.person_add_alt_1_rounded),
          label: const Text('Покани'),
          onPressed: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => InviteScreen(churchId: widget.churchId))),
        ),
        TextButton(
          onPressed: () async {
            setState(() => _hidden = true);
            try {
              (await SharedPreferences.getInstance()).setBool(_key, true);
            } catch (_) {}
          },
          child: const Text('Само аз служа тук'),
        ),
      ]),
    );
  }
}
