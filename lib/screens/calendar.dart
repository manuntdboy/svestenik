import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_state.dart';
import '../data/feasts.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'event_detail.dart';
import 'event_form.dart';
import 'duties.dart';
import 'search.dart';
import '../widgets/requests.dart';
import '../widgets/church_banner.dart';
import '../widgets/update_banner.dart';
import '../widgets/whats_new.dart' show buildNumber;
import '../widgets/layout.dart';
import '../widgets/desk_ui.dart';

enum CalView { day, week, month }

/// Червеното на неделите и празниците (както в църковния календар).
Color feastRed(Palette p) => p.dark ? const Color(0xFFF28B82) : const Color(0xFFC0392B);

class CalendarScreen extends StatefulWidget {
  const CalendarScreen({super.key});

  @override
  State<CalendarScreen> createState() => _CalendarScreenState();
}

class _CalendarScreenState extends State<CalendarScreen> {
  DateTime _selected = _dateOnly(DateTime.now());
  // По подразбиране – целият месец; изборът се помни на телефона.
  CalView _view = CalView.month;
  static const _viewKey = 'calendar_view';

  @override
  void initState() {
    super.initState();
    _loadView();
    calendarToday.addListener(_today);
    calendarOpenDay.addListener(_openDay);
    final d = calendarOpenDay.value;
    if (d != null) {
      _selected = _dateOnly(d);
      calendarOpenDay.value = null;
    }
  }

  @override
  void dispose() {
    calendarToday.removeListener(_today);
    calendarOpenDay.removeListener(_openDay);
    super.dispose();
  }

  /// Ден от уиджета на началния екран.
  void _openDay() {
    final d = calendarOpenDay.value;
    if (d == null || !mounted) return;
    setState(() => _selected = _dateOnly(d));
    calendarOpenDay.value = null;
  }

  void _today() {
    if (mounted) setState(() => _selected = _dateOnly(DateTime.now()));
  }

