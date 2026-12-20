import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'cash.dart';

// Банково извлечение за месеца (21.12.2026, по предложение на счетоводител).
// Касиерът преписва от извлечението само общите суми – постъпления, плащания и
// наличност в края. Кайрос вади вече записаното по банката и записва остатъка
// като „Други постъпления“ / „Други плащания“. Сметката тук е същата като на
// сървъра (cash_bank_statement), за да се види преди „Запиши“.

final _monthFmt = DateFormat('LLLL yyyy', 'bg');
final _dayFmt = DateFormat('d.MM.yyyy', 'bg');

/// „ноември 2026“ → „Ноември 2026“.
String bankMonthName(DateTime m) {
  final t = _monthFmt.format(m);
  return t.isEmpty ? t : t[0].toUpperCase() + t.substring(1);
}

/// Бутонът и редовете на извлеченията – най-горе в „Банка“.
class BankStatementSection extends StatelessWidget {
  final String churchId;
  const BankStatementSection({super.key, required this.churchId});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    final list = s.bankStatements(churchId);
    final hasOpening = bankOpeningMonth(s.cashEntries(churchId)) != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.primary, width: 1.5)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => Navigator.push(
              context, MaterialPageRoute(builder: (_) => BankStatementScreen(churchId: churchId))),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: .18), borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.account_balance_rounded, color: p.primary, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Банково извлечение за месеца',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: p.primary)),
                  const SizedBox(height: 2),
                  Text(
                      hasOpening
                          ? 'Въведете общите суми от извлечението'
                          : 'Първо въведете началното салдо по банката',
                      style: TextStyle(fontSize: 13.5, color: p.textMuted)),
                ]),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textMuted),
            ]),
          ),
        ),
      ),
      for (final st in list.take(12))
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Material(
            color: p.surface,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.border)),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => showBankStatement(context, st),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 11, 8, 11),
                child: Row(children: [
                  Icon(st.isActive ? Icons.fact_check_outlined : Icons.undo_rounded,
                      size: 20, color: st.isActive ? Colors.green.shade500 : p.textMuted),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text('Извлечение · ${bankMonthName(st.month)}',
                        style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: st.isActive ? p.text : p.textMuted,
                            decoration: st.isActive ? null : TextDecoration.lineThrough)),
                  ),
                  Text(st.isActive ? 'сверено' : 'сторнирано',
                      style: TextStyle(fontSize: 13, color: st.isActive ? Colors.green.shade500 : p.textMuted)),
                  Icon(Icons.chevron_right_rounded, color: p.textMuted),
                ]),
              ),
            ),
          ),
        ),
    ]);
  }
}

/// Формата: месец, трите суми и сметката преди „Запиши“.
class BankStatementScreen extends StatefulWidget {
  final String churchId;
  const BankStatementScreen({super.key, required this.churchId});

  @override
  State<BankStatementScreen> createState() => _BankStatementScreenState();
}

class _BankStatementScreenState extends State<BankStatementScreen> {
  final _in = TextEditingController();
  final _out = TextEditingController();
  final _end = TextEditingController();
  DateTime? _month;
  bool _busy = false;

  @override
  void dispose() {
    _in.dispose();
    _out.dispose();
    _end.dispose();
    super.dispose();
  }

