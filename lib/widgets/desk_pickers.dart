import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/feasts.dart';
import '../theme.dart';
import 'layout.dart' show desktopShell;

/// Избор на дата, на период и на час. На телефона – обичайните прозорци на
/// Android; на компютъра – малки прозорци в средата, удобни за мишка:
/// два месеца един до друг, посочване, червени празници, „Отказ“ и „Избери“.

const _months = [
  'януари', 'февруари', 'март', 'април', 'май', 'юни',
  'юли', 'август', 'септември', 'октомври', 'ноември', 'декември',
];
const _wd = ['пн', 'вт', 'ср', 'чт', 'пт', 'сб', 'нд'];

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);
String _dm(DateTime d) => '${d.day} ${_months[d.month - 1]}';
String _dmy(DateTime d) => '${_dm(d)} ${d.year}';
String _days(int n) => n == 1 ? '1 ден' : '$n дни';

Color _red(Palette p) => p.dark ? const Color(0xFFF28B82) : const Color(0xFFC0392B);

/// Период от–до. Ако [withNote] е зададено, в същия прозорец има и поле за бележка;
/// тогава резултатът е `(период, бележка)`.
Future<(DateTimeRange, String)?> pickDateRangeWithNote(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initial,
  String title = 'Изберете период',
  String saveText = 'Избери',
  String? notePlaceholder,
}) async {
  if (!desktopShell.value) {
    final r = await showDateRangePicker(
      context: context,
      firstDate: firstDate,
      lastDate: lastDate,
      initialDateRange: initial,
      helpText: title,
      saveText: saveText,
      initialEntryMode: DatePickerEntryMode.calendarOnly,
    );
    return r == null ? null : (r, '');
  }
  return showDialog<(DateTimeRange, String)>(
    context: context,
    builder: (_) => _RangeDialog(
      first: _day(firstDate),
      last: _day(lastDate),
      initial: initial,
      title: title,
      saveText: saveText,
      notePlaceholder: notePlaceholder,
    ),
  );
}

Future<DateTimeRange?> pickDateRange(
  BuildContext context, {
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initial,
  String title = 'Изберете период',
  String saveText = 'Избери',
}) async =>
    (await pickDateRangeWithNote(context,
            firstDate: firstDate, lastDate: lastDate, initial: initial, title: title, saveText: saveText))
        ?.$1;

/// Една дата.
Future<DateTime?> pickDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime firstDate,
  required DateTime lastDate,
  String title = 'Изберете дата',
}) {
  if (!desktopShell.value) {
    return showDatePicker(
        context: context, initialDate: initial, firstDate: firstDate, lastDate: lastDate, helpText: title);
  }
  return showDialog<DateTime>(
    context: context,
    builder: (_) => _DateDialog(first: _day(firstDate), last: _day(lastDate), initial: _day(initial), title: title),
  );
}

/// Час. На компютъра – готови часове през половин час и поле за точен час.
Future<TimeOfDay?> pickTime(BuildContext context, {required TimeOfDay initial, String title = 'Изберете час'}) {
  if (!desktopShell.value) {
    return showTimePicker(
        context: context, initialTime: initial, helpText: title, initialEntryMode: TimePickerEntryMode.dial);
  }
  return showDialog<TimeOfDay>(context: context, builder: (_) => _TimeDialog(initial: initial, title: title));
}

// ─────────────────────────── общи части ───────────────────────────

class _Frame extends StatelessWidget {
  final String title;
  final double width;
  final Widget body;
  final Widget? footerLeft;
  final String saveText;
  final VoidCallback? onSave;
  const _Frame(
      {required this.title, required this.width, required this.body, this.footerLeft, required this.saveText, this.onSave});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter): () => onSave?.call(),
        const SingleActivator(LogicalKeyboardKey.numpadEnter): () => onSave?.call(),
      },
      child: Dialog(
        backgroundColor: p.surface,
        insetPadding: const EdgeInsets.all(24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          width: width,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 12),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.border))),
              child: Row(children: [
                Expanded(child: Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700))),
                IconButton(
                  tooltip: 'Затвори (Esc)',
                  icon: Icon(Icons.close_rounded, size: 20, color: p.textMuted),
                  onPressed: () => Navigator.pop(context),
                ),
              ]),
            ),
            Flexible(child: SingleChildScrollView(padding: const EdgeInsets.fromLTRB(20, 16, 20, 16), child: body)),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 10, 14, 10),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
              child: Row(children: [
                Expanded(child: footerLeft ?? const SizedBox.shrink()),
                OutlinedButton(
                  onPressed: () => Navigator.pop(context),
                  style: OutlinedButton.styleFrom(foregroundColor: p.text, side: BorderSide(color: p.border), minimumSize: const Size(0, 40)),
                  child: const Text('Отказ'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                    onPressed: onSave, style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), child: Text(saveText)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _NavBtn extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback? onTap;
  const _NavBtn(this.icon, this.tip, this.onTap);
  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return IconButton(
      tooltip: tip,
      onPressed: onTap,
      icon: Icon(icon, size: 20),
      style: IconButton.styleFrom(
        fixedSize: const Size(32, 32),
        minimumSize: const Size(32, 32),
        padding: EdgeInsets.zero,
        foregroundColor: p.text,
        disabledForegroundColor: p.border,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(7), side: BorderSide(color: p.border)),
      ),
    );
  }
}