  Future<void> _loadView() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = CalView.values.where((x) => x.name == prefs.getString(_viewKey)).firstOrNull;
      if (v != null && mounted) setState(() => _view = v);
    } catch (_) {}
  }

  void _setView(CalView v) {
    setState(() => _view = v);
    SharedPreferences.getInstance().then((p) => p.setString(_viewKey, v.name)).catchError((_) => false);
  }

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  DateTime get _weekStart =>
      _selected.subtract(Duration(days: _selected.weekday - DateTime.monday));

  void _shift(int dir) {
    setState(() {
      switch (_view) {
        case CalView.day when desktopShell.value:
          _selected = _dateOnly(_selected.add(Duration(days: dir)));
        case CalView.day:
        case CalView.week:
          _selected = _dateOnly(_selected.add(Duration(days: 7 * dir)));
        case CalView.month:
          final m = DateTime(_selected.year, _selected.month + dir, 1);
          final now = DateTime.now();
          // В текущия месец избираме днес, в другите – първо число.
          _selected = m.year == now.year && m.month == now.month ? _dateOnly(now) : m;
      }
    });
  }

  void _openNew() {
    final s = AppScope.read(context);
    Navigator.push(context,
        MaterialPageRoute(builder: (_) => EventFormScreen(draft: s.newEventDraft(_selected))));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    // Одобрени почивки в деня – цветът на почиващия свещеник.
    List<Color> leavesFor(DateTime d) => [
          for (final l in s.leavesOn(s.currentChurchId!, d).where((l) => l.status == LeaveStatus.approved))
            p.priest(s.priestIndex(l.churchId, l.userId)),
        ];
    List<Color> dotsFor(DateTime d) => [
          for (final id in s.priestsOn(d)) p.priest(s.priestIndex(s.currentChurchId!, id)),
        ];
    int countFor(DateTime d) => s.eventsOn(d).where((e) => !e.isCancelled).length;
    // Дежурният в деня – датата е в неговия цвят.
    Color? dutyFor(DateTime d) {
      final du = s.dutyOn(s.currentChurchId!, d);
      return du == null ? null : p.priest(s.priestIndex(du.churchId, du.userId));
    }
    bool archiFor(DateTime d) => s.eventsOn(d).any((e) => e.kind.occupiesChurch && !e.isCancelled);
    final monthTitle = '${capitalize(DateFormat('LLLL', 'bg').format(_selected))} ${_selected.year}';

    List<Widget> topFor({bool big = false}) => <Widget>[
            // В кой храм съм и с каква роля (смяна при повече храмове).
            const ChurchBanner(),
            const SizedBox(height: 10),
            // Нова версия – тънка лента и тук: повечето отварят направо календара.
            UpdateBanner(compact: true, required: buildNumber > 0 && buildNumber < s.minBuild),
            // Търсене – малко, горе вдясно (дежурствата и почивките са в „Храм“).
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (desktopShell.value) ...[_NewButton(onTap: _openNew), const SizedBox(width: 10)],
                _RoundButton(Icons.search_rounded, 'Търсене',
                    () => Navigator.push(
                        context, MaterialPageRoute(builder: (_) => const SearchScreen())),
                    size: 40),
              ],
            ),
            const SizedBox(height: 6),
            // Месецът с годината – на един ред, със стрелките до него.
            Row(
              children: [
                _RoundButton(Icons.chevron_left_rounded,
                    _view == CalView.month ? 'Предишен месец' : 'Предишна седмица',
                    () => _shift(-1)),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(monthTitle,
                          maxLines: 1,
                          softWrap: false,
                          style: const TextStyle(
                              fontSize: 30, fontWeight: FontWeight.w700, letterSpacing: -0.5)),
                    ),
                  ),
                ),
                _RoundButton(Icons.chevron_right_rounded,
                    _view == CalView.month ? 'Следващ месец' : 'Следваща седмица',
                    () => _shift(1)),
              ],
            ),
            const SizedBox(height: 14),
            _ViewSwitch(value: _view, onChanged: _setView),
            const SizedBox(height: 14),
            if (_view != CalView.month)
              _WeekStrip(
                weekStart: _weekStart,
                selected: _selected,
                dots: dotsFor,
                leaves: leavesFor,
                count: countFor,
                archi: archiFor,
                duty: dutyFor,
                onSelect: (d) => setState(() => _selected = d),
              )
            else if (big)
              _BigMonth(month: _selected, selected: _selected, onSelect: (d) => setState(() => _selected = d))
            else
              _MonthGrid(
                month: _selected,
                selected: _selected,
                dots: dotsFor,
                leaves: leavesFor,
                count: countFor,
                archi: archiFor,
                duty: dutyFor,
                onSelect: (d) => setState(() => _selected = d),
              ),
    ];
    final days = <Widget>[
            ...requestCards(s),
            if (_view == CalView.day || _view == CalView.month)
              ..._dayList(context, s, p, _selected)
            else
              for (var i = 0; i < 7; i++)
                ..._dayList(context, s, p, _weekStart.add(Duration(days: i)), compact: true),
    ];

    return Stack(
      children: [
        LayoutBuilder(builder: (context, c) {
          // Широк екран, изглед „Месец“: голям календар със събитията във
          // всеки ден, денят – в тясна колона вдясно.
          // Компютър: лента с бутоните, голям месец или решетка с часовете,
          // избраният ден – в колона вдясно.
          if (desktopShell.value && c.maxWidth >= 900) {
            return _desk(context, s, p, days, c.maxWidth);
          }
          final top = topFor();
          // Компютър: месецът отляво, денят отдясно.
          if (c.maxWidth >= 860) {
            return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(
                width: 500,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(24, 24, 12, 40),
                  children: top,
                ),
              ),
              Expanded(
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 32, 24, 110),
                  children: days,
                ),
              ),
            ]);
          }
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 110),
            children: [...top, const SizedBox(height: 14), ...days],
          );
        }),
        // На компютър бутонът е горе в заглавието, не плаващ.
        if (!desktopShell.value) Positioned(
          right: 20,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'new-event',
            onPressed: _openNew,
            backgroundColor: p.primary,
            foregroundColor: p.onPrimary,
            shape: const StadiumBorder(),
            icon: const Icon(Icons.add_rounded, size: 26),
            label: const Text('Ново събитие',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          ),
        ),
      ],
    );
  }

  Widget _desk(BuildContext context, AppState s, Palette p, List<Widget> days, double width) {
    const mon = ['януари', 'февруари', 'март', 'април', 'май', 'юни', 'юли', 'август', 'септември', 'октомври', 'ноември', 'декември'];
    final ws = _weekStart, we = _weekStart.add(const Duration(days: 6));
    final title = switch (_view) {
      CalView.month => '${capitalize(mon[_selected.month - 1])} ${_selected.year}',
      CalView.week => ws.month == we.month
          ? '${ws.day} – ${we.day} ${mon[we.month - 1]} ${we.year}'
          : '${ws.day} ${mon[ws.month - 1]} – ${we.day} ${mon[we.month - 1]} ${we.year}',
      CalView.day => capitalize(DateFormat('EEEE, d MMMM y', 'bg').format(_selected)),
    };
    final prev = switch (_view) { CalView.month => 'Предишен месец', CalView.week => 'Предишна седмица', CalView.day => 'Предишен ден' };
    final next = switch (_view) { CalView.month => 'Следващ месец', CalView.week => 'Следваща седмица', CalView.day => 'Следващ ден' };
    final side = width >= 1180 ? 320.0 : 280.0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          DeskIconButton(Icons.chevron_left_rounded, prev, () => _shift(-1)),
          const SizedBox(width: 6),
          DeskIconButton(Icons.chevron_right_rounded, next, () => _shift(1)),
          const SizedBox(width: 8),
          DeskButton('Днес', onTap: () => setState(() => _selected = DateTime.now())),
          const SizedBox(width: 14),
          Flexible(
            child: Text(title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w700, letterSpacing: -0.3)),
          ),
          const Spacer(),
          DeskSegmented<CalView>(
            value: _view,
            options: const [(CalView.day, 'Ден'), (CalView.week, 'Седмица'), (CalView.month, 'Месец')],
            onChanged: _setView,
          ),
          const SizedBox(width: 10),
          DeskButton('Ново събитие', icon: Icons.add_rounded, primary: true, onTap: _openNew),
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: _view == CalView.month
                  ? _BigMonth(month: _selected, selected: _selected, onSelect: (d) => setState(() => _selected = d))
                  : _TimeGrid(
                      start: _view == CalView.week ? _weekStart : _selected,
                      days: _view == CalView.week ? 7 : 1,
                      selected: _selected,
                      onSelect: (d) => setState(() => _selected = d),
                      onNew: (t) => Navigator.push(context, MaterialPageRoute(builder: (_) {
                        final dr = s.newEventDraft(t);
                        dr.startsAt = t;
                        return EventFormScreen(draft: dr);
                      })),
                    ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: side,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [_DayInfoCard(day: _selected), const SizedBox(height: 14), ...days],
              ),
            ),
          ]),
        ),
      ]),
    );
  }

  List<Widget> _dayList(BuildContext context, AppState s, Palette p, DateTime day,
      {bool compact = false}) {
    final events = s.eventsOn(day);
    final leaves = s.leavesOn(s.currentChurchId!, day);
    if (compact && events.isEmpty && leaves.isEmpty) return [];
    final now = DateTime.now();
    final nextId = s.nextEvent?.id;
    return [
      Padding(
        padding: EdgeInsets.only(bottom: 10, top: compact ? 6 : 0),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Expanded(
              child: Text(fmtDayHeading(day),
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ),
            Text(eventsCount(events.length), style: TextStyle(fontSize: 14, color: p.textMuted)),
          ],
        ),
      ),
      if (feastOn(day) case final f?)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(f.name,
              style: TextStyle(
                  fontSize: f.great ? 17 : 15, fontWeight: FontWeight.w700, color: feastRed(p))),
        ),
      if (s.dutyOn(s.currentChurchId!, day) case final du?)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const DutyScreen())),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.priest(s.priestIndex(du.churchId, du.userId)).withValues(alpha: .14),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: p.priest(s.priestIndex(du.churchId, du.userId)), width: 1.5),
              ),
              child: Row(children: [
                Icon(Icons.event_repeat_rounded, color: p.priest(s.priestIndex(du.churchId, du.userId))),
                const SizedBox(width: 10),
                Expanded(
                  child: Text('Дежурен: ${s.priestName(du.userId)} · ${fmtDutyPeriod(du.start, du.end)}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          ),
        ),
      // Почивки в този ден: одобрените виждат всички, чакащите – председателят и заявилият.
      for (final l in leaves)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.chipBg,
              borderRadius: BorderRadius.circular(16),
              border: l.status == LeaveStatus.pending ? Border.all(color: Palette.yellow, width: 2) : null,
            ),
            child: Row(children: [
              Icon(Icons.beach_access_outlined, color: p.chipText),
              const SizedBox(width: 10),
              PriestBadge(
                  name: s.priestName(l.userId), color: p.priest(s.priestIndex(l.churchId, l.userId)), size: 26),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                    '${s.priestName(l.userId)} – почивка'
                    '${l.start == l.end ? '' : ' (${fmtLeavePeriod(l)})'}'
                    '${l.status == LeaveStatus.pending ? ' · чака одобрение' : ''}',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: p.chipText)),
              ),
            ]),
          ),
        ),
      if (events.isEmpty)
        SurfaceCard(
          radius: 20,
          child: Text('Няма събития за този ден.',
              style: TextStyle(fontSize: 18, color: p.textMuted)),
        ),
      for (final e in events)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _EventRow(
            event: e,
            past: e.startsAt.isBefore(now) || e.isCancelled,
            isNext: e.id == nextId,
            // Кой е записал – вижда се от всички.
            owner: e.ownerId == s.currentUser?.id ? 'записах аз' : 'записа ${s.ownerName(e)}',
            confirmation: e.awaitsConfirmation
                ? 'чака потвърждение от ${s.priestName(e.assigneeId)} (${seenLabel(e)})'
                : e.isDeclined
                    ? 'отказано – решава председателят'
                    : null,
            priestName: s.priestName(e.assigneeId),
            priestColor: p.priest(s.priestIndex(e.churchId, e.assigneeId)),
            forMe: s.isMine(e),
            overlapping: (s.canEdit(e) && s.overlapsFor(e).isNotEmpty) ||
                s.placeOverlapsFor(e).isNotEmpty,
          ),
        ),
    ];
  }
}