  /// Завършилите месеци от месеца на началното салдо до миналия (най-новият първи).
  List<DateTime> _months(DateTime opening) {
    final now = DateTime.now();
    final last = DateTime(now.year, now.month - 1);
    final out = <DateTime>[];
    for (var m = last; !m.isBefore(opening); m = DateTime(m.year, m.month - 1)) {
      out.add(m);
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    final all = s.cashEntries(widget.churchId);
    final opening = bankOpeningMonth(all);
    Widget body;
    if (opening == null) {
      body = _note(p, 'Първо въведете началното салдо по банката',
          'Каса → „Нов запис“ → „Начало“ → „Банка“: колко пари има сметката в деня, от който започвате. '
              'После тук се въвежда извлечението за всеки следващ месец.');
    } else {
      final months = _months(opening);
      final open = months.where((m) => s.bankStatementFor(widget.churchId, m) == null).toList();
      if (months.isEmpty) {
        body = _note(p, 'Още няма завършил месец',
            'Извлечението се въвежда след края на месеца. Началното салдо по банката е от '
                '${bankMonthName(opening).toLowerCase()} – първото извлечение е за него, щом месецът свърши.');
      } else if (open.isEmpty) {
        body = _note(p, 'Всички месеци са въведени',
            'Следващото извлечение – след края на текущия месец. Ако някое е грешно, '
                'отворете го в „Банка“ и го сторнирайте.');
      } else {
        _month ??= open.first;
        if (!open.contains(_month)) _month = open.first;
        body = _form(context, s, p, all, opening, months);
      }
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Банково извлечение')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 640), child: body),
        ),
      ),
    );
  }

  Widget _note(Palette p, String title, String text) => ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
        children: [
          SurfaceCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(text, style: TextStyle(fontSize: 15.5, color: p.textMuted, height: 1.4)),
            ]),
          ),
        ],
      );

  Widget _money(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FieldLabel(label),
          TextField(
            controller: c,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
            decoration: const InputDecoration(hintText: '0,00', suffixText: '€'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      );

  Widget _form(BuildContext context, AppState s, Palette p, List<CashEntry> all, DateTime opening,
      List<DateTime> months) {
    final m = _month!;
    final isOp = m.year == opening.year && m.month == opening.month;
    final end = monthEnd(m);
    final pending = bankPendingUntil(all, m);
    final bal = bankBalanceAt(all, end);
    final (recIn, recOut) = bankRecordedInMonth(all, m);
    final pIn = parseAmount(_in.text);
    final pOut = parseAmount(_out.text);
    final pEnd = parseAmount(_end.text);

    // Сметката – същата като на сървъра.
    double? otherIn, otherOut;
    String? problem;
    var ready = false;
    if (pending) {
      problem = 'Има чакащи записи по банката до ${_dayFmt.format(end)} – първо ги решете, иначе сметката излиза грешна.';
    } else if (isOp) {
      if (pEnd != null) {
        final d = ((pEnd - bal) * 100).roundToDouble() / 100;
        otherIn = d > 0 ? d : 0;
        otherOut = d < 0 ? -d : 0;
        ready = true;
      }
    } else if (pIn != null && pOut != null && pEnd != null) {
      otherIn = ((pIn - recIn) * 100).roundToDouble() / 100;
      otherOut = ((pOut - recOut) * 100).roundToDouble() / 100;
      final after = ((bal + otherIn - otherOut) * 100).roundToDouble() / 100;
      if (otherIn < 0) {
        problem = 'Постъпленията (${fmtEur(pIn)}) са по-малко от вече записаните внасяния и банкови приходи '
            '(${fmtEur(recIn)}). Проверете ги.';
      } else if (otherOut < 0) {
        problem = 'Плащанията (${fmtEur(pOut)}) са по-малко от вече записаните тегления и банкови разходи '
            '(${fmtEur(recOut)}). Проверете ги.';
      } else if ((after - pEnd).abs() >= 0.005) {
        problem = 'Не съвпада: по Кайрос наличността на ${_dayFmt.format(end)} ще е ${fmtEur(after)}, '
            'а по извлечението – ${fmtEur(pEnd)}. Проверете внасянията и тегленията за месеца. Нищо не се записва.';
      } else {
        ready = true;
      }
    }

    Widget line(String a, String b, {Color? c, bool bold = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(children: [
            Expanded(child: Text(a, style: TextStyle(fontSize: 15, color: p.textMuted))),
            Text(b, style: TextStyle(fontSize: 15.5, fontWeight: bold ? FontWeight.w800 : FontWeight.w700, color: c)),
          ]),
        );

    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      children: [
        const FieldLabel('Месец'),
        DropdownButtonFormField<DateTime>(
          initialValue: m,
          items: [
            for (final x in months)
              DropdownMenuItem(
                value: x,
                enabled: s.bankStatementFor(widget.churchId, x) == null,
                child: Text(s.bankStatementFor(widget.churchId, x) == null
                    ? bankMonthName(x)
                    : '${bankMonthName(x)} · въведено ✓'),
              ),
          ],
          onChanged: (v) => setState(() {
            _month = v;
            _in.clear();
            _out.clear();
            _end.clear();
          }),
        ),
        const SizedBox(height: 14),
        if (isOp) ...[
          Text(
              'Това е месецът на началното салдо по банката. Въведете само наличността в края на месеца '
              'от извлечението – Кайрос записва разликата. От следващия месец се въвеждат и постъпленията и плащанията.',
              style: TextStyle(fontSize: 14.5, color: p.textMuted, height: 1.4)),
          const SizedBox(height: 12),
          _money(_end, 'Наличност в края на месеца (по извлечението)'),
        ] else ...[
          Text('Преписвате само общите суми от извлечението, не всеки превод поотделно.',
              style: TextStyle(fontSize: 14.5, color: p.textMuted, height: 1.4)),
          const SizedBox(height: 12),
          _money(_in, 'Общо постъпления по извлечението'),
          _money(_out, 'Общо плащания по извлечението (и таксите)'),
          _money(_end, 'Наличност в края на месеца (по извлечението)'),
        ],
        if (problem != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Palette.yellow.withValues(alpha: .14),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: Palette.yellow.withValues(alpha: .6)),
            ),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.warning_amber_rounded, color: Palette.yellow),
              const SizedBox(width: 10),
              Expanded(child: Text(problem, style: const TextStyle(fontSize: 15, height: 1.35))),
            ]),
          )
        else if (otherIn != null && otherOut != null)
          SurfaceCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (!isOp) ...[
                line('Вече записано: внесено и банкови приходи', fmtEur(recIn)),
                line('→ Други постъпления', '+${fmtEur(otherIn)}', c: Colors.green.shade500, bold: true),
                line('Вече записано: изтеглено и банкови разходи', fmtEur(recOut)),
                line('→ Други плащания (и таксите)', '−${fmtEur(otherOut)}', c: Palette.yellow, bold: true),
              ] else ...[
                line('По Кайрос на ${_dayFmt.format(end)}', fmtEur(bal)),
                if (otherIn > 0)
                  line('→ Други постъпления', '+${fmtEur(otherIn)}', c: Colors.green.shade500, bold: true),
                if (otherOut > 0)
                  line('→ Други плащания', '−${fmtEur(otherOut)}', c: Palette.yellow, bold: true),
                if (otherIn == 0 && otherOut == 0) line('Разлика', 'няма – нищо не се записва'),
              ],
              const Divider(height: 18),
              line('Наличност в Кайрос на ${_dayFmt.format(end)}', '${fmtEur(pEnd!)} ✓',
                  c: Colors.green.shade500, bold: true),
              const SizedBox(height: 6),
              Text('Записите влизат в „Приходна“ и „Разходна“ (по банката) с дата ${_dayFmt.format(end)}.',
                  style: TextStyle(fontSize: 13, color: p.textMuted)),
            ]),
          ),
        const SizedBox(height: 18),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
          onPressed: !ready || _busy
              ? null
              : () async {
                  setState(() => _busy = true);
                  try {
                    await s.addBankStatement(widget.churchId, m, isOp ? null : pIn, isOp ? null : pOut, pEnd!);
                    if (!context.mounted) return;
                    Navigator.pop(context);
                    showMessage(context, 'Извлечението за ${bankMonthName(m).toLowerCase()} е записано.');
                  } on AppError catch (e) {
                    if (mounted) setState(() => _busy = false);
                    if (context.mounted) showMessage(context, e.message);
                  }
                },
          child: Text(_busy ? 'Записва се…' : 'Запиши', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

/// Подробности за извлечението и „Сторнирай извлечението“.
Future<void> showBankStatement(BuildContext context, CashBankStatement st) async {
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final s = AppScope.of(ctx);
      final p = Palette.of(ctx);
      CashEntry? byId(String? id) => id == null ? null : s.cashEntries(st.churchId).where((e) => e.id == id).firstOrNull;
      final ei = byId(st.inEntry), eo = byId(st.outEntry);
      Widget row(String a, String b) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 150, child: Text(a, style: TextStyle(fontSize: 15, color: p.textMuted))),
              Expanded(child: Text(b, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600))),
            ]),
          );
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Извлечение · ${bankMonthName(st.month)}',
                style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            if (st.openingMonth)
              row('Вид', 'Месецът на началното салдо – само наличността в края')
            else ...[
              row('Постъпления', fmtEur(st.totalIn ?? 0)),
              row('Плащания', fmtEur(st.totalOut ?? 0)),
            ],
            row('Наличност в края', fmtEur(st.endBalance)),
            row('Други постъпления', ei == null ? '—' : '+${fmtEur(ei.amount)} · П-${ei.number ?? '…'}'),
            row('Други плащания', eo == null ? '—' : '−${fmtEur(eo.amount)} · Р-${eo.number ?? '…'}'),
            row('Въведе', '${s.priestName(st.createdBy ?? '')} · ${_dayFmt.format(st.createdAt)}'),
            if (!st.isActive)
              row('Сторно', '${_dayFmt.format(st.reversedAt!)} · ${st.reverseReason}'),
            if (st.isActive && s.canSeeCash(st.churchId)) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.undo_rounded),
                label: const Text('Сторнирай извлечението'),
                onPressed: () async {
                  final reason = await askCashReason(ctx, 'Причина за сторното', 'например грешна сума');
                  if (reason == null || !ctx.mounted) return;
                  try {
                    await s.reverseBankStatement(st, reason);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      showMessage(context, 'Извлечението е сторнирано. Месецът може да се въведе наново.');
                    }
                  } on AppError catch (err) {
                    if (ctx.mounted) showMessage(ctx, err.message);
                  }
                },
              ),
              const SizedBox(height: 6),
              Text('И двата му записа се сторнират наведнъж. Нищо не се изтрива – следата остава.',
                  style: TextStyle(fontSize: 13.5, color: p.textMuted)),
            ],
          ]),
        ),
      );
    },
  );
}