/// Един месец като решетка. [state] казва за всеки ден как да изглежда.
class _Month extends StatelessWidget {
  final DateTime month;
  final DateTime first, last;
  final DateTime? start, end, hover;
  final ValueChanged<DateTime> onTap;
  final ValueChanged<DateTime?> onHover;
  const _Month({
    required this.month,
    required this.first,
    required this.last,
    required this.start,
    required this.end,
    required this.hover,
    required this.onTap,
    required this.onHover,
  });

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final today = _day(DateTime.now());
    final lead = DateTime(month.year, month.month, 1).weekday - 1;
    final count = DateTime(month.year, month.month + 1, 0).day;
    // Докъде да се оцвети: до края или – докато се избира – до посочения ден.
    DateTime? a = start, b = end;
    if (a != null && b == null && hover != null && !hover!.isBefore(a)) b = hover;
    const cell = 36.0;
    final rows = ((lead + count) / 7).ceil();
    return SizedBox(
      width: cell * 7,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          for (var i = 0; i < 7; i++)
            SizedBox(
              width: cell,
              height: 26,
              child: Center(
                child: Text(_wd[i],
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: i == 6 ? _red(p) : p.textMuted)),
              ),
            ),
        ]),
        for (var r = 0; r < rows; r++)
          Row(children: [
            for (var c = 0; c < 7; c++)
              Builder(builder: (_) {
                final n = r * 7 + c - lead + 1;
                if (n < 1 || n > count) return const SizedBox(width: cell, height: cell);
                final d = DateTime(month.year, month.month, n);
                final enabled = !d.isBefore(first) && !d.isAfter(last);
                final isA = a != null && d == a, isB = b != null && d == b;
                final inside = a != null && b != null && d.isAfter(a) && d.isBefore(b);
                final ends = isA || isB;
                final red = isRedDay(d);
                final band = (inside || (ends && a != null && b != null && a != b));
                final fg = !enabled
                    ? p.textMuted.withValues(alpha: .35)
                    : ends
                        ? p.onPrimary
                        : red
                            ? _red(p)
                            : p.text;
                return MouseRegion(
                  cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
                  onEnter: enabled ? (_) => onHover(d) : null,
                  onExit: enabled ? (_) => onHover(null) : null,
                  child: GestureDetector(
                    onTap: enabled ? () => onTap(d) : null,
                    child: SizedBox(
                      width: cell,
                      height: cell,
                      child: Stack(children: [
                        if (band)
                          Positioned(
                            top: 3,
                            bottom: 3,
                            left: isA ? cell / 2 : 0,
                            right: isB ? cell / 2 : 0,
                            child: ColoredBox(color: p.primary.withValues(alpha: .16)),
                          ),
                        Center(
                          child: Container(
                            width: 32,
                            height: 32,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: ends
                                  ? p.primary
                                  : enabled && hover == d
                                      ? p.text.withValues(alpha: .08)
                                      : null,
                              shape: BoxShape.circle,
                              border: d == today && !ends ? Border.all(color: p.primary, width: 1.2) : null,
                            ),
                            child: Text('$n',
                                style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: ends || d == today ? FontWeight.w700 : FontWeight.w500,
                                    color: fg)),
                          ),
                        ),
                      ]),
                    ),
                  ),
                );
              }),
          ]),
        // Еднаква височина, за да не скачат бутоните при смяна на месеца.
        for (var r = rows; r < 6; r++) const SizedBox(height: cell),
      ]),
    );
  }
}