/// „Ново събитие“ в заглавието (компютър).
class _NewButton extends StatelessWidget {
  final VoidCallback onTap;
  const _NewButton({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return FilledButton.icon(
      onPressed: onTap,
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        backgroundColor: p.primary,
        foregroundColor: p.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        textStyle: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
      ),
      icon: const Icon(Icons.add_rounded, size: 20),
      label: const Text('Ново събитие'),
    );
  }
}

/// Горе в дясната колона (компютър): избраният ден с голяма дата и празника,
/// и колко треби има през месеца по видове.
class _DayInfoCard extends StatelessWidget {
  final DateTime day;
  const _DayInfoCard({required this.day});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final f = feastOn(day);
    final weekday = capitalize(DateFormat('EEEE', 'bg').format(day));
    const mon = ['яну', 'фев', 'мар', 'апр', 'май', 'юни', 'юли', 'авг', 'сеп', 'окт', 'ное', 'дек'];
    final month = mon[day.month - 1];
    final kinds = <EventKind, int>{};
    final last = DateTime(day.year, day.month + 1, 0).day;
    for (var i = 1; i <= last; i++) {
      for (final e in s.eventsOn(DateTime(day.year, day.month, i)).where((e) => !e.isCancelled)) {
        kinds[e.kind] = (kinds[e.kind] ?? 0) + 1;
      }
    }
    final top = kinds.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final max = top.isEmpty ? 1 : top.first.value;
    final total = kinds.values.fold(0, (a, b) => a + b);
    final monthName = capitalize(DateFormat('LLLL', 'bg').format(day));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: p.border),
        ),
        child: Row(children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              color: (f != null || day.weekday == DateTime.sunday ? feastRed(p) : p.primary).withValues(alpha: .14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text('${day.day}',
                  style: TextStyle(
                      fontSize: 22,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: f != null || day.weekday == DateTime.sunday ? feastRed(p) : p.primary)),
              Text(month, style: TextStyle(fontSize: 11, color: p.textMuted)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(weekday, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(f?.name ?? (sameDay(day, DateTime.now()) ? 'Днес' : DateFormat('d MMMM y', 'bg').format(day)),
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: f != null ? FontWeight.w600 : FontWeight.w400,
                      color: f != null ? feastRed(p) : p.textMuted)),
            ]),
          ),
        ]),
      ),
      if (total > 0) ...[
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.border),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Text(monthName, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textMuted)),
              const Spacer(),
              Text('$total ${total == 1 ? 'събитие' : 'събития'}', style: TextStyle(fontSize: 12, color: p.textMuted)),
            ]),
            const SizedBox(height: 6),
            for (final e in top.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(children: [
                  SizedBox(
                      width: 110,
                      child: Text(e.key.label,
                          maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13))),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: e.value / max,
                        minHeight: 7,
                        backgroundColor: p.surfaceAlt,
                        color: p.primary,
                      ),
                    ),
                  ),
                  SizedBox(
                      width: 28,
                      child: Text('${e.value}',
                          textAlign: TextAlign.right,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700))),
                ]),
              ),
          ]),
        ),
      ],
    ]);
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final double size;
  const _RoundButton(this.icon, this.tooltip, this.onTap, {this.size = 44});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onTap,
      icon: Icon(icon, size: size >= 44 ? 26 : 22),
      style: IconButton.styleFrom(
        fixedSize: Size(size, size),
        backgroundColor: p.surface,
        foregroundColor: p.text,
        side: BorderSide(color: p.border),
      ),
    );
  }
}

