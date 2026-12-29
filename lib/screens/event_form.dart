import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../data/notifier.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/desk_pickers.dart';
import '../widgets/common.dart';
import '../widgets/layout.dart' show desktopShell;
import 'voice.dart';

/// Един и същ формуляр за ново събитие и за редакция.
class EventFormScreen extends StatefulWidget {
  final ChurchEvent draft;
  final bool editing;
  final bool copying;
  /// Телефонът е попълнен от „Кажи на Кайрос“ – полето светва, за да се провери.
  final bool phoneFromVoice;
  const EventFormScreen(
      {super.key,
      required this.draft,
      this.editing = false,
      this.copying = false,
      this.phoneFromVoice = false});

  @override
  State<EventFormScreen> createState() => _EventFormScreenState();
}

class _EventFormScreenState extends State<EventFormScreen> with SingleTickerProviderStateMixin {
  // След диктовка: червено – номерът не е пълен, жълто – пълен, но да се провери.
  // Рамката примигва 3 пъти и остава оцветена, докато отецът не докосне полето.
  late bool _checkPhone = widget.phoneFromVoice && widget.draft.phone.trim().isNotEmpty;
  late final _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  late EventKind _kind = widget.draft.kind;
  late DateTime _start = widget.draft.startsAt;
  late int _duration = widget.draft.durationMinutes;
  late bool _outside = widget.draft.outsideChurch;
  late int? _remind = widget.draft.remindMinutes;
  late bool _alarm = widget.draft.alarm;
  bool _saving = false;
  // Продължителността следва вида, докато не я промените ръчно.
  late bool _durationTouched = widget.editing || widget.copying;
  // Ново събитие „в храма“ е споделено с храма по подразбиране; щом човекът
  // сам избере „Само аз“/„Споделено“, мястото вече не го променя.
  late bool _shared = widget.draft.shared || (!widget.editing && !widget.copying && !widget.draft.outsideChurch);
  bool _sharedTouched = false;
  void _syncShared() {
    if (!_sharedTouched && !widget.editing && !widget.copying) _shared = !_outside;
  }
  late String _assignee = widget.draft.assigneeId;
  // Канцеларията: свещеникът следва дежурния за датата, докато не се избере ръчно.
  bool _assigneeAuto = true;

  /// Кой извършва службата, когато записва канцеларията: дежурният за деня
  /// (ако не е в почивка), иначе първият свободен свещеник; архиерейската – председателят.
  String _officeAssignee(AppState s) {
    final church = widget.draft.churchId;
    final all = s.priestsOf(church);
    if (all.isEmpty) return _assignee;
    if (_kind.occupiesChurch) {
      return (all.where((x) => x.$2.isManager).firstOrNull ?? all.first).$1.id;
    }
    final duty = s.dutyOn(church, _start);
    if (duty != null && !s.isOnLeave(church, duty.userId, _start)) return duty.userId;
    return (all.where((x) => !s.isOnLeave(church, x.$1.id, _start)).firstOrNull ?? all.first).$1.id;
  }
  late final _forWhom = TextEditingController(text: widget.draft.forWhom);
  final _forWhomFocus = FocusNode();
  late final _phone = TextEditingController(text: widget.draft.phone);
  late final _address = TextEditingController(text: widget.draft.address);
  late final _note = TextEditingController(text: widget.draft.note);

  @override
  void initState() {
    super.initState();
    if (_checkPhone) _blinkThree();
  }

  Future<void> _blinkThree() async {
    try {
      for (var i = 0; i < 3 && mounted; i++) {
        await _blink.forward(from: 0).orCancel;
        await _blink.reverse().orCancel;
      }
    } on TickerCanceled {
      // Отецът докосна полето – миганието спира.
    }
  }

  /// Пълен ли е номерът: 10 цифри, или +359 и още 9.
  static bool phoneComplete(String phone) {
    final t = phone.trim();
    final d = t.replaceAll(RegExp(r'\D'), '');
    if (t.startsWith('+') || d.startsWith('359')) return d.length == 12;
    return d.length == 10;
  }

  void _phoneSeen() {
    if (!_checkPhone) return;
    _blink.stop();
    setState(() => _checkPhone = false);
  }