Widget _monthTitle(DateTime m) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Text('${_months[m.month - 1][0].toUpperCase()}${_months[m.month - 1].substring(1)} ${m.year}',
          textAlign: TextAlign.center, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
    );

// ─────────────────────────── период ───────────────────────────

class _RangeDialog extends StatefulWidget {
  final DateTime first, last;
  final DateTimeRange? initial;
  final String title, saveText;
  final String? notePlaceholder;
  const _RangeDialog(
      {required this.first, required this.last, this.initial, required this.title, required this.saveText, this.notePlaceholder});
  @override
  State<_RangeDialog> createState() => _RangeDialogState();
}

class _RangeDialogState extends State<_RangeDialog> {
  late DateTime _m;
  DateTime? _a, _b, _hover;
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final i = widget.initial;
    if (i != null) {
      _a = _day(i.start);
      _b = _day(i.end);
    }
    final f = _a ?? _day(DateTime.now());
    final s = f.isBefore(widget.first) ? widget.first : f;
    _m = DateTime(s.year, s.month);
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  void _tap(DateTime d) => setState(() {
        if (_a == null || _b != null || d.isBefore(_a!)) {
          _a = d;
          _b = null;
        } else {
          _b = d;
        }
      });

  void _save() {
    if (_a == null) return;
    Navigator.pop(context, (DateTimeRange(start: _a!, end: _b ?? _a!), _note.text.trim()));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final m2 = DateTime(_m.year, _m.month + 1);
    final canBack = DateTime(_m.year, _m.month).isAfter(DateTime(widget.first.year, widget.first.month));
    final canFwd = m2.isBefore(DateTime(widget.last.year, widget.last.month));
    final end = _b ?? _a;
    final summary = _a == null
        ? 'Посочете първия ден'
        : _b == null
            ? 'От ${_dm(_a!)} – посочете последния ден (или „Избери“ за един ден)'
            : '${_dm(_a!)} – ${_dmy(_b!)} · ${_days(_b!.difference(_a!).inDays + 1)}';
    Widget month(DateTime m) => Column(children: [
          _monthTitle(m),
          _Month(
            month: m,
            first: widget.first,
            last: widget.last,
            start: _a,
            end: _b,
            hover: _hover,
            onTap: _tap,
            onHover: (d) => setState(() => _hover = d),
          ),
        ]);
    return _Frame(
      title: widget.title,
      width: 700,
      saveText: widget.saveText,
      onSave: _a == null ? null : _save,
      footerLeft: Text(
          end == null ? 'Щракнете първия, после последния ден' : 'Enter – ${widget.saveText.toLowerCase()} · Esc – затвори',
          style: TextStyle(fontSize: 12, color: p.textMuted)),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _NavBtn(Icons.chevron_left_rounded, 'Предишен месец', canBack ? () => setState(() => _m = DateTime(_m.year, _m.month - 1)) : null),
          Expanded(child: Center(child: month(_m))),
          Expanded(child: Center(child: month(m2))),
          _NavBtn(Icons.chevron_right_rounded, 'Следващ месец', canFwd ? () => setState(() => _m = m2) : null),
        ]),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: _b != null ? p.primary.withValues(alpha: .10) : p.surfaceAlt,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: _b != null ? p.primary.withValues(alpha: .4) : p.border),
          ),
          child: Row(children: [
            Icon(Icons.date_range_rounded, size: 18, color: _b != null ? p.primary : p.textMuted),
            const SizedBox(width: 10),
            Expanded(
              child: Text(summary,
                  style: TextStyle(fontSize: 14, fontWeight: _b != null ? FontWeight.w700 : FontWeight.w500,
                      color: _b != null ? p.text : p.textMuted)),
            ),
            if (_a != null)
              TextButton(
                onPressed: () => setState(() {
                  _a = null;
                  _b = null;
                }),
                child: const Text('Изчисти'),
              ),
          ]),
        ),
        if (widget.notePlaceholder != null) ...[
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLength: 500,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(hintText: widget.notePlaceholder, counterText: ''),
          ),
        ],
      ]),
    );
  }
}

// ─────────────────────────── една дата ───────────────────────────

class _DateDialog extends StatefulWidget {
  final DateTime first, last, initial;
  final String title;
  const _DateDialog({required this.first, required this.last, required this.initial, required this.title});
  @override
  State<_DateDialog> createState() => _DateDialogState();
}