class _ViewSwitch extends StatelessWidget {
  final CalView value;
  final ValueChanged<CalView> onChanged;
  const _ViewSwitch({required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget item(CalView v, String label) {
      final active = v == value;
      return Expanded(
        child: Semantics(
          selected: active,
          button: true,
          child: Material(
            color: active ? p.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onChanged(v),
              child: SizedBox(
                height: 44,
                child: Center(
                  child: Text(label,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                          color: active ? p.onPrimary : p.chipText)),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.chipBg, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        item(CalView.day, 'Ден'),
        const SizedBox(width: 4),
        item(CalView.week, 'Седмица'),
        const SizedBox(width: 4),
        item(CalView.month, 'Месец'),
      ]),
    );
  }
}

const _weekdayShort = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Нд'];

class _DayCell extends StatelessWidget {
  final DateTime day;
  final bool selected;
  final List<Color> dots;
  final List<Color> leaves;
  final bool dimmed;
  final int count; // събития в деня (без отменените)
  final bool archi; // Архиерейска Литургия
  final Color? duty; // цветът на дежурния свещеник
  final VoidCallback onTap;
  const _DayCell(
      {required this.day,
      required this.selected,
      required this.dots,
      this.leaves = const [],
      required this.onTap,
      this.dimmed = false,
      this.count = 0,
      this.archi = false,
      this.duty});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final today = sameDay(day, DateTime.now());
    final label = DateFormat('EEEE, d MMMM', 'bg').format(day) +
        (today ? ', днес' : '') +
        (selected ? ', избран' : '') +
        (count > 0 ? ', събития: $count' : '') +
        (archi ? ', Архиерейска Литургия' : '') +
        (feastOn(day) != null ? ', ${feastOn(day)!.name}' : '') +
        (leaves.isNotEmpty ? ', почивка' : '') +
        (duty != null ? ', има дежурен' : '');
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          InkResponse(
            onTap: onTap,
            radius: 22,
            child: Stack(clipBehavior: Clip.none, children: [Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                // Избраният – синьо; натоварените дни – по-наситено оцветени.
                color: selected
                    ? p.primary
                    : count > 0 && !dimmed
                        ? p.primary.withValues(alpha: (0.08 + 0.07 * (count.clamp(1, 5) - 1)).toDouble())
                        : Colors.transparent,
                shape: archi ? BoxShape.rectangle : BoxShape.circle,
                borderRadius: archi ? BorderRadius.circular(12) : null,
                // Днес – жълт кръг; Архиерейска Литургия – златна рамка.
                border: archi
                    ? Border.all(color: const Color(0xFFD4A017), width: 3)
                    : today
                        ? Border.all(color: Palette.yellow, width: 3)
                        : null,
              ),
              child: Text('${day.day}',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: selected || today ? FontWeight.w700 : FontWeight.w600,
                      color: selected
                          ? p.onPrimary
                          : dimmed
                              ? p.textMuted.withValues(alpha: 0.5)
                              : duty ?? p.text)),
            ),
            // Празник – малка червена точка горе вдясно (голям празник – по-голяма).
            if (feastOn(day) case final f?)
              Positioned(
                right: f.great ? -1 : 1,
                top: f.great ? -1 : 1,
                child: Container(
                  width: f.great ? 10 : 8,
                  height: f.great ? 10 : 8,
                  decoration: BoxDecoration(
                      color: feastRed(p), shape: BoxShape.circle, border: Border.all(color: p.surface, width: 1.5)),
                ),
              ),
            ]),
          ),
          const SizedBox(height: 2),
          // Точки под деня: по една в цвета на всеки свещеник със събитие;
          // плажен чадър в цвета на свещеника, който почива.
          SizedBox(
            height: 12,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final c in dots.take(leaves.isEmpty ? 3 : 2))
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.symmetric(horizontal: 1),
                    decoration: BoxDecoration(shape: BoxShape.circle, color: c),
                  ),
                if (dots.length > (leaves.isEmpty ? 3 : 2))
                  Text('+${dots.length - (leaves.isEmpty ? 3 : 2)}',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.textMuted)),
                if (leaves.isNotEmpty)
                  Icon(Icons.beach_access_rounded, size: 12, color: leaves.first),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekStrip extends StatelessWidget {
  final DateTime weekStart;
  final DateTime selected;
  final List<Color> Function(DateTime) dots;
  final List<Color> Function(DateTime) leaves;
  final int Function(DateTime) count;
  final bool Function(DateTime) archi;
  final Color? Function(DateTime)? duty;
  final ValueChanged<DateTime> onSelect;
  const _WeekStrip(
      {required this.weekStart,
      required this.selected,
      required this.dots,
      required this.leaves,
      required this.count,
      required this.archi,
      this.duty,
      required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SurfaceCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          for (var i = 0; i < 7; i++)
            Builder(builder: (context) {
              final d = weekStart.add(Duration(days: i));
              final today = sameDay(d, DateTime.now());
              return Column(
                children: [
                  Text(_weekdayShort[i],
                      style: TextStyle(
                          fontSize: 14,
                          color: i == 6 ? feastRed(p) : today ? p.text : p.textMuted,
                          fontWeight: today ? FontWeight.w700 : FontWeight.w400)),
                  const SizedBox(height: 2),
                  _DayCell(
                    day: d,
                    selected: sameDay(d, selected),
                    dots: dots(d),
                    leaves: leaves(d),
                    count: count(d),
                    archi: archi(d),
                    duty: duty?.call(d),
                    onTap: () => onSelect(d),
                  ),
                ],
              );
            }),
        ],
      ),
    );
  }
}