  // Едно и също дърво и при проверка, и без – иначе полето губи фокуса при докосване.
  Widget _phoneField(TextStyle style) {
    final ok = phoneComplete(_phone.text);
    final c = ok ? Palette.yellow : const Color(0xFFE5534B);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AnimatedBuilder(
        animation: _blink,
        builder: (context, child) => DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            boxShadow: _checkPhone
                ? [BoxShadow(color: c.withValues(alpha: .15 + .35 * _blink.value), spreadRadius: 4)]
                : const [],
          ),
          child: child,
        ),
        child: TextField(
          controller: _phone,
          keyboardType: TextInputType.phone,
          style: style,
          onTap: _phoneSeen,
          onChanged: (_) => _phoneSeen(),
          decoration: _checkPhone
              ? InputDecoration(
                  fillColor: c.withValues(alpha: .12),
                  enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: c, width: 2)),
                )
              : const InputDecoration(),
        ),
      ),
      if (_checkPhone) ...[
        const SizedBox(height: 6),
        Row(children: [
          Icon(ok ? Icons.info_outline_rounded : Icons.warning_amber_rounded, size: 18, color: c),
          const SizedBox(width: 6),
          Expanded(
            child: Text(ok ? 'Проверете номера.' : 'Номерът изглежда непълен – проверете го.',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c)),
          ),
        ]),
      ],
    ]);
  }

  @override
  void dispose() {
    _blink.dispose();
    for (final c in [_forWhom, _phone, _address, _note]) {
      c.dispose();
    }
    _forWhomFocus.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final d = await pickDate(context, initial: _start, firstDate: DateTime(2020), lastDate: DateTime(2100));
    if (d != null) {
      setState(() => _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute));
      _announceOverlap();
    }
  }

  /// Колко застъпвания има: на свещеника и в храма.
  int _conflicts() {
    final s = AppScope.read(context);
    return s.overlapsFor(_probe).length + s.placeOverlapsFor(_probe).length;
  }

  /// Казва веднага, ако избраният час се застъпва с друго събитие
  /// на същия свещеник или с друго събитие в храма.
  void _announceOverlap() {
    if (!mounted) return;
    final s = AppScope.read(context);
    final mine = s.overlapsFor(_probe);
    final place = s.placeOverlapsFor(_probe);
    if (mine.isNotEmpty) {
      showMessage(
          context,
          mine.length == 1
              ? 'Внимание: по това време свещеникът има ${eventShortLabel(mine.first)}'
              : 'Внимание: по това време свещеникът има ${mine.length} други събития');
    } else if (place.isNotEmpty) {
      final o = place.first;
      showMessage(context,
          'Внимание: в храма по това време има ${o.kind.label.toLowerCase()} (${s.priestName(o.assigneeId)})');
    }
  }

  Future<void> _pickTime() async {
    final t = await pickTime(context, initial: TimeOfDay.fromDateTime(_start));
    if (t != null) {
      setState(() => _start = DateTime(_start.year, _start.month, _start.day, t.hour, t.minute));
      _announceOverlap();
    }
  }

  /// Временно копие с текущите дата, час и продължителност – за проверка за застъпване.
  ChurchEvent get _probe => ChurchEvent(
        id: widget.draft.id,
        ownerId: widget.draft.ownerId,
        churchId: widget.draft.churchId,
        kind: _kind,
        startsAt: _start,
        durationMinutes: _duration,
        assigneeId: _assignee,
        outsideChurch: _outside,
      );

  void _changeDuration(int delta) {
    final before = _conflicts();
    setState(() {
      _durationTouched = true;
      _duration = (_duration + delta).clamp(minDurationMinutes, maxDurationMinutes);
    });
    // При удължаване съобщаваме само ако се появи ново застъпване.
    if (_conflicts() > before) _announceOverlap();
  }

  Future<void> _save() async {
    final state = AppScope.read(context);
    final overlaps = state.overlapsFor(_probe);
    final place = state.placeOverlapsFor(_probe);
    if (overlaps.isNotEmpty || place.isNotEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Застъпване'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (overlaps.isNotEmpty) ...[
                Text('В ${fmtRange(_probe)} свещеникът вече има:',
                    style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 8),
                for (final o in overlaps)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• ${eventShortLabel(o)}',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
              ],
              if (place.isNotEmpty) ...[
                if (overlaps.isNotEmpty) const SizedBox(height: 12),
                Text('В храма по това време има:', style: const TextStyle(fontSize: 18)),
                const SizedBox(height: 8),
                for (final o in place)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• ${eventShortLabel(o)} – ${state.priestName(o.assigneeId)}',
                        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
              ],
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false), child: const Text('Промени часа')),
            TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(widget.editing ? 'Запази въпреки това' : 'Запиши въпреки това')),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final e = widget.draft
      ..kind = _kind
      ..startsAt = _start
      ..durationMinutes = _duration
      ..forWhom = _forWhom.text.trim()
      ..phone = _phone.text.trim()
      ..outsideChurch = _outside
      ..address = _outside ? _address.text.trim() : ''

      ..remindMinutes = _remind
      ..alarm = _remind != null && _alarm
      ..assigneeId = _assignee
      ..shared = _shared || _assignee != widget.draft.ownerId
      ..note = _note.text.trim();
    final nav = Navigator.of(context);
    setState(() => _saving = true);
    try {
      await state.saveEvent(e);
      nav.pop(true);
    } on AppError catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, err.message);
    }
  }

  Widget _section(String label, Widget child) => Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [FieldLabel(label), child],
        ),
      );

  Widget _pickerButton(String text, IconData icon, VoidCallback onTap) {
    final p = Palette.of(context);
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        foregroundColor: p.text,
        backgroundColor: p.surfaceAlt,
        side: BorderSide(color: p.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(_desk ? 8 : 16)),
        minimumSize: Size.fromHeight(_desk ? 44 : 56),
        padding: EdgeInsets.symmetric(horizontal: _desk ? 12 : 16),
      ),
      child: Row(children: [
        Icon(icon, color: p.textMuted, size: _desk ? 18 : null),
        const SizedBox(width: 10),
        Expanded(
          child: Text(text,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: _desk ? 15 : 18, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }

  bool get _desk => desktopShell.value;

  /// Падащо меню „Свещеник“ – кой ще извърши събитието.
  Widget _priestPicker(TextStyle fieldStyle) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    final church = widget.draft.churchId;
    // Свещениците в одобрена почивка в този ден не се предлагат
    // (освен вече избрания, за да не изчезне от полето).
    final priests = s
        .priestsOf(church)
        .where((x) => x.$1.id == _assignee || !s.isOnLeave(church, x.$1.id, _start))
        .toList();
    final onLeave = s.priestsOf(church).where((x) => s.isOnLeave(church, x.$1.id, _start)).toList();
    final assigneeOnLeave = s.isOnLeave(church, _assignee, _start);
    // Само записалият може да смени свещеника; при един свещеник менюто не трябва.
    if (priests.length < 2 && !assigneeOnLeave) return const SizedBox.shrink();
    final canChange = widget.draft.ownerId == s.currentUser?.id;
    // Дежурният за деня – предлага се за новите събития.
    final duty = s.dutyOn(church, _start);
    final String? dutyUser = duty != null && !s.isOnLeave(church, duty.userId, _start) ? duty.userId : null;
    return _section(
      'Свещеник',
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      DropdownButtonFormField<String>(
        key: ValueKey('priest-${_start.year}-${_start.month}-${_start.day}'),
        isExpanded: true,
        initialValue: _assignee,
        style: fieldStyle.copyWith(color: p.text),
        items: [
          for (final (u, _) in priests)
            DropdownMenuItem(
              value: u.id,
              child: Row(children: [
                PriestBadge(
                    name: u.fullName,
                    color: p.priest(s.priestIndex(widget.draft.churchId, u.id)),
                    size: _desk ? 24 : 32,
                    userId: u.id),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                      (u.id == s.currentUser?.id ? '${u.fullName} (аз)' : u.fullName) +
                          (s.isOnLeave(church, u.id, _start) ? ' – в почивка' : '') +
                          (dutyUser == u.id ? ' · дежурен' : ''),
                      overflow: TextOverflow.ellipsis),
                ),
              ]),
            ),
        ],
        onChanged: canChange
            ? (v) {
                if (v == null) return;
                setState(() {
                  _assignee = v;
                  _assigneeAuto = false;
                });
                _announceOverlap();
              }
            : null,
      ),
      if (dutyUser != null && canChange && _assignee != dutyUser)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
            decoration: BoxDecoration(
              color: p.priest(s.priestIndex(church, dutyUser)).withValues(alpha: .13),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.priest(s.priestIndex(church, dutyUser))),
            ),
            child: Row(children: [
              const Icon(Icons.event_repeat_rounded, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text('Дежурен на тази дата: ${s.priestName(dutyUser)}',
                    style: TextStyle(fontSize: _desk ? 13.5 : 16, fontWeight: FontWeight.w600)),
              ),
              TextButton(
                onPressed: () {
                  setState(() => _assignee = dutyUser);
                  _announceOverlap();
                },
                child: const Text('Възложи'),
              ),
            ]),
          ),
        )
      else if (dutyUser != null && _assignee == dutyUser)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('✓ Дежурният за тази дата', style: TextStyle(fontSize: 14, color: p.textMuted)),
        ),
      if (assigneeOnLeave && _assignee != s.currentUser?.id)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${s.priestName(_assignee)} е в почивка в този ден – изберете друг свещеник.',
              style: TextStyle(
                  fontSize: 16, fontWeight: FontWeight.w600, color: Theme.of(context).colorScheme.error)),
        )
      else if (onLeave.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('В почивка този ден: ${onLeave.map((x) => x.$1.fullName).join(', ')}',
              style: TextStyle(fontSize: 14, color: p.textMuted)),
        ),
      ]),
    );
  }

  Widget _durationControl() {
    final p = Palette.of(context);
    Widget stepButton(IconData icon, String tooltip, VoidCallback? onTap) => IconButton(
          tooltip: tooltip,
          onPressed: onTap,
          icon: Icon(icon, size: _desk ? 20 : 26),
          style: IconButton.styleFrom(
            fixedSize: Size.square(_desk ? 34 : 56),
            minimumSize: Size.square(_desk ? 34 : 56),
            shape: _desk ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(7)) : null,
            backgroundColor: p.surface,
            foregroundColor: p.primary,
            disabledForegroundColor: p.border,
            side: BorderSide(color: p.border),
          ),
        );
    return Container(
      padding: EdgeInsets.all(_desk ? 4 : 6),
      decoration: BoxDecoration(
        color: p.surfaceAlt,
        borderRadius: BorderRadius.circular(_desk ? 8 : 16),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          stepButton(
              Icons.remove_rounded,
              'С $durationStepMinutes минути по-кратко',
              _duration > minDurationMinutes
                  ? () => _changeDuration(-durationStepMinutes)
                  : null),
          Expanded(
            child: Column(
              children: [
                Text(fmtDuration(_duration),
                    style: TextStyle(fontSize: _desk ? 15 : 22, fontWeight: FontWeight.w700)),
                Text('до ${fmtTime(_start.add(Duration(minutes: _duration)))}',
                    style: TextStyle(fontSize: _desk ? 12 : 16, color: p.textMuted)),
              ],
            ),
          ),
          stepButton(
              Icons.add_rounded,
              'С $durationStepMinutes минути по-дълго',
              _duration < maxDurationMinutes
                  ? () => _changeDuration(durationStepMinutes)
                  : null),
        ],
      ),
    );
  }

  Widget _choice(String label, bool active, VoidCallback onTap) {
    final p = Palette.of(context);
    return Expanded(
      child: Semantics(
        selected: active,
        button: true,
        child: Material(
          color: active ? p.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(_desk ? 6 : 12),
          child: InkWell(
            borderRadius: BorderRadius.circular(_desk ? 6 : 12),
            onTap: onTap,
            child: SizedBox(
              height: _desk ? 34 : 48,
              child: Center(
                child: Text(label,
                    style: TextStyle(
                        fontSize: _desk ? 13.5 : 16,
                        fontWeight: FontWeight.w700,
                        color: active ? p.onPrimary : p.chipText)),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _twoWay(String a, String b, bool second, ValueChanged<bool> onChanged) {
    final p = Palette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(color: p.chipBg, borderRadius: BorderRadius.circular(_desk ? 8 : 16)),
      child: Row(children: [
        _choice(a, !second, () => onChanged(false)),
        const SizedBox(width: 4),
        _choice(b, second, () => onChanged(true)),
      ]),
    );
  }

  void _setKind(EventKind k) {
    setState(() {
                    // При смяна на вида „къде“ следва подразбирането за вида,
                    // докато потребителят не е въвел адрес.
                    if (_address.text.isEmpty) _outside = k.defaultOutside;
                    _kind = k;
                    if (!_durationTouched) _duration = k.defaultMinutes;
                    // Архиерейска Литургия: 08:00–14:00 в избрания ден.
                    final h = k.defaultStartHour;
                    if (k.occupiesChurch) _assignee = widget.draft.ownerId;
                    if (h != null) {
                      _start = DateTime(_start.year, _start.month, _start.day, h);
                      _duration = k.defaultMinutes;
                      _outside = false;
                    }
                    _syncShared();
                  });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final fieldStyle = TextStyle(fontSize: desktopShell.value ? 15 : 18, fontWeight: FontWeight.w600);
    {
      final st = AppScope.of(context);
      if (!widget.editing &&
          st.isOfficeIn(widget.draft.churchId) &&
          (_assigneeAuto || _assignee == widget.draft.ownerId)) {
        _assignee = _officeAssignee(st);
      }
    }
    // Компютър: прозорец в две колони – видът с бутони, долу „Отказ“ и „Запиши“.
    if (desktopShell.value) {
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.maybePop(context),
          const SingleActivator(LogicalKeyboardKey.enter, control: true): () {
            if (!_saving) _save();
          },
        },
        child: Focus(
          autofocus: true,
          child: Scaffold(
            backgroundColor: p.surface,
            body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Container(
                padding: const EdgeInsets.fromLTRB(22, 12, 10, 12),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
                child: Row(children: [
                  Expanded(
                    child: Text(widget.editing ? 'Редакция' : widget.copying ? 'Копие на събитие' : 'Ново събитие',
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                  if (!widget.editing && !widget.copying)
                    IconButton(
                      tooltip: 'Кажи на Кайрос',
                      icon: Icon(Icons.mic_rounded, color: p.textMuted),
                      onPressed: () => openVoice(context, widget.draft, replace: true),
                    ),
                  IconButton(
                    tooltip: 'Затвори (Esc)',
                    icon: Icon(Icons.close_rounded, color: p.textMuted),
                    onPressed: () => Navigator.maybePop(context),
                  ),
                ]),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                  children: [
                    FieldLabel('Вид'),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final k in EventKind.values)
                        ChoiceChip(
                          label: Text(k.label),
                          selected: _kind == k,
                          showCheckmark: false,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _setKind(k),
                        ),
                    ]),
                    const SizedBox(height: 16),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(
                child: _section('Дата',
                    _pickerButton(fmtDayLong(_start), Icons.event_outlined, _pickDate)),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 130,
                child: _section('Час',
                    _pickerButton(fmtTime(_start), Icons.schedule_outlined, _pickTime)),
              ),
            ]),
                      ])),
                      const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _section('Продължителност', _durationControl()),
                      ])),
                    ]),
            // Предупреждението е точно под датата и часа, за да се види веднага.
            Builder(builder: (context) {
              final s = AppScope.of(context);
              final overlaps = s.overlapsFor(_probe);
              final place = s.placeOverlapsFor(_probe);
              if (overlaps.isEmpty && place.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(children: [
                  if (overlaps.isNotEmpty)
                    OverlapNotice(
                      overlaps,
                      otherChurch: (o) =>
                          o.churchId == widget.draft.churchId ? '' : s.churchName(o.churchId),
                    ),
                  if (overlaps.isNotEmpty && place.isNotEmpty) const SizedBox(height: 10),
                  if (place.isNotEmpty)
                    OverlapNotice(
                      place,
                      title: s.placeOverlapTitle(_probe, place),
                      suffix: (o) => s.priestName(o.assigneeId),
                    ),
                ]),
              );
            }),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (!_kind.occupiesChurch) _priestPicker(fieldStyle),
                      ])),
                      if (!_kind.occupiesChurch) const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _section(
              'За кого',
              // Предлага последно въведените имена; изборът попълва и телефона.
              RawAutocomplete<(String, String)>(
                textEditingController: _forWhom,
                focusNode: _forWhomFocus,
                optionsBuilder: (v) =>
                    v.text.trim().isEmpty
                    ? const <(String, String)>[]
                    : AppScope.read(context).recentContacts(v.text),
                displayStringForOption: (o) => o.$1,
                onSelected: (o) {
                  if (_phone.text.trim().isEmpty && o.$2.isNotEmpty) {
                    setState(() => _phone.text = o.$2);
                  }
                },
                fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                  controller: controller,
                  focusNode: focusNode,
                  textCapitalization: TextCapitalization.words,
                  style: fieldStyle,
                  decoration: const InputDecoration(hintText: 'например Иван Петров'),
                ),
                optionsViewBuilder: (context, onSelected, options) {
                  final p = Palette.of(context);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 6,
                      color: p.surface,
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            maxHeight: 280, maxWidth: MediaQuery.of(context).size.width - 40),
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          shrinkWrap: true,
                          children: [
                            for (final o in options)
                              ListTile(
                                minTileHeight: 52,
                                leading: const Icon(Icons.history_rounded),
                                title: Text(o.$1, style: const TextStyle(fontSize: 15)),
                                subtitle: o.$2.isEmpty ? null : Text(o.$2),
                                onTap: () => onSelected(o),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
                      ])),
                    ]),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _section('Телефон за връзка', _phoneField(fieldStyle)),
                      ])),
                      const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _section(
                'Къде',
                _twoWay('В храма', 'Извън храма', _outside, (v) => setState(() {
                      _outside = v;
                      _syncShared();
                    }))),
                      ])),
                    ]),
            if (_outside)
              _section(
                'Адрес',
                TextField(
                  controller: _address,
                  textCapitalization: TextCapitalization.sentences,
                  style: fieldStyle,
                  maxLines: 2,
                  minLines: 1,
                ),
              ),
                    Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _section(
              'Напомняне',
              DropdownButtonFormField<int?>(
                initialValue: _remind,
                style: fieldStyle.copyWith(color: p.text),
                items: [
                  for (final entry in reminderOptions.entries)
                    DropdownMenuItem<int?>(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _remind = v),
              ),
            ),
                      ])),
                      const SizedBox(width: 16),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_remind != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.border),
                  ),
                  child: SwitchListTile(
                    value: _alarm,
                    onChanged: (v) async {
                      setState(() => _alarm = v);
                      if (v) await Notifier.requestAlarmPermissions();
                    },
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    title: const Text('Аларма',
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        _alarm
                            ? 'Звъни като будилник, докато не натиснете „Спри“'
                            : 'Само известие с кратък звук',
                        style: TextStyle(fontSize: 13.5, color: p.textMuted)),
                  ),
                ),
              ),
                      ])),
                    ]),
            if (stockForEvent(_kind).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Builder(builder: (context) {
                  final need = stockForEvent(_kind);
                  final church = widget.draft.churchId;
                  final bal = AppScope.of(context).canSeeCash(church) ? AppScope.of(context).stockOf(church) : null;
                  final what = need.entries
                      .map((e) => '${e.value} ${switch (e.key) {
                            StockItem.certBaptism => e.value == 1 ? 'кръщелно свидетелство' : 'кръщелни свидетелства',
                            StockItem.certWedding => e.value == 1 ? 'венчално свидетелство' : 'венчални свидетелства',
                            StockItem.diploma => e.value == 1 ? 'грамота' : 'грамоти',
                            _ => e.key.label,
                          }}')
                      .join(' и ');
                  final short = bal != null && need.entries.any((e) => bal[e.key]! < e.value && bal[e.key]! >= 0);
                  final have = bal == null
                      ? ''
                      : ' В склада: ${need.keys.map((i) => '${i.label.toLowerCase()} ${bal[i]}').join(', ')}.'
                          '${short ? ' Не стигат – заредете склада, иначе събитието няма да може да се отбележи като проведено.' : ''}';
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.inventory_2_outlined, size: 20, color: p.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          'Когато се отбележи като проведено, от склада ${need.values.fold(0, (a, b) => a + b) == 1 ? 'ще излезе' : 'ще излязат'} $what.$have',
                          style: TextStyle(fontSize: 13.5, color: p.textMuted)),
                    ),
                  ]);
                }),
              ),
            if (_kind.occupiesChurch)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Архиерейската Литургия е за целия храм: всички свещеници получават известие '
                    'и потвърждават с „Приемам“.',
                    style: TextStyle(fontSize: 13.5, color: p.textMuted)),
              )
            else if (_assignee == widget.draft.ownerId)
              _section(
                  'Кой го вижда',
                  _twoWay('Само аз', 'Споделено с храма', _shared, (v) => setState(() {
                        _shared = v;
                        _sharedTouched = true;
                      })))
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Събитие за колега се вижда от целия храм, а '
                    '${AppScope.read(context).priestName(_assignee)} получава известие.',
                    style: TextStyle(fontSize: 13.5, color: p.textMuted)),
              ),
            _section(
              'Бележка',
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                style: fieldStyle,
                minLines: 2,
                maxLines: 5,
              ),
            ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(22, 10, 16, 10),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
                child: Row(children: [
                  Text('Ctrl+Enter – запиши · Esc – затвори', style: TextStyle(fontSize: 12, color: p.textMuted)),
                  const Spacer(),
                  OutlinedButton(
                    onPressed: () => Navigator.maybePop(context),
                    style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.border)),
                    child: const Text('Отказ'),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: _saving ? null : _save,
                    child: Text(_saving ? 'Записване…' : (widget.editing ? 'Запази' : 'Запиши')),
                  ),
                ]),
              ),
            ]),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
          title: Text(widget.editing
              ? 'Редакция'
              : widget.copying
                  ? 'Копие на събитие'
                  : 'Ново събитие'),
          actions: [
            if (!widget.editing && !widget.copying)
              IconButton(
                tooltip: 'Кажи на Кайрос',
                icon: const Icon(Icons.mic_rounded),
                onPressed: () => openVoice(context, widget.draft, replace: true),
              ),
          ]),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (!_kind.occupiesChurch) _priestPicker(fieldStyle),
            _section(
              'Вид',
              DropdownButtonFormField<EventKind>(
                initialValue: _kind,
                style: fieldStyle.copyWith(color: p.text),
                items: [
                  for (final k in EventKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: (k) {
                  if (k != null) _setKind(k);
                },
              ),
            ),
            Row(children: [
              Expanded(
                child: _section('Дата',
                    _pickerButton(fmtDayLong(_start), Icons.event_outlined, _pickDate)),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 130,
                child: _section('Час',
                    _pickerButton(fmtTime(_start), Icons.schedule_outlined, _pickTime)),
              ),
            ]),
            // Предупреждението е точно под датата и часа, за да се види веднага.
            Builder(builder: (context) {
              final s = AppScope.of(context);
              final overlaps = s.overlapsFor(_probe);
              final place = s.placeOverlapsFor(_probe);
              if (overlaps.isEmpty && place.isEmpty) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Column(children: [
                  if (overlaps.isNotEmpty)
                    OverlapNotice(
                      overlaps,
                      otherChurch: (o) =>
                          o.churchId == widget.draft.churchId ? '' : s.churchName(o.churchId),
                    ),
                  if (overlaps.isNotEmpty && place.isNotEmpty) const SizedBox(height: 10),
                  if (place.isNotEmpty)
                    OverlapNotice(
                      place,
                      title: s.placeOverlapTitle(_probe, place),
                      suffix: (o) => s.priestName(o.assigneeId),
                    ),
                ]),
              );
            }),
            _section('Продължителност', _durationControl()),
            _section(
              'За кого',
              // Предлага последно въведените имена; изборът попълва и телефона.
              RawAutocomplete<(String, String)>(
                textEditingController: _forWhom,
                focusNode: _forWhomFocus,
                optionsBuilder: (v) =>
                    v.text.trim().isEmpty
                    ? const <(String, String)>[]
                    : AppScope.read(context).recentContacts(v.text),
                displayStringForOption: (o) => o.$1,
                onSelected: (o) {
                  if (_phone.text.trim().isEmpty && o.$2.isNotEmpty) {
                    setState(() => _phone.text = o.$2);
                  }
                },
                fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextField(
                  controller: controller,
                  focusNode: focusNode,
                  textCapitalization: TextCapitalization.words,
                  style: fieldStyle,
                  decoration: const InputDecoration(hintText: 'например Иван Петров'),
                ),
                optionsViewBuilder: (context, onSelected, options) {
                  final p = Palette.of(context);
                  return Align(
                    alignment: Alignment.topLeft,
                    child: Material(
                      elevation: 6,
                      color: p.surface,
                      borderRadius: BorderRadius.circular(16),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                            maxHeight: 280, maxWidth: MediaQuery.of(context).size.width - 40),
                        child: ListView(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          shrinkWrap: true,
                          children: [
                            for (final o in options)
                              ListTile(
                                minTileHeight: 52,
                                leading: const Icon(Icons.history_rounded),
                                title: Text(o.$1, style: const TextStyle(fontSize: 18)),
                                subtitle: o.$2.isEmpty ? null : Text(o.$2),
                                onTap: () => onSelected(o),
                              ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            _section('Телефон за връзка', _phoneField(fieldStyle)),
            _section(
                'Къде',
                _twoWay('В храма', 'Извън храма', _outside, (v) => setState(() {
                      _outside = v;
                      _syncShared();
                    }))),
            if (_outside)
              _section(
                'Адрес',
                TextField(
                  controller: _address,
                  textCapitalization: TextCapitalization.sentences,
                  style: fieldStyle,
                  maxLines: 2,
                  minLines: 1,
                ),
              ),
            _section(
              'Напомняне',
              DropdownButtonFormField<int?>(
                initialValue: _remind,
                style: fieldStyle.copyWith(color: p.text),
                items: [
                  for (final entry in reminderOptions.entries)
                    DropdownMenuItem<int?>(value: entry.key, child: Text(entry.value)),
                ],
                onChanged: (v) => setState(() => _remind = v),
              ),
            ),
            if (_remind != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  decoration: BoxDecoration(
                    color: p.surfaceAlt,
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.border),
                  ),
                  child: SwitchListTile(
                    value: _alarm,
                    onChanged: (v) async {
                      setState(() => _alarm = v);
                      if (v) await Notifier.requestAlarmPermissions();
                    },
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                    title: const Text('Аларма',
                        style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                    subtitle: Text(
                        _alarm
                            ? 'Звъни като будилник, докато не натиснете „Спри“'
                            : 'Само известие с кратък звук',
                        style: TextStyle(fontSize: 16, color: p.textMuted)),
                  ),
                ),
              ),
            if (stockForEvent(_kind).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Builder(builder: (context) {
                  final need = stockForEvent(_kind);
                  final church = widget.draft.churchId;
                  final bal = AppScope.of(context).canSeeCash(church) ? AppScope.of(context).stockOf(church) : null;
                  final what = need.entries
                      .map((e) => '${e.value} ${switch (e.key) {
                            StockItem.certBaptism => e.value == 1 ? 'кръщелно свидетелство' : 'кръщелни свидетелства',
                            StockItem.certWedding => e.value == 1 ? 'венчално свидетелство' : 'венчални свидетелства',
                            StockItem.diploma => e.value == 1 ? 'грамота' : 'грамоти',
                            _ => e.key.label,
                          }}')
                      .join(' и ');
                  final short = bal != null && need.entries.any((e) => bal[e.key]! < e.value && bal[e.key]! >= 0);
                  final have = bal == null
                      ? ''
                      : ' В склада: ${need.keys.map((i) => '${i.label.toLowerCase()} ${bal[i]}').join(', ')}.'
                          '${short ? ' Не стигат – заредете склада, иначе събитието няма да може да се отбележи като проведено.' : ''}';
                  return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(Icons.inventory_2_outlined, size: 20, color: p.textMuted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                          'Когато се отбележи като проведено, от склада ${need.values.fold(0, (a, b) => a + b) == 1 ? 'ще излезе' : 'ще излязат'} $what.$have',
                          style: TextStyle(fontSize: 16, color: p.textMuted)),
                    ),
                  ]);
                }),
              ),
            if (_kind.occupiesChurch)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Архиерейската Литургия е за целия храм: всички свещеници получават известие '
                    'и потвърждават с „Приемам“.',
                    style: TextStyle(fontSize: 16, color: p.textMuted)),
              )
            else if (_assignee == widget.draft.ownerId)
              _section(
                  'Кой го вижда',
                  _twoWay('Само аз', 'Споделено с храма', _shared, (v) => setState(() {
                        _shared = v;
                        _sharedTouched = true;
                      })))
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Събитие за колега се вижда от целия храм, а '
                    '${AppScope.read(context).priestName(_assignee)} получава известие.',
                    style: TextStyle(fontSize: 16, color: p.textMuted)),
              ),
            _section(
              'Бележка',
              TextField(
                controller: _note,
                textCapitalization: TextCapitalization.sentences,
                style: fieldStyle,
                minLines: 2,
                maxLines: 5,
              ),
            ),
            const SizedBox(height: 4),
            FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Записване…' : (widget.editing ? 'Запази' : 'Запиши'))),
          ],
        ),
      ),
    );
  }
}