class _DateDialogState extends State<_DateDialog> {
  late DateTime _m, _sel;
  DateTime? _hover;

  @override
  void initState() {
    super.initState();
    _sel = widget.initial;
    _m = DateTime(_sel.year, _sel.month);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final canBack = _m.isAfter(DateTime(widget.first.year, widget.first.month));
    final canFwd = _m.isBefore(DateTime(widget.last.year, widget.last.month));
    final f = feastOn(_sel);
    return _Frame(
      title: widget.title,
      width: 360,
      saveText: 'Избери',
      onSave: () => Navigator.pop(context, _sel),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          _NavBtn(Icons.chevron_left_rounded, 'Предишен месец', canBack ? () => setState(() => _m = DateTime(_m.year, _m.month - 1)) : null),
          Expanded(child: _monthTitle(_m)),
          _NavBtn(Icons.chevron_right_rounded, 'Следващ месец', canFwd ? () => setState(() => _m = DateTime(_m.year, _m.month + 1)) : null),
        ]),
        const SizedBox(height: 6),
        Center(
          child: _Month(
            month: _m,
            first: widget.first,
            last: widget.last,
            start: _sel,
            end: _sel,
            hover: _hover,
            onTap: (d) => setState(() => _sel = d),
            onHover: (d) => setState(() => _hover = d),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          f == null ? _dmy(_sel) : '${_dmy(_sel)} · ${f.name}',
          textAlign: TextAlign.center,
          maxLines: 2,
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: f == null ? p.textMuted : _red(p)),
        ),
      ]),
    );
  }
}

// ─────────────────────────── час ───────────────────────────

class _TimeDialog extends StatefulWidget {
  final TimeOfDay initial;
  final String title;
  const _TimeDialog({required this.initial, required this.title});
  @override
  State<_TimeDialog> createState() => _TimeDialogState();
}

class _TimeDialogState extends State<_TimeDialog> {
  late TimeOfDay _sel = widget.initial;
  late final _field = TextEditingController(text: _fmt(widget.initial));
  String? _err;

  static String _fmt(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  TimeOfDay? _parse(String s) {
    final m = RegExp(r'^\s*(\d{1,2})\s*[:.,\s]?\s*(\d{2})?\s*$').firstMatch(s);
    if (m == null) return null;
    final h = int.parse(m.group(1)!), mi = int.tryParse(m.group(2) ?? '0') ?? 0;
    if (h > 23 || mi > 59) return null;
    return TimeOfDay(hour: h, minute: mi);
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _save() {
    final t = _parse(_field.text);
    if (t == null) {
      setState(() => _err = 'Напишете час като 10:30');
      return;
    }
    Navigator.pop(context, t);
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final slots = [for (var h = 6; h <= 21; h++) for (final m in [0, 30]) TimeOfDay(hour: h, minute: m)];
    return _Frame(
      title: widget.title,
      width: 460,
      saveText: 'Избери',
      onSave: _save,
      footerLeft: Text('Двойно щракване – избира веднага', style: TextStyle(fontSize: 12, color: p.textMuted)),
      body: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _field,
          autofocus: true,
          keyboardType: TextInputType.datetime,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            labelText: 'Точен час',
            hintText: 'например 10:30',
            errorText: _err,
            prefixIcon: const Icon(Icons.schedule_rounded, size: 20),
          ),
          onChanged: (v) => setState(() {
            _err = null;
            final t = _parse(v);
            if (t != null) _sel = t;
          }),
          onSubmitted: (_) => _save(),
        ),
        const SizedBox(height: 14),
        Text('или изберете', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.textMuted)),
        const SizedBox(height: 8),
        GridView.count(
          crossAxisCount: 6,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: 1.9,
          children: [
            for (final t in slots)
              Builder(builder: (_) {
                final on = t == _sel;
                return Material(
                  color: on ? p.primary : p.surfaceAlt,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(7), side: BorderSide(color: on ? p.primary : p.border)),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(7),
                    onTap: () => setState(() {
                      _sel = t;
                      _field.text = _fmt(t);
                      _err = null;
                    }),
                    onDoubleTap: () => Navigator.pop(context, t),
                    child: Center(
                      child: Text(_fmt(t),
                          style: TextStyle(
                              fontSize: 13,
                              fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                              color: on ? p.onPrimary : p.text)),
                    ),
                  ),
                );
              }),
          ],
        ),
      ]),
    );
  }
}