class _MonthGrid extends StatelessWidget {
  final DateTime month;
  final DateTime selected;
  final List<Color> Function(DateTime) dots;
  final List<Color> Function(DateTime) leaves;
  final int Function(DateTime) count;
  final bool Function(DateTime) archi;
  final Color? Function(DateTime)? duty;
  final ValueChanged<DateTime> onSelect;
  const _MonthGrid(
      {required this.month,
      required this.selected,
      required this.dots,
      required this.leaves,
      required this.count,
      required this.archi,
      this.duty,
      required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final first = DateTime(month.year, month.month, 1);
    final start = first.subtract(Duration(days: first.weekday - DateTime.monday));
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final cells = ((first.weekday - 1) + daysInMonth + 6) ~/ 7 * 7;
    return SurfaceCard(
      radius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              for (final w in _weekdayShort)
                SizedBox(
                  width: 44,
                  child: Text(w,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 14, color: w == 'Нд' ? feastRed(p) : p.textMuted)),
                ),
            ],
          ),
          const SizedBox(height: 4),
          for (var row = 0; row < cells ~/ 7; row++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (var col = 0; col < 7; col++)
                    Builder(builder: (context) {
                      final d = DateTime(start.year, start.month, start.day + row * 7 + col);
                      return SizedBox(
                        width: 44,
                        child: _DayCell(
                          day: d,
                          selected: sameDay(d, selected),
                          dots: dots(d),
                          leaves: leaves(d),
                          count: count(d),
                          archi: archi(d),
                          duty: duty?.call(d),
                          dimmed: d.month != month.month,
                          onTap: () => onSelect(d),
                        ),
                      );
                    }),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Голям месец (компютър): във всеки ден – дежурният, почивките и до три
/// събития „час · вид · свещеник“ в цвета на свещеника.
class _BigMonth extends StatelessWidget {
  final DateTime month;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  const _BigMonth({required this.month, required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final cid = s.currentChurchId!;
    final first = DateTime(month.year, month.month, 1);
    final start = first.subtract(Duration(days: first.weekday - DateTime.monday));
    final daysInMonth = DateTime(month.year, month.month + 1, 0).day;
    final rows = ((first.weekday - 1) + daysInMonth + 6) ~/ 7;
    final today = DateTime.now();
    String short(String name) {
      final parts = name.trim().split(RegExp(r'\s+'));
      return parts.length > 2 ? parts.take(2).join(' ') : name;
    }

    // За етикетчето на дежурния – само името, без сана.
    String bare(String name) {
      var n = name.trim();
      for (final r in ClergyRank.values) {
        if (n.startsWith('${r.label} ')) n = n.substring(r.label.length + 1);
      }
      return n.split(RegExp(r'\s+')).first;
    }

    Widget cell(DateTime d) {
      final sel = sameDay(d, selected);
      final isToday = sameDay(d, today);
      final dim = d.month != month.month;
      final events = s.eventsOn(d).where((e) => !e.isCancelled).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      final duty = s.dutyOn(cid, d);
      final leaves = s.leavesOn(cid, d).where((l) => l.status == LeaveStatus.approved).toList();
      final feast = feastOn(d);
      return InkWell(
        onTap: () => onSelect(d),
        child: Container(
          padding: const EdgeInsets.fromLTRB(7, 5, 7, 4),
          decoration: BoxDecoration(
            color: sel
                ? p.primary.withValues(alpha: .10)
                : feast?.great == true
                    ? feastRed(p).withValues(alpha: .06)
                    : null,
            border: Border.all(color: sel ? p.primary : p.border.withValues(alpha: .6), width: sel ? 1.5 : .5),
          ),
          child: Opacity(
            opacity: dim ? .45 : 1,
            child: LayoutBuilder(builder: (context, box) {
            // Колкото събития се побират във височината на деня.
            final room = box.maxHeight - 30 - (leaves.isEmpty ? 0 : 15) - (feast == null ? 0 : 15);
            var max = (room / 19).floor();
            if (events.length > max) max = ((room - 17) / 19).floor();
            if (max < 0) max = 0;
            return ClipRect(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: isToday ? BoxDecoration(color: p.primary, shape: BoxShape.circle) : null,
                  child: Text('${d.day}',
                      style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: isToday ? p.onPrimary : isRedDay(d) ? feastRed(p) : p.text)),
                ),
                const Spacer(),
                // Тесен ден – само цветна точка за дежурния (името е в подсказката).
                if (duty != null && box.maxWidth < 118)
                  Tooltip(
                    message: 'Дежурен: ${s.priestName(duty.userId)}',
                    child: Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(color: p.priest(s.priestIndex(cid, duty.userId)), shape: BoxShape.circle)),
                  )
                else if (duty != null)
                  Flexible(
                    child: Tooltip(
                      message: 'Дежурен: ${s.priestName(duty.userId)}',
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: p.priest(s.priestIndex(cid, duty.userId)).withValues(alpha: .15),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(bare(s.priestName(duty.userId)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.priest(s.priestIndex(cid, duty.userId)))),
                      ),
                    ),
                  ),
              ]),
              if (feast != null)
                Text(feast.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: feastRed(p))),
              for (final l in leaves.take(1))
                Text('почивка: ${short(s.priestName(l.userId))}${leaves.length > 1 ? ' +${leaves.length - 1}' : ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: p.textMuted)),
              const SizedBox(height: 2),
              for (final e in events.take(max))
                Container(
                  margin: const EdgeInsets.only(top: 2),
                  padding: const EdgeInsets.fromLTRB(5, 1, 4, 1),
                  decoration: BoxDecoration(
                    color: p.priest(s.priestIndex(cid, e.assigneeId)).withValues(alpha: .10),
                    borderRadius: BorderRadius.circular(4),
                    border: Border(left: BorderSide(color: p.priest(s.priestIndex(cid, e.assigneeId)), width: 3)),
                  ),
                  child: Text.rich(
                    TextSpan(children: [
                      TextSpan(
                          text: '${fmtTime(e.startsAt)} ',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: e.kind.label),
                      TextSpan(
                          text: ' · ${short(s.priestName(e.assigneeId))}',
                          style: TextStyle(color: p.textMuted)),
                    ]),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              if (events.length > max)
                Text('+ още ${events.length - max}',
                    style: TextStyle(fontSize: 12, color: p.primary, fontWeight: FontWeight.w700)),
            ]),
            );
            }),
          ),
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(children: [
            for (final w in _weekdayShort)
              Expanded(
                child: Text(w,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                        fontSize: 13, color: w == 'Нд' ? feastRed(p) : p.textMuted, fontWeight: FontWeight.w700)),
              ),
          ]),
        ),
        for (var r = 0; r < rows; r++)
          Expanded(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (var c = 0; c < 7; c++)
                Expanded(child: cell(DateTime(start.year, start.month, start.day + r * 7 + c))),
            ]),
          ),
      ]),
    );
  }
}

class _EventRow extends StatelessWidget {
  final ChurchEvent event;
  final bool past;
  final bool isNext;
  final String? owner;
  final bool overlapping;
  final String priestName;
  final Color priestColor;
  final bool forMe;
  final String? confirmation;
  const _EventRow(
      {required this.event,
      required this.past,
      required this.isNext,
      this.owner,
      this.overlapping = false,
      required this.priestName,
      required this.priestColor,
      required this.forMe,
      this.confirmation});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final e = event;
    final until = isNext ? timeUntil(e.startsAt) : null;
    final dark = isNext; // следващото събитие е в тъмна карта
    final mainColor = dark ? Colors.white : (past ? p.textMuted : p.text);
    final subColor = dark ? p.heroMuted : p.textMuted;
    final details = [
      e.placeLabel,
      if (e.shared) 'споделено с храма',
      if (!forMe) priestName,
      if (confirmation != null) confirmation!,
      if (owner != null) owner!,
      if (e.isCancelled)
        'отменено'
      else if (e.isDone)
        'проведено'
      else if (past)
        'приключило',
    ].join(' · ');

    return Material(
      color: dark ? p.heroBg : p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: dark ? p.heroBorder : p.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.push(context,
            MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id))),
        child: EdgeAccent(
          color: past || e.isCancelled ? priestColor.withValues(alpha: .35) : priestColor,
          child: Padding(
          padding: EdgeInsets.symmetric(horizontal: 16, vertical: dark ? 12 : 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 64,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(fmtTime(e.startsAt),
                        style: TextStyle(
                            fontSize: dark ? 24 : 20,
                            fontWeight: FontWeight.w700,
                            color: past ? p.textMuted : mainColor)),
                    Text('до ${fmtTime(e.endsAt)}',
                        style: TextStyle(fontSize: 14, color: subColor)),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        KindChip(e.kind),
                        const Spacer(),
                        if (until != null) YellowTag(until),
                        const SizedBox(width: 8),
                        PriestBadge(name: priestName, color: priestColor, size: 30),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(e.forWhom.isEmpty ? e.kind.label : e.forWhom,
                        style: TextStyle(
                            fontSize: dark ? 19 : 17,
                            fontWeight: FontWeight.w700,
                            color: e.isCancelled ? p.textMuted : mainColor,
                            decoration: e.isCancelled ? TextDecoration.lineThrough : null)),
                    Text(details, style: TextStyle(fontSize: 14, color: subColor)),
                    if (overlapping && !past && !e.isCancelled)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Icon(Icons.warning_amber_rounded,
                              size: 18, color: dark ? Palette.yellow : const Color(0xFF8A5A00)),
                          const SizedBox(width: 4),
                          Text('Застъпване (свещеник или храм)',
                              style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: dark
                                      ? Palette.yellow
                                      : (p.dark ? const Color(0xFFEBCF9C) : const Color(0xFF8A5A00)))),
                        ]),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
        ),
      ),
    );
  }
}


/// Седмица/ден на компютър: решетка с часовете отляво, службите – блокчета
/// с височина колкото траят. Двоен клик на празен час – ново събитие.
class _TimeGrid extends StatefulWidget {
  final DateTime start;
  final int days;
  final DateTime selected;
  final ValueChanged<DateTime> onSelect;
  final ValueChanged<DateTime> onNew;
  const _TimeGrid(
      {required this.start, required this.days, required this.selected, required this.onSelect, required this.onNew});

  @override
  State<_TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<_TimeGrid> {
  static const _hourH = 48.0;
  late final ScrollController _sc = ScrollController(initialScrollOffset: _hourH * 7);

  @override
  void dispose() {
    _sc.dispose();
    super.dispose();
  }

  String _bare(String name) {
    var n = name.trim();
    for (final r in ClergyRank.values) {
      if (n.startsWith('${r.label} ')) n = n.substring(r.label.length + 1);
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final cid = s.currentChurchId!;
    final now = DateTime.now();
    final days = [for (var i = 0; i < widget.days; i++) DateTime(widget.start.year, widget.start.month, widget.start.day + i)];
    final line = p.border.withValues(alpha: .55);

    Widget head(DateTime d) {
      final f = feastOn(d);
      final duty = s.dutyOn(cid, d);
      final leaves = s.leavesOn(cid, d).where((l) => l.status == LeaveStatus.approved).toList();
      final today = sameDay(d, now);
      return InkWell(
        onTap: () => widget.onSelect(d),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          decoration: BoxDecoration(border: Border(left: BorderSide(color: line))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Text(_weekdayShort[d.weekday - 1], style: TextStyle(fontSize: 12, color: p.textMuted)),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                decoration: today ? BoxDecoration(color: p.primary, borderRadius: BorderRadius.circular(10)) : null,
                child: Text('${d.day}',
                    style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: today ? p.onPrimary : isRedDay(d) ? feastRed(p) : p.text)),
              ),
            ]),
            const SizedBox(height: 2),
            Text(f?.name ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: feastRed(p))),
            const SizedBox(height: 4),
            if (duty != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                    color: p.priest(s.priestIndex(cid, duty.userId)).withValues(alpha: .15),
                    borderRadius: BorderRadius.circular(5)),
                child: Text('Дежурен: ${_bare(s.priestName(duty.userId))}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 11, fontWeight: FontWeight.w700, color: p.priest(s.priestIndex(cid, duty.userId)))),
              )
            else
              const SizedBox(height: 16),
            if (leaves.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text('почивка: ${leaves.map((l) => _bare(s.priestName(l.userId))).join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: Palette.yellow)),
              ),
          ]),
        ),
      );
    }

    Widget column(DateTime d) {
      final evs = s.eventsOn(d).where((e) => !e.isCancelled).toList()..sort((a, b) => a.startsAt.compareTo(b.startsAt));
      // Застъпените събития – една до друга.
      final lane = <String, int>{};
      final ends = <DateTime>[];
      for (final e in evs) {
        var l = ends.indexWhere((x) => !x.isAfter(e.startsAt));
        if (l < 0) {
          l = ends.length;
          ends.add(e.endsAt);
        } else {
          ends[l] = e.endsAt;
        }
        lane[e.id] = l;
      }
      final lanes = ends.isEmpty ? 1 : ends.length;
      final today = sameDay(d, now);
      return LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 8) / lanes;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () => widget.onSelect(d),
          onDoubleTapDown: (t) {
            final m = ((t.localPosition.dy / _hourH) * 60).floor() ~/ 30 * 30;
            widget.onNew(DateTime(d.year, d.month, d.day, m ~/ 60, m % 60));
          },
          onDoubleTap: () {},
          child: Container(
            decoration: BoxDecoration(
              color: today ? p.primary.withValues(alpha: .04) : null,
              border: Border(left: BorderSide(color: line)),
            ),
            child: Stack(clipBehavior: Clip.hardEdge, children: [
              for (var h = 1; h < 24; h++)
                Positioned(top: h * _hourH, left: 0, right: 0, child: Container(height: 1, color: line.withValues(alpha: .5))),
              for (final e in evs)
                Positioned(
                  top: (e.startsAt.hour * 60 + e.startsAt.minute) / 60 * _hourH + 1,
                  height: (e.durationMinutes / 60 * _hourH - 3).clamp(20.0, 24 * _hourH),
                  left: 3 + lane[e.id]! * w,
                  width: w - 4,
                  child: _Block(event: e),
                ),
              if (today)
                Positioned(
                  top: (now.hour * 60 + now.minute) / 60 * _hourH,
                  left: 0,
                  right: 0,
                  child: Container(height: 2, color: feastRed(p)),
                ),
            ]),
          ),
        );
      });
    }

    return Container(
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.border)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Container(
          decoration: BoxDecoration(color: p.surfaceAlt, border: Border(bottom: BorderSide(color: p.border))),
          child: IntrinsicHeight(
            child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const SizedBox(width: 56),
              for (final d in days) Expanded(child: head(d)),
            ]),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _sc,
            child: SizedBox(
              height: 24 * _hourH,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(
                  width: 56,
                  child: Stack(children: [
                    for (var h = 1; h < 24; h++)
                      Positioned(
                        top: h * _hourH - 7,
                        right: 8,
                        child: Text('${h.toString().padLeft(2, '0')}:00',
                            style: TextStyle(fontSize: 11, color: p.textMuted, fontFeatures: const [FontFeature.tabularFigures()])),
                      ),
                  ]),
                ),
                for (final d in days) Expanded(child: column(d)),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

class _Block extends StatelessWidget {
  final ChurchEvent event;
  const _Block({required this.event});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final e = event;
    final c = p.priest(s.priestIndex(e.churchId, e.assigneeId));
    final end = e.endsAt;
    return Tooltip(
      message: '${fmtTime(e.startsAt)}–${fmtTime(end)} · ${e.kind.label}${e.forWhom.isEmpty ? '' : ' · ${e.forWhom}'} · ${s.priestName(e.assigneeId)}',
      waitDuration: const Duration(milliseconds: 500),
      child: Material(
        color: Color.alphaBlend(c.withValues(alpha: p.dark ? .20 : .14), p.surface),
        borderRadius: BorderRadius.circular(6),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => EventDetailScreen(eventId: e.id))),
          child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: c, width: 3))),
            padding: const EdgeInsets.fromLTRB(7, 3, 5, 3),
            child: LayoutBuilder(builder: (context, b) {
              return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${fmtTime(e.startsAt)} ${e.kind.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.text)),
                if (b.maxHeight > 34)
                  Text([if (e.forWhom.isNotEmpty) e.forWhom, s.priestName(e.assigneeId)].join(' · '),
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, color: p.textMuted)),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}
