import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../data/app_state.dart';
import '../data/models.dart';
import '../theme.dart';
import '../widgets/cash_lock.dart';
import '../widgets/desk_pickers.dart';
import '../widgets/common.dart';
import '../widgets/desk_chrome.dart';
import 'cash_bank.dart';
import 'cash_more.dart';
import 'cash_guide.dart';
import '../widgets/church_banner.dart';
import '../widgets/layout.dart';
import '../widgets/desk_ui.dart';

final _eur = NumberFormat.currency(locale: 'bg', symbol: '€', decimalDigits: 2);
final _day = DateFormat('d MMMM y', 'bg');
final _dayShort = DateFormat('d MMM', 'bg');
final _stamp = DateFormat('d MMMM, HH:mm', 'bg');

String fmtEur(double v) => _eur.format(v);

const _green = Color(0xFF2E7D4F);
const _red = Color(0xFFB23A3A);
const _negativeBg = Color(0xFF8E2323);

/// Цвят на книгата: приходна – зелено, разходна – червено, банка – синьо, чакащи – жълто.
Color bookColor(BuildContext context, CashBook? b) => switch (b) {
      CashBook.income || CashBook.opening => _green,
      CashBook.expense => _red,
      CashBook.transfer => Palette.of(context).primary,
      null => Palette.yellow,
    };

/// Каса: Приходна и Разходна книга (и банка, ако е включена).
/// Председателят и касиерът виждат всичко; свещеникът – само своите приходи.
class CashScreen extends StatefulWidget {
  const CashScreen({super.key});

  @override
  State<CashScreen> createState() => _CashScreenState();
}

class _CashScreenState extends State<CashScreen> {
  CashBook? _tab = CashBook.income; // null = чакащи
  bool _ret = false; // раздел „Върнати“
  CashFilter _filter = const CashFilter();

  @override
  Widget build(BuildContext context) => CashLock(title: 'Каса', child: Builder(builder: _build));

  Widget _build(BuildContext context) {
    final s = AppScope.of(context);
    final church = s.currentChurchId!;
    final holder = s.canSeeCash(church);
    if (s.currentChurch?.cashEnabled == false) {
      return Scaffold(
        appBar: AppBar(title: const Text('Каса')),
        body: const Padding(
          padding: EdgeInsets.all(24),
          child: Text('Касата е изключена за този храм.', style: TextStyle(fontSize: 18)),
        ),
      );
    }
    void newEntry() => Navigator.push(
        context,
        MaterialPageRoute(
            builder: (_) => CashEntryForm(
                holder: holder,
                startWith: holder && (_tab == CashBook.expense || _tab == CashBook.transfer)
                    ? _tab!
                    : CashBook.income)));
    // Клавиш N – нов запис (на компютъра).
    // Компютър: страница без лента и плаващ бутон – действията са в заглавието.
    if (desktopShell.value) {
      return CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.keyN): newEntry},
        child: Focus(
          autofocus: true,
          child: Scaffold(
            body: holder ? _deskHolder(context, s, church, newEntry) : _deskPriest(context, s, church, newEntry),
          ),
        ),
      );
    }
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.keyN): newEntry},
      child: Focus(
        autofocus: true,
        child: Scaffold(
      appBar: AppBar(
        title: const Text('Каса'),
        actions: [
          if (holder)
            IconButton(
              tooltip: 'Ръководство за касата',
              icon: const Icon(Icons.help_outline_rounded),
              onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CashGuideScreen())),
            ),
          if (s.isManagerOf(church))
            IconButton(
              tooltip: 'Настройки на касата',
              icon: const Icon(Icons.tune_rounded),
              onPressed: () => _settings(context),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: newEntry,
        tooltip: 'Нов запис (N)',
        icon: const Icon(Icons.add_rounded),
        label: Text(holder ? 'Нов запис' : 'Предай приход'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: s.refresh,
          child: holder ? _holderView(context, s, church) : _priestView(context, s, church),
        ),
      ),
    ),
      ),
    );
  }

  // ---------------------------------------------------------------- касиер / председател
  Widget _holderView(BuildContext context, AppState s, String church) {
    final p = Palette.of(context);
    final st = s.cashSettings(church);
    final all = s.cashEntries(church);
    final (cash, bank) = cashBalance(all);
    final toDecide = s.cashToDecide(church);
    final waiting = all.where((e) => e.isPending && !s.canDecideCash(e)).toList();
    final returned = all.where((e) => e.isReturned).toList();
    final tabs = [CashBook.income, CashBook.expense, if (st.hasBank) CashBook.transfer, null];
    if (!tabs.contains(_tab)) _tab = CashBook.income;
    final shown = (_ret
            ? [...returned]
            : _tab == null
            ? [...waiting]
            // Върнатите остават в историята на книгата – зачеркнати, без да се броят.
            : all.where((e) => (e.isApproved || e.isReturned) && e.book == _tab).toList())
        .where(_filter.matches)
        .toList();
    final pendingCount = all.where((e) => e.isPending).length;
    final monthIn = _sumMonth(all, CashBook.income);
    final monthOut = _sumMonth(all, CashBook.expense);

    // Компютър: всичко на един екран – без банера, по-нисък баланс,
    // книгите като раздели над таблицата.
    return LayoutBuilder(builder: (context, box) {
    final wide = box.maxWidth >= 860;
    Widget bookTabs() => Wrap(spacing: 8, runSpacing: 8, children: [
          for (final t in tabs)
            ChoiceChip(
              selected: !_ret && _tab == t,
              showCheckmark: false,
              label: Text(
                  '${t == null ? 'Чакащи' : t == CashBook.income ? 'Приходна' : t == CashBook.expense ? 'Разходна' : 'Банка'}'
                  ' · ${t == null ? waiting.length : all.where((e) => e.isApproved && e.book == t).length}',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              onSelected: (_) => setState(() {
                _tab = t;
                _ret = false;
              }),
            ),
          ChoiceChip(
            selected: _ret,
            showCheckmark: false,
            label: Text('Върнати · ${returned.length}', style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            onSelected: (_) => setState(() => _ret = true),
          ),
        ]);
    return SplitList(
            padding: EdgeInsets.fromLTRB(20, 8, 20, wide ? 90 : 100),
      children: [
        if (!wide) ...[
          const ChurchBanner(title: 'Каса на храма'),
          const SizedBox(height: 12),
        ],
        // Баланс
        Container(
          padding: EdgeInsets.all(wide ? 16 : 20),
          decoration: BoxDecoration(
            color: cash < 0 || cash + bank < 0 ? _negativeBg : p.heroBg,
            borderRadius: BorderRadius.circular(20),
            border: pendingCount > 0 ? Border.all(color: Palette.yellow, width: 4) : null,
            boxShadow: pendingCount > 0
                ? [BoxShadow(color: Palette.yellow.withValues(alpha: .45), blurRadius: 18, spreadRadius: 1)]
                : null,
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (pendingCount > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => setState(() {
                    _tab = null;
                    _ret = false;
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: Palette.yellow, borderRadius: BorderRadius.circular(12)),
                    child: Text('$pendingCount ${pendingCount == 1 ? 'запис чака' : 'записа чакат'} одобрение',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: Palette.onYellow)),
                  ),
                ),
              ),
            // Едро – парите в брой в храма; банката и общото – отдолу.
            Text(cash < 0 ? 'Касата е на минус' : 'В брой в храма',
                style: TextStyle(
                    fontSize: 16,
                    color: cash < 0 ? Colors.white : p.heroMuted,
                    fontWeight: cash < 0 ? FontWeight.w700 : FontWeight.w400)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(fmtEur(cash),
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: wide ? 32 : 38,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
            if (st.hasBank) ...[
              const SizedBox(height: 6),
              Text('Банка ${fmtEur(bank)}  ·  Общо ${fmtEur(cash + bank)}',
                  style: TextStyle(fontSize: 16, color: Colors.white, fontWeight: FontWeight.w600)),
            ],
            SizedBox(height: wide ? 8 : 14),
            Row(children: [
              Expanded(child: _heroStat(p, 'Приходи този месец', monthIn, Colors.greenAccent.shade100)),
              const SizedBox(width: 12),
              Expanded(child: _heroStat(p, 'Разходи този месец', monthOut, Palette.yellow)),
            ]),
          ]),
        ),
        // Въведеното начално салдо – ред, който се натиска (оттам е „Сторно“, ако е сгрешено).
        for (final acc in const ['cash', 'bank'])
          if (s.openingFor(church, acc) case final o? when o.isApproved)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Material(
                color: p.surface,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12), side: BorderSide(color: p.border)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => showCashEntry(context, o),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
                    child: Row(children: [
                      Icon(Icons.flag_outlined, size: 20, color: p.textMuted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text('Начално салдо · ${acc == 'bank' ? 'банка' : 'брой'}',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                      ),
                      Text(fmtEur(o.amount), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      Icon(Icons.chevron_right_rounded, color: p.textMuted),
                    ]),
                  ),
                ),
              ),
            ),
        // Началното салдо – бутон, докато не е въведено.
        if (s.openingAccountsLeft(church).isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(50))),
              onPressed: () => Navigator.push(context,
                  MaterialPageRoute(builder: (_) => const CashEntryForm(holder: true, startWith: CashBook.opening))),
              icon: const Icon(Icons.flag_outlined),
              label: const Text('Въведи началното салдо'),
            ),
          ),
        if (st.approvalsOff && wide)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Icon(Icons.science_outlined, size: 18, color: Colors.orange.shade700),
              const SizedBox(width: 6),
              Expanded(
                child: Text('Второто одобрение е изключено (проба) – всичко влиза веднага.',
                    style: TextStyle(fontSize: 14, color: Colors.orange.shade700, fontWeight: FontWeight.w700)),
              ),
            ]),
          ),
        if (st.approvalsOff && !wide)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.orange.withValues(alpha: .15),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.orange.shade700, width: 2),
              ),
              child: const Row(children: [
                Icon(Icons.science_outlined),
                SizedBox(width: 10),
                Expanded(
                  child: Text('Второто одобрение е изключено (проба). Всичко влиза веднага.',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                ),
              ]),
            ),
          ),
        SizedBox(height: wide ? 6 : 10),
        Text(
            s.cashierOf(church) == null
                ? 'Няма назначен касиер: председателят води касата сам и разходите влизат направо.'
                : 'Разход до ${fmtEur(st.limitEur)} на ден влиза направо; над това чака другия от двамата.',
            style: TextStyle(fontSize: 14, color: p.textMuted)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(50))),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const CashReportScreen())),
              icon: const Icon(Icons.bar_chart_rounded),
              label: const Text('Справки'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(50))),
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => const CashMonthsScreen())),
              icon: Badge(
                isLabelVisible: s.closesToApprove(church).isNotEmpty,
                child: const Icon(Icons.lock_clock_outlined),
              ),
              label: const Text('Месеци'),
            ),
          ),
        ]),
        for (final per in s.closesToApprove(church))
          Padding(padding: const EdgeInsets.only(top: 12), child: CloseMonthCard(period: per)),
        if (toDecide.isNotEmpty) ...[
          const SizedBox(height: 16),
          const Text('Чакат вашето решение', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final e in toDecide)
            Padding(padding: const EdgeInsets.only(bottom: 12), child: CashReviewCard(entry: e)),
        ],
        if (!wide) const SizedBox(height: 14),
        if (!wide) LayoutBuilder(builder: (context, c) {
          final n = tabs.length + 1;
          final perRow = n <= 3 ? n : 2;
          final w = (c.maxWidth - (perRow - 1) * 10) / perRow;
          return Wrap(spacing: 10, runSpacing: 10, children: [
            for (final t in tabs)
              SizedBox(
                width: w,
                child: _BookTile(
                  book: t,
                  selected: !_ret && _tab == t,
                  count: t == null
                      ? waiting.length
                      : all.where((e) => e.isApproved && e.book == t).length,
                  onTap: () => setState(() {
                    _tab = t;
                    _ret = false;
                  }),
                ),
              ),
            SizedBox(
              width: w,
              child: _BookTile(
                book: null,
                returned: true,
                selected: _ret,
                count: returned.length,
                onTap: () => setState(() => _ret = true),
              ),
            ),
          ]);
        }),
        const SplitHere(),
        if (wide) ...[
          const SizedBox(height: 8),
          bookTabs(),
          const SizedBox(height: 8),
        ] else
          const SizedBox(height: 16),
        Row(children: [
          Expanded(
            child: Container(
              padding: const EdgeInsets.only(left: 12),
              decoration:
                  BoxDecoration(border: Border(left: BorderSide(color: _ret ? _returnedColor : bookColor(context, _tab), width: 5))),
              child: Text(_ret ? 'Върнати' : _tab == null ? 'Чакат одобрение' : _tab!.bookName,
                  style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            ),
          ),
          TextButton.icon(
            onPressed: () async {
              final f = await showCashFilter(context, _filter, church);
              if (f != null) setState(() => _filter = f);
            },
            icon: Icon(_filter.isActive ? Icons.filter_alt_rounded : Icons.filter_alt_outlined),
            label: Text(_filter.isActive ? 'Филтър (${_filter.count})' : 'Филтър'),
          ),
        ]),
        if (_filter.isActive)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(spacing: 8, runSpacing: 6, children: [
              for (final c in _filter.describe(s))
                Chip(label: Text(c), visualDensity: VisualDensity.compact),
              ActionChip(
                avatar: const Icon(Icons.close_rounded, size: 18),
                label: const Text('Изчисти'),
                onPressed: () => setState(() => _filter = const CashFilter()),
              ),
              Chip(
                  label: Text('Общо: ${fmtEur(shown.where((e) => !e.isReturned).fold(0.0, (a, e) => a + e.amount))}'),
                  visualDensity: VisualDensity.compact),
            ]),
          ),
        const SizedBox(height: 10),
        // „Банка“: банковото извлечение за месеца – бутон и въведените извлечения.
        if (_tab == CashBook.transfer && !_ret && st.hasBank) ...[
          BankStatementSection(churchId: church),
          const SizedBox(height: 14),
        ],
        if (shown.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 20),
            child: Text(
                _filter.isActive
                    ? 'Няма записи по този филтър.'
                    : _ret
                        ? 'Няма върнати записи.'
                        : _tab == null
                        ? 'Няма записи, които чакат одобрение.'
                        : 'Още няма записи в тази книга.',
                style: TextStyle(fontSize: 16, color: p.textMuted)),
          ),
        if (shown.isNotEmpty) CashList(entries: shown),
        if (_ret && returned.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Върнатите не влизат в книгите и не се броят. Пазят се, защото записите не се трият.',
                style: TextStyle(fontSize: 14, color: p.textMuted)),
          ),
      ],
    );
    });
  }

  // ---------------------------------------------------------------- компютър
  Widget _deskHolder(BuildContext context, AppState s, String church, VoidCallback newEntry) {
    final p = Palette.of(context);
    final st = s.cashSettings(church);
    final all = s.cashEntries(church);
    final (cash, bank) = cashBalance(all);
    final toDecide = s.cashToDecide(church);
    final waiting = all.where((e) => e.isPending && !s.canDecideCash(e)).toList();
    final returned = all.where((e) => e.isReturned).toList();
    final tabs = [CashBook.income, CashBook.expense, if (st.hasBank) CashBook.transfer, null];
    if (!tabs.contains(_tab)) _tab = CashBook.income;
    final shown = (_ret
            ? [...returned]
            : _tab == null
                ? [...waiting]
                : all.where((e) => (e.isApproved || e.isReturned) && e.book == _tab).toList())
        .where(_filter.matches)
        .toList();
    final pending = all.where((e) => e.isPending).toList();
    final now = DateTime.now();
    final inMonth = all.where((e) => e.isApproved && e.date.year == now.year && e.date.month == now.month);
    final monthIn = _sumMonth(all, CashBook.income);
    final monthOut = _sumMonth(all, CashBook.expense);
    final byCat = <String, double>{};
    for (final e in inMonth.where((e) => e.book == CashBook.income && !e.isReversal)) {
      byCat[e.categoryLabel] = (byCat[e.categoryLabel] ?? 0) + e.amount;
    }
    final cats = byCat.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    const mon = ['януари', 'февруари', 'март', 'април', 'май', 'юни', 'юли', 'август', 'септември', 'октомври', 'ноември', 'декември'];
    final monthName = mon[now.month - 1];
    final tabKey = _ret ? 'ret' : _tab?.name ?? 'wait';
    void pick(String k) => setState(() {
          _ret = k == 'ret';
          _tab = switch (k) { 'income' => CashBook.income, 'expense' => CashBook.expense, 'transfer' => CashBook.transfer, _ => null };
        });
    final total = shown.where((e) => !e.isReturned && e.reversedBy == null).fold(0.0, (a, e) => a + e.amount);
    return DeskPage(
      title: 'Каса',
      subtitle: [s.currentChurch?.name ?? '', '$monthName ${now.year}', if (st.approvalsOff) 'второто одобрение е изключено (проба)']
          .where((x) => x.isNotEmpty)
          .join(' · '),
      actions: [
        DeskButton('Справки', icon: Icons.bar_chart_rounded,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CashReportScreen()))),
        DeskButton(s.closesToApprove(church).isNotEmpty ? 'Месеци · ${s.closesToApprove(church).length}' : 'Месеци',
            icon: Icons.lock_clock_outlined,
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CashMonthsScreen()))),
        DeskIconButton(Icons.help_outline_rounded, 'Ръководство за касата',
            () => Navigator.push(context, MaterialPageRoute(builder: (_) => const CashGuideScreen()))),
        if (s.isManagerOf(church)) DeskIconButton(Icons.tune_rounded, 'Настройки на касата', () => _settings(context)),
        DeskButton('Нов запис', icon: Icons.add_rounded, primary: true, tooltip: 'Клавиш N', onTap: newEntry),
      ],
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DeskKpiRow([
          DeskKpi(
              label: cash < 0 ? 'Касата е на минус' : 'В брой в храма',
              value: fmtEur(cash),
              color: cash < 0 ? Theme.of(context).colorScheme.error : null,
              sub: st.hasBank ? 'банка ${fmtEur(bank)} · общо ${fmtEur(cash + bank)}' : null),
          DeskKpi(
              label: 'Приходи · $monthName',
              value: '+${fmtEur(monthIn)}',
              color: Colors.green.shade400,
              sub: '${inMonth.where((e) => e.book == CashBook.income).length} записа'),
          DeskKpi(
              label: 'Разходи · $monthName',
              value: '−${fmtEur(monthOut)}',
              color: Palette.yellow,
              sub: '${inMonth.where((e) => e.book == CashBook.expense).length} записа'),
          DeskKpi(
              label: 'Чака одобрение',
              value: '${pending.length}',
              color: pending.isEmpty ? null : Palette.yellow,
              sub: pending.isEmpty ? 'няма' : '${pending.first.ref.isEmpty ? '' : '${pending.first.ref} · '}${fmtEur(pending.first.amount)}',
              onTap: pending.isEmpty ? null : () => pick('wait')),
        ]),
        const SizedBox(height: 14),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                    color: p.surface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.border)),
                clipBehavior: Clip.antiAlias,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  DeskTabs<String>(
                    value: tabKey,
                    tabs: [
                      ('income', 'Приходна', all.where((e) => e.isApproved && e.book == CashBook.income).length),
                      ('expense', 'Разходна', all.where((e) => e.isApproved && e.book == CashBook.expense).length),
                      if (st.hasBank) ('transfer', 'Банка', all.where((e) => e.isApproved && e.book == CashBook.transfer).length),
                      ('wait', 'Чакащи', waiting.length),
                      ('ret', 'Върнати', returned.length),
                    ],
                    onChanged: pick,
                    colors: {
                      'income': bookColor(context, CashBook.income),
                      'expense': bookColor(context, CashBook.expense),
                      'transfer': bookColor(context, CashBook.transfer),
                      'wait': Palette.yellow,
                      'ret': _returnedColor,
                    },
                    icons: const {
                      'income': Icons.south_west_rounded,
                      'expense': Icons.north_east_rounded,
                      'transfer': Icons.account_balance_outlined,
                      'wait': Icons.hourglass_top_rounded,
                      'ret': Icons.undo_rounded,
                    },
                    trailing: [
                      if (_filter.isActive)
                        TextButton(
                            onPressed: () => setState(() => _filter = const CashFilter()), child: const Text('Изчисти')),
                      TextButton.icon(
                        onPressed: () async {
                          final f = await showCashFilter(context, _filter, church);
                          if (f != null) setState(() => _filter = f);
                        },
                        icon: Icon(_filter.isActive ? Icons.filter_alt_rounded : Icons.filter_alt_outlined, size: 18),
                        label: Text(_filter.isActive ? 'Филтър · ${_filter.count}' : 'Филтър'),
                      ),
                    ],
                  ),
                  // Лента в цвета на книгата – да е ясно в коя книга гледате.
                  Builder(builder: (context) {
                    final c = _ret ? _returnedColor : _tab == null ? Palette.yellow : bookColor(context, _tab);
                    final (icon, name) = _ret
                        ? (Icons.undo_rounded, 'Върнати записи')
                        : switch (_tab) {
                            CashBook.income => (Icons.south_west_rounded, 'Приходна книга'),
                            CashBook.expense => (Icons.north_east_rounded, 'Разходна книга'),
                            CashBook.transfer => (Icons.account_balance_outlined, 'Банка – внасяне и теглене'),
                            _ => (Icons.hourglass_top_rounded, 'Чакат одобрение'),
                          };
                    return Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      decoration: BoxDecoration(
                        color: c.withValues(alpha: p.dark ? .10 : .07),
                        border: Border(left: BorderSide(color: c, width: 4), bottom: BorderSide(color: p.border)),
                      ),
                      child: Row(children: [
                        Icon(icon, size: 18, color: c),
                        const SizedBox(width: 8),
                        Text(name, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: c)),
                        const Spacer(),
                        if (_tab == CashBook.income && !_ret)
                          Text('тук влизат само приходи', style: TextStyle(fontSize: 12, color: p.textMuted)),
                        if (_tab == CashBook.expense && !_ret)
                          Text('тук влизат само разходи', style: TextStyle(fontSize: 12, color: p.textMuted)),
                      ]),
                    );
                  }),
                  if (_filter.isActive)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
                      child: Wrap(spacing: 6, runSpacing: 6, children: [
                        for (final c in _filter.describe(s)) DeskPill(c, p.primary),
                      ]),
                    ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.all(12),
                      children: [
                        if (_tab == CashBook.transfer && !_ret && st.hasBank) ...[
                          BankStatementSection(churchId: church),
                          const SizedBox(height: 12),
                        ],
                        if (shown.isEmpty)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 40),
                            child: Center(
                              child: Text(
                                  _filter.isActive
                                      ? 'Няма записи по този филтър.'
                                      : _ret
                                          ? 'Няма върнати записи.'
                                          : _tab == null
                                              ? 'Няма записи, които чакат одобрение.'
                                              : 'Още няма записи в тази книга.',
                                  style: TextStyle(fontSize: 14, color: p.textMuted)),
                            ),
                          )
                        else
                          CashList(entries: shown),
                        if (_ret && returned.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text('Върнатите не влизат в книгите и не се броят. Пазят се, защото записите не се трият.',
                                style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                          ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    decoration: BoxDecoration(border: Border(top: BorderSide(color: p.border))),
                    child: Row(children: [
                      Text('${shown.length} ${shown.length == 1 ? 'запис' : 'записа'}',
                          style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                      const Spacer(),
                      Text('Общо: ', style: TextStyle(fontSize: 12.5, color: p.textMuted)),
                      Text(fmtEur(total),
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()])),
                    ]),
                  ),
                ]),
              ),
            ),
            const SizedBox(width: 16),
            SizedBox(
              width: 320,
              child: ListView(children: [
                if (s.openingAccountsLeft(church).isNotEmpty) ...[
                  DeskPanel(
                    title: 'Начало на касата',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('Въведете началното салдо – колко пари има в касата днес.',
                          style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.4)),
                      const SizedBox(height: 10),
                      DeskButton('Въведи началното салдо', icon: Icons.flag_outlined,
                          onTap: () => Navigator.push(context,
                              MaterialPageRoute(builder: (_) => const CashEntryForm(holder: true, startWith: CashBook.opening)))),
                    ]),
                  ),
                  const SizedBox(height: 12),
                ],
                for (final per in s.closesToApprove(church)) ...[CloseMonthCard(period: per), const SizedBox(height: 12)],
                if (toDecide.isNotEmpty) ...[
                  DeskPanel(
                    title: 'Чака вашето решение',
                    trailing: DeskPill('${toDecide.length}', Palette.yellow),
                    padding: const EdgeInsets.all(10),
                    child: Column(children: [
                      for (final e in toDecide)
                        Padding(padding: const EdgeInsets.only(bottom: 8), child: CashReviewCard(entry: e)),
                    ]),
                  ),
                  const SizedBox(height: 12),
                ],
                DeskPanel(
                  title: 'Приходи по видове · $monthName',
                  child: cats.isEmpty
                      ? Text('Още няма приходи този месец.', style: TextStyle(fontSize: 13, color: p.textMuted))
                      : Column(children: [
                          for (final c in cats.take(7))
                            DeskBar(c.key, c.value / cats.first.value, fmtEur(c.value), color: Colors.green.shade400),
                        ]),
                ),
                const SizedBox(height: 12),
                for (final acc in const ['cash', 'bank'])
                  if (s.openingFor(church, acc) case final o? when o.isApproved)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DeskPanel(
                        padding: EdgeInsets.zero,
                        child: ListTile(
                          dense: true,
                          leading: Icon(Icons.flag_outlined, size: 20, color: p.textMuted),
                          title: Text('Начално салдо · ${acc == 'bank' ? 'банка' : 'брой'}', style: const TextStyle(fontSize: 13.5)),
                          trailing: Text(fmtEur(o.amount), style: const TextStyle(fontWeight: FontWeight.w700)),
                          onTap: () => showCashEntry(context, o),
                        ),
                      ),
                    ),
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                      s.cashierOf(church) == null
                          ? 'Няма назначен касиер: председателят води касата сам и разходите влизат направо.'
                          : 'Разход до ${fmtEur(st.limitEur)} на ден влиза направо; над това чака другия от двамата.',
                      style: TextStyle(fontSize: 12, color: p.textMuted, height: 1.4)),
                ),
              ]),
            ),
          ]),
        ),
      ]),
    );
  }

  Widget _deskPriest(BuildContext context, AppState s, String church, VoidCallback newEntry) {
    final p = Palette.of(context);
    final mine = s.myCashEntries(church);
    return DeskPage(
      title: 'Каса',
      subtitle: '${s.currentChurch?.name ?? ''} · моите предадени приходи',
      actions: [DeskButton('Предай приход', icon: Icons.add_rounded, primary: true, tooltip: 'Клавиш N', onTap: newEntry)],
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: mine.isEmpty
              ? DeskPanel(child: Text('Още няма предадени приходи.', style: TextStyle(fontSize: 14, color: p.textMuted)))
              : SingleChildScrollView(child: CashList(entries: mine)),
        ),
        const SizedBox(width: 16),
        SizedBox(
          width: 320,
          child: DeskPanel(
            title: 'Как работи',
            child: Text(
                'Касата на храма водят председателят и касиерът. Тук предавате приход (кръщене, венчавка, свещи…) – '
                'той влиза в Приходната книга, щом касиерът го приеме.',
                style: TextStyle(fontSize: 13, color: p.textMuted, height: 1.5)),
          ),
        ),
      ]),
    );
  }

  Widget _heroStat(Palette p, String label, double v, Color c) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 14, color: p.heroMuted)),
          Text(fmtEur(v), style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: c)),
        ],
      );

  double _sumMonth(List<CashEntry> all, CashBook b) {
    final now = DateTime.now();
    return all
        .where((e) => e.isApproved && e.book == b && e.date.year == now.year && e.date.month == now.month)
        .fold(0.0, (a, e) => a + e.amount);
  }

  // ---------------------------------------------------------------- свещеник
  Widget _priestView(BuildContext context, AppState s, String church) {
    final p = Palette.of(context);
    final mine = s.myCashEntries(church);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
      children: [
        const ChurchBanner(title: 'Каса на храма'),
        const SizedBox(height: 12),
        SurfaceCard(
          child: Text(
              'Касата на храма водят председателят и касиерът. Тук предавате приход '
              '(кръщене, венчавка, свещи…) – той влиза в Приходната книга, щом касиерът го приеме.',
              style: TextStyle(fontSize: 16, color: p.textMuted, height: 1.4)),
        ),
        const SizedBox(height: 16),
        const Text('Моите предадени приходи', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        if (mine.isEmpty)
          Text('Още няма предадени приходи.', style: TextStyle(fontSize: 16, color: p.textMuted)),
        for (final e in mine) CashRow(entry: e),
      ],
    );
  }

  Future<void> _settings(BuildContext context) async {
    final s = AppScope.read(context);
    final church = s.currentChurchId!;
    final st = s.cashSettings(church);
    var bank = st.hasBank;
    var off = st.approvalsOff;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          scrollable: true,
          title: const Text('Настройки на касата'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Разход до 100 € на ден влиза без одобрение. Лимитът е еднакъв за всички храмове и не се променя.',
                style: TextStyle(fontSize: 14, color: Palette.of(ctx).textMuted)),
            const SizedBox(height: 8),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: bank,
              onChanged: (v) => set(() => bank = v),
              title: const Text('Храмът има банкова сметка'),
              subtitle: const Text('Брой и банка се водят отделно; внасяне и теглене минават през двамата.'),
            ),
            const Divider(),
            if (s.currentChurch?.approvalsToggleAllowed != true)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Row(children: [
                  const Icon(Icons.lock_outline_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text('Второто одобрение е задължително (решение на създателя).',
                        style: TextStyle(fontSize: 14, color: Palette.of(ctx).textMuted)),
                  ),
                ]),
              )
            else
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: off,
              onChanged: (v) => set(() => off = v),
              title: const Text('Изключи второто одобрение (проба)'),
              subtitle: const Text(
                  'Всички приходи и разходи, банка, сторно и приключване влизат веднага, без одобрение от другия. '
                  'Записите са отбелязани „одобрението е изключено“.'),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отказ')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Запази')),
          ],
        ),
      ),
    );
    if (ok != true || !context.mounted) return;
    try {
      await s.saveCashSettings(church, 100, bank, approvalsOff: off);
      if (context.mounted) showMessage(context, 'Настройките на касата са запазени.');
    } on AppError catch (e) {
      if (context.mounted) showMessage(context, e.message);
    }
  }
}

const _returnedColor = Color(0xFFB35C1E);

class _BookTile extends StatelessWidget {
  final CashBook? book;
  final bool returned; // раздел „Върнати“
  final bool selected;
  final int count;
  final VoidCallback onTap;
  const _BookTile(
      {required this.book, this.returned = false, required this.selected, required this.count, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final c = returned ? _returnedColor : bookColor(context, book);
    final onC = book == null && !returned ? Palette.onYellow : Colors.white;
    final (icon, label) = returned ? (Icons.undo_rounded, 'Върнати') : switch (book) {
      CashBook.income => (Icons.south_west_rounded, 'Приходна'),
      CashBook.expense => (Icons.north_east_rounded, 'Разходна'),
      CashBook.transfer => (Icons.account_balance_outlined, 'Банка'),
      _ => (Icons.hourglass_top_rounded, 'Чакащи'),
    };
    final alert = book == null && !returned && count > 0;
    return Material(
      color: selected ? c : c.withValues(alpha: p.dark ? .18 : .10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: alert || selected ? c : c.withValues(alpha: .45), width: alert ? 3 : 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 24, color: selected ? onC : (book == null && !returned ? p.text : c)),
            const SizedBox(height: 6),
            Text(label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: selected ? onC : p.text)),
            Text(returned
                    ? (count == 0 ? 'няма' : '$count записа')
                    : book == null
                        ? (count == 0 ? 'няма' : '$count чакат')
                        : '$count записа',
                style: TextStyle(fontSize: 14, color: selected ? onC.withValues(alpha: .85) : p.textMuted)),
          ]),
        ),
      ),
    );
  }
}

/// „12,50“ или „12.50“ → 12.5; празно/грешно → null.
double? parseAmount(String t) {
  final v = double.tryParse(t.trim().replaceAll(' ', '').replaceAll(',', '.'));
  return v == null ? null : (v * 100).roundToDouble() / 100;
}

/// Ред в книгата.
/// Списъкът със записи: на телефон – карти, на широк екран – таблица.
class CashList extends StatelessWidget {
  final List<CashEntry> entries;
  const CashList({super.key, required this.entries});

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final p = Palette.of(context);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 720) {
        return Column(children: [
          for (final e in entries) e.isReturned ? Opacity(opacity: .7, child: CashRow(entry: e)) : CashRow(entry: e),
        ]);
      }
      return DeskTable(
        columns: const [
          ('№', 1),
          ('Дата', 2),
          ('Категория', 5),
          ('Бележка', 3),
          ('Въвел', 3),
          ('Начин', 2),
          ('Статус', 3),
          ('Сума', 2),
        ],
        numeric: const [7],
        dim: [for (final e in entries) e.isReturned || e.reversedBy != null],
        onTap: [for (final e in entries) () => showCashEntry(context, e)],
        rows: [
          for (final e in entries)
            () {
              final sign = e.book == CashBook.expense ? -1 : 1;
              final amount = e.book == CashBook.transfer ? e.amount : e.amount * sign;
              final (label, color) = e.isPending
                  ? ('чака одобрение', Palette.yellow)
                  : e.isReturned
                      ? ('върнат', const Color(0xFFB35C1E))
                      : e.reversedBy != null
                          ? ('сторниран', p.textMuted)
                          : ('одобрен', Colors.green.shade600);
              final cross = e.isReturned || e.reversedBy != null;
              return <Widget>[
                Text(e.ref.isEmpty ? '—' : e.ref, style: TextStyle(fontWeight: FontWeight.w700, color: p.primary)),
                Text(_dayShort.format(e.date)),
                Text('${e.isReversal ? 'Сторно · ' : ''}${e.book == CashBook.transfer ? e.kindLabel : e.categoryLabel}',
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                Text([if (e.donor.isNotEmpty) e.donor, if (e.note.isNotEmpty) e.note].join(' · '),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textMuted)),
                Text(s.priestName(e.createdBy), maxLines: 1, overflow: TextOverflow.ellipsis),
                Text(e.account == 'bank' ? 'банка' : 'в брой'),
                // Състояние: лек оттенък + цветна точка + неутрален текст (без „цветно върху цветно“).
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: p.dark ? .22 : .14), borderRadius: BorderRadius.circular(8)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: p.text)),
                    ),
                  ]),
                ),
                Text(fmtEur(amount),
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                      color: cross
                          ? p.textMuted
                          : amount < 0
                              ? Theme.of(context).colorScheme.error
                              : Colors.green.shade600,
                      decoration: cross ? TextDecoration.lineThrough : null,
                    )),
              ];
            }(),
        ],
      );
    });
  }
}

class CashRow extends StatelessWidget {
  final CashEntry entry;
  const CashRow({super.key, required this.entry});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final e = entry;
    final sign = e.book == CashBook.expense ? -1 : 1;
    final shownAmount = e.book == CashBook.transfer ? e.amount : e.amount * sign;
    final status0 = e.isPending
        ? 'чака одобрение'
        : e.isReturned
            ? 'върнат · не се брои'
            : e.reversedBy != null
                ? 'сторниран'
                : e.autoReason == 'single'
                    ? 'без второ одобрение'
                    : e.autoReason == 'off'
                        ? 'одобрението е изключено'
                        : e.autoReason == 'under_limit'
                            ? 'под лимита'
                            : '';
    final status = [if (e.backdated) 'задна дата', if (status0.isNotEmpty) status0].join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showCashEntry(context, e),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              SizedBox(
                width: 54,
                child: Text(e.ref.isEmpty ? '—' : e.ref,
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.primary)),
              ),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${e.isReversal ? 'Сторно · ' : ''}${e.book == CashBook.transfer ? e.kindLabel : e.categoryLabel}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                  Text(
                      [
                        _dayShort.format(e.date),
                        s.priestName(e.createdBy),
                        if (e.donor.isNotEmpty) e.donor,
                        if (e.account == 'bank' && e.book != CashBook.transfer) 'банка',
                        if (status.isNotEmpty) status,
                      ].join(' · '),
                      style: TextStyle(fontSize: 14, color: p.textMuted)),
                ]),
              ),
              Text(fmtEur(shownAmount),
                  style: TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: e.isReturned || e.reversedBy != null
                        ? p.textMuted
                        : shownAmount < 0
                            ? Theme.of(context).colorScheme.error
                            : Colors.green.shade700,
                    decoration: e.isReturned || e.reversedBy != null ? TextDecoration.lineThrough : null,
                  )),
            ]),
          ),
        ),
      ),
    );
  }
}

/// Подробности за запис; оттук – сторно.
Future<void> showCashEntry(BuildContext context, CashEntry e) async {
  await showAppSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) {
      final p = Palette.of(ctx);
      final s = AppScope.of(ctx);
      Widget row(String a, String b) => Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              SizedBox(width: 130, child: Text(a, style: TextStyle(fontSize: 16, color: p.textMuted))),
              Expanded(child: Text(b, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
            ]),
          );
      final fromStatement = s.isStatementEntry(e.id);
      final canReverse = s.canSeeCash(e.churchId) &&
          e.isApproved &&
          !e.isReversal &&
          e.reversedBy == null &&
          !fromStatement;
      final ev = e.eventId == null ? null : s.eventById(e.eventId!);
      final canCorrect = s.canCorrectCash(e);
      final canDelete = s.canDeleteCash(e);
      return SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${e.kindLabel}${e.ref.isEmpty ? '' : ' · ${e.ref}'}',
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(fmtEur(e.amount.abs()), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            if (e.book != CashBook.transfer) row('Вид', e.categoryLabel),
            if (e.donor.isNotEmpty) row('Дарител', e.donor),
            if (e.handedBy.isNotEmpty) row('Предал', e.handedBy),
            row('Дата', _day.format(e.date)),
            if (e.book != CashBook.transfer) row('Сметка', e.account == 'bank' ? 'Банка' : 'Брой'),
            if (e.note.isNotEmpty) row('Бележка', e.note),
            if (ev != null) row('Събитие', '${ev.kind.label} · ${fmtDayLong(ev.startsAt)}'),
            if (e.backdated) row('Задна дата', 'Записан в приключен месец – с второ одобрение'),
            const SizedBox(height: 8),
            const Text('История', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            ..._history(ctx, s, e),
            const SizedBox(height: 8),
            row(
                'Състояние',
                e.isPending
                    ? 'Чака одобрение'
                    : e.byCreator
                        ? (e.isReturned
                            ? 'Върнат от създателя на Кайрос${e.returnReason.isEmpty ? '' : ': ${e.returnReason}'}'
                            : 'Одобрен от създателя на Кайрос')
                    : e.isReturned
                        ? 'Върнат${e.returnReason.isEmpty ? '' : ': ${e.returnReason}'}'
                        : e.autoReason == 'holder'
                            ? 'В книгата (въведен от касата)'
                            : e.autoReason == 'off'
                                ? 'В книгата – одобрението беше изключено'
                            : e.autoReason == 'single'
                                ? 'В книгата, без второ одобрение'
                                : e.autoReason == 'under_limit'
                                    ? 'В книгата, под лимита'
                                    : 'Одобрен от ${s.priestName(e.decidedBy ?? '')}'),
            if (e.reversedBy != null) row('Сторно', 'Записът е сторниран'),
            if (fromStatement && s.canSeeCash(e.churchId)) ...[
              const SizedBox(height: 10),
              Text('Записът е от банковото извлечение. Ако е грешно, сторнира се цялото извлечение – '
                  'от „Банка“ → редът на извлечението.',
                  style: TextStyle(fontSize: 14, color: p.textMuted)),
            ],
            if (canCorrect) ...[
              const SizedBox(height: 14),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(minimumSize: Size.fromHeight(tapH(48))),
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text('Поправи'),
                    onPressed: () async {
                      final ok = await Navigator.of(ctx).push<bool>(MaterialPageRoute(
                          builder: (_) => CashEntryForm(holder: true, editing: e)));
                      if (ok == true && ctx.mounted) Navigator.pop(ctx);
                    },
                  ),
                ),
                if (canDelete) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                          minimumSize: Size.fromHeight(tapH(48)),
                          foregroundColor: Theme.of(ctx).colorScheme.error),
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: const Text('Изтрий'),
                      onPressed: () async {
                        final ok = await confirm(
                            ctx,
                            'Изтриване на ${e.ref.isEmpty ? 'записа' : e.ref}?',
                            '${fmtEur(e.amount)} · ${e.categoryLabel}. Записът изчезва от книгата; '
                                'в следата на касата остава кой и кога го е изтрил.',
                            'Изтрий');
                        if (!ok || !ctx.mounted) return;
                        try {
                          await s.deleteCash(e, '');
                          if (ctx.mounted) {
                            Navigator.pop(ctx);
                            showMessage(context, 'Записът е изтрит.');
                          }
                        } on AppError catch (err) {
                          if (ctx.mounted) showMessage(ctx, err.message);
                        }
                      },
                    ),
                  ),
                ],
              ]),
              const SizedBox(height: 6),
              Text(
                  'Днес го поправяте на място${canDelete ? ' или изтривате (последен е в книгата)' : ''}. '
                  'От утре – само със сторно.',
                  style: TextStyle(fontSize: 14, color: p.textMuted)),
            ],
            if (canReverse) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                icon: const Icon(Icons.undo_rounded),
                label: const Text('Сторнирай (грешен запис)'),
                onPressed: () async {
                  final reason = await _askReason(ctx, 'Причина за сторното', 'например грешна сума');
                  if (reason == null || !ctx.mounted) return;
                  try {
                    final r = await s.reverseCash(e, reason);
                    if (ctx.mounted) {
                      Navigator.pop(ctx);
                      showMessage(context,
                          r.isPending ? 'Сторното чака одобрение от другия.' : 'Сторното е записано.');
                    }
                  } on AppError catch (err) {
                    if (ctx.mounted) showMessage(ctx, err.message);
                  }
                },
              ),
              const SizedBox(height: 6),
              if (!canCorrect)
              Text('Записите не се изтриват. Сторното е обратен запис със същата сума и причина.',
                  style: TextStyle(fontSize: 14, color: p.textMuted)),
            ],
          ]),
        ),
      );
    },
  );
}

List<Widget> _history(BuildContext context, AppState s, CashEntry e) {
  final p = Palette.of(context);
  final steps = <(IconData, Color, String, DateTime?)>[
    (Icons.edit_note_rounded, p.primary, 'Въведе ${s.priestName(e.createdBy)}', e.createdAt),
    if (e.isApproved && e.autoReason == null)
      (Icons.check_circle_rounded, Colors.green.shade600, 'Одобри ${s.priestName(e.decidedBy ?? '')}', e.decidedAt),
    if (e.isApproved && e.autoReason == 'holder')
      (Icons.check_circle_rounded, Colors.green.shade600, 'Влезе в книгата (въведен от касата)', e.decidedAt),
    if (e.isApproved && e.autoReason == 'under_limit')
      (Icons.check_circle_outline_rounded, Colors.green.shade600, 'Влезе в книгата – под лимита', e.decidedAt),
    if (e.isApproved && e.autoReason == 'off')
      (Icons.science_outlined, Colors.orange.shade700, 'Влезе веднага – одобрението е изключено', e.decidedAt),
    if (e.isApproved && e.autoReason == 'single')
      (Icons.check_circle_outline_rounded, Colors.orange.shade700, 'Влезе без второ одобрение', e.decidedAt),
    if (e.isReturned)
      (Icons.undo_rounded, Theme.of(context).colorScheme.error,
          'Върна ${s.priestName(e.decidedBy ?? '')}${e.returnReason.isEmpty ? '' : ': ${e.returnReason}'}', e.decidedAt),
  ];
  for (final c in s.cashChanges(e.churchId, entryId: e.id).reversed) {
    final o = c.old, n = c.next ?? const {};
    final parts = <String>[
      if (o['amount'] != n['amount']) '${fmtEur((o['amount'] as num).toDouble())} → ${fmtEur((n['amount'] as num).toDouble())}',
      if (o['category'] != n['category']) '${o['category']} → ${n['category']}',
      if ((o['note'] ?? '') != (n['note'] ?? '')) 'бележка',
    ];
    steps.add((
      Icons.edit_rounded,
      Palette.of(context).textMuted,
      'Поправи ${s.priestName(c.by ?? '')}${parts.isEmpty ? '' : ': ${parts.join(', ')}'}'
          '${c.reason.isEmpty ? '' : ' (${c.reason})'}',
      c.at
    ));
  }
  final rev = s.cashEntries(e.churchId).where((x) => x.reverses == e.id).firstOrNull;
  if (rev != null) {
    steps.add((
      Icons.replay_rounded,
      Theme.of(context).colorScheme.error,
      'Сторно от ${s.priestName(rev.createdBy)}${rev.isPending ? ' – чака одобрение' : rev.ref.isEmpty ? '' : ' (${rev.ref})'}',
      rev.createdAt
    ));
  }
  return [
    for (final (icon, color, text, at) in steps)
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 5),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(icon, size: 20, color: color),
          const SizedBox(width: 10),
          Expanded(child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600))),
          if (at != null) Text(_stamp.format(at), style: TextStyle(fontSize: 14, color: p.textMuted)),
        ]),
      ),
  ];
}

/// Пита за причина (сторно, връщане). Празно/отказ → null.
Future<String?> askCashReason(BuildContext context, String title, String hint) =>
    _askReason(context, title, hint);

Future<String?> _askReason(BuildContext context, String title, String hint) async {
  final ctrl = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        maxLength: 200,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
        TextButton(onPressed: () => Navigator.pop(ctx, ctrl.text.trim()), child: const Text('Готово')),
      ],
    ),
  );
  ctrl.dispose();
  return (r == null || r.isEmpty) ? null : r;
}

/// Карта за чакащ запис: „Приеми“ / „Одобри“ или „Върни“.
class CashReviewCard extends StatefulWidget {
  final CashEntry entry;
  const CashReviewCard({super.key, required this.entry});

  @override
  State<CashReviewCard> createState() => _CashReviewCardState();
}

class _CashReviewCardState extends State<CashReviewCard> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final e = widget.entry;
    final isIncome = e.book == CashBook.income && !e.isReversal;
    Future<void> go(bool approve) async {
      String reason = '';
      if (!approve) {
        final r = await _askReason(context, 'Защо го връщате?', 'например грешна сума, двойно въведен');
        if (r == null) return;
        reason = r;
      }
      if (!mounted) return;
      setState(() => _busy = true);
      final messenger = ScaffoldMessenger.of(context);
      try {
        await s.decideCash(e, approve, reason: reason);
        messenger.showSnackBar(SnackBar(
            content: Text(approve ? 'Записано в ${e.book.bookName}.' : 'Върнато на ${s.priestName(e.createdBy)}.')));
      } on AppError catch (err) {
        messenger.showSnackBar(SnackBar(content: Text(err.message)));
      }
      if (mounted) setState(() => _busy = false);
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Palette.yellow, width: 2),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.payments_outlined, color: p.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text('Каса: ${e.kindLabel.toLowerCase()} чака ${isIncome ? 'приемане' : 'одобрение'}',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.textMuted)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(fmtEur(e.amount.abs()), style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700)),
        Text(
            [
              if (e.book != CashBook.transfer) e.categoryLabel,
              _dayShort.format(e.date),
              s.priestName(e.createdBy),
            ].join(' · '),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        if (e.note.isNotEmpty) Text(e.note, style: TextStyle(fontSize: 16, color: p.textMuted)),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: OutlinedButton(onPressed: _busy ? null : () => go(false), child: const Text('Върни'))),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              style: FilledButton.styleFrom(minimumSize: Size.fromHeight(tapH(52))),
              onPressed: _busy ? null : () => go(true),
              child: Text(isIncome ? 'Приеми' : 'Одобри'),
            ),
          ),
        ]),
      ]),
    );
  }
}

/// Нов запис: приход, разход, внасяне/теглене от банката.
class CashEntryForm extends StatefulWidget {
  final bool holder;
  final ChurchEvent? event; // приход от проведено събитие
  final CashBook startWith;
  final CashEntry? editing; // поправка на запис, въведен днес
  const CashEntryForm({super.key, required this.holder, this.event, this.startWith = CashBook.income, this.editing});

  @override
  State<CashEntryForm> createState() => _CashEntryFormState();
}

class _CashEntryFormState extends State<CashEntryForm> {
  static const _addCat = '__add';
  int _catRev = 0; // презарежда менюто „Вид“ след „Добави свой вид“
  static const _addHand = '__addh';
  int _handRev = 0;

  /// Ред в падащото меню със „–“ вдясно: махa записаното име или вид.
  Widget _removable(String text, Future<void> Function() onRemove) => Builder(
        builder: (ctx) => Row(children: [
          Expanded(child: Text(text, overflow: TextOverflow.ellipsis)),
          IconButton(
            tooltip: 'Махни от списъка',
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.remove_circle_outline_rounded, color: Palette.of(ctx).textMuted),
            onPressed: () async {
              Navigator.of(ctx).pop(); // затваря менюто
              try {
                await onRemove();
              } on AppError catch (e) {
                if (mounted) showMessage(context, e.message);
              }
            },
          ),
        ]),
      );

  /// „Добави име“ за „Предал“ – остава в менюто.
  Future<void> _newHander() async {
    final s = AppScope.read(context);
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Ново име за „Предал“'),
        content: TextField(
          controller: c,
          autofocus: true,
          maxLength: 80,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(hintText: 'например кой стои на пангара'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Добави')),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final n = await s.addCashHander(s.currentChurchId!, name);
      if (mounted) {
        setState(() {
          _handed.text = n;
          _handRev++;
        });
      }
    } on AppError catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }
  late CashBook _book = widget.editing?.book ?? widget.startWith;
  late String _account = widget.startWith == CashBook.opening
      ? (AppScope.read(context).openingAccountsLeft(AppScope.read(context).currentChurchId!).firstOrNull ?? 'cash')
      : 'cash';
  String _direction = 'to_bank';
  late String _category = widget.editing?.category ??
      (widget.event != null
          ? incomeCategoryFor(widget.event!.kind)
          : widget.startWith == CashBook.expense
              ? expenseCategories.first
              : incomeCategories.first);
  late final _amount = TextEditingController(
      text: widget.editing == null ? '' : widget.editing!.amount.toStringAsFixed(2).replaceAll('.', ','));
  late final _other = TextEditingController(text: widget.editing?.categoryOther ?? '');
  final _donor = TextEditingController();
  final _reason = TextEditingController();
  late final _handed = TextEditingController(text: widget.editing?.handedBy ?? '');
  late final _note = TextEditingController(
      text: widget.editing != null
          ? widget.editing!.note
          : widget.event == null
              ? ''
              : [widget.event!.kind.label, if (widget.event!.forWhom.isNotEmpty) widget.event!.forWhom].join(' · '));
  late DateTime _date = widget.editing?.date ?? widget.event?.startsAt ?? DateTime.now();
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _other.dispose();
    _donor.dispose();
    _note.dispose();
    _reason.dispose();
    _handed.dispose();
    super.dispose();
  }

  List<String> get _cats {
    final s = AppScope.read(context);
    final list = s.cashCategoryNames(s.currentChurchId!, _book);
    // Стар запис с вид, който вече го няма в списъка, си го пази.
    if (widget.editing != null && !list.contains(widget.editing!.category)) {
      return [widget.editing!.category, ...list];
    }
    return list;
  }

  /// „Добави свой вид…“ – остава в списъка за следващите записи.
  Future<void> _newCategory() async {
    final s = AppScope.read(context);
    final c = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(_book == CashBook.expense ? 'Нов вид разход' : 'Нов вид приход'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: c,
            autofocus: true,
            maxLength: 60,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
                hintText: _book == CashBook.expense ? 'например Цветя' : 'например Кръщенета'),
          ),
          Text('Остава в списъка на касата. Маха се със „–“ вдясно в менюто.',
              style: TextStyle(fontSize: 14, color: Palette.of(ctx).textMuted)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отказ')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('Добави')),
        ],
      ),
    );
    c.dispose();
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final n = await s.addCashCategory(s.currentChurchId!, _book, name);
      if (mounted) {
        setState(() {
          _category = n;
          _catRev++;
        });
      }
    } on AppError catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _save() async {
    final s = AppScope.read(context);
    final amount = parseAmount(_amount.text);
    if (amount != null && amount > 999999999999.99) {
      showMessage(context, 'Сумата е твърде голяма – най-много 12 цифри преди десетичната запетая.');
      return;
    }
    if (amount == null || amount <= 0) {
      showMessage(context, 'Въведете сума, например 50 или 12,50.');
      return;
    }
    if (_book != CashBook.transfer && _category == 'Друго' && _other.text.trim().isEmpty) {
      showMessage(context, 'Напишете какъв е видът („Друго“).');
      return;
    }
    if (widget.editing != null) {
      setState(() => _saving = true);
      final nav = Navigator.of(context);
      final messenger = ScaffoldMessenger.of(context);
      try {
        await s.correctCash(widget.editing!,
            amount: amount,
            category: _category,
            categoryOther: _category == 'Друго' ? _other.text.trim() : '',
            note: _note.text.trim(),
            reason: _reason.text.trim());
        if (widget.editing!.book == CashBook.income && _handed.text.trim() != widget.editing!.handedBy) {
          await s.setCashHanded(widget.editing!, _handed.text.trim());
          await s.refresh();
        }
        nav.pop(true);
        messenger.showSnackBar(SnackBar(content: Text('Запазено: ${widget.editing!.ref}.')));
      } on AppError catch (err) {
        if (!mounted) return;
        setState(() => _saving = false);
        showMessage(context, err.message);
      }
      return;
    }
    if (_book == CashBook.opening) {
      final ok = await confirm(
          context,
          'Запиши началното салдо?',
          '${fmtEur(amount)} ${_account == 'bank' ? 'в банката' : 'в брой'}. '
              'Ако е сгрешено, после се поправя със „Сторно“ и ново салдо.',
          'Запиши');
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    final nav = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final e = await s.addCash(
        book: _book,
        amount: amount,
        category: _book == CashBook.transfer
            ? (_direction == 'to_bank' ? 'Внасяне' : 'Теглене')
            : _book == CashBook.opening
                ? 'Начално салдо'
                : _category,
        categoryOther: _category == 'Друго' && _book != CashBook.opening ? _other.text.trim() : '',
        note: _note.text.trim(),
        account: _account,
        direction: _book == CashBook.transfer ? _direction : null,
        eventId: widget.event?.id,
        donor: _book == CashBook.income && _category == 'Дарение' ? _donor.text : '',
        handedBy: _book == CashBook.income ? _handed.text : '',
        date: _date,
      );
      nav.pop();
      messenger.showSnackBar(SnackBar(
          content: Text(e.isPending
              ? (e.book == CashBook.income && !widget.holder
                  ? 'Предадено. Касиерът ще го приеме.'
                  : 'Записът чака одобрение от другия.')
              : 'Записано: ${e.ref}.')));
    } on AppError catch (err) {
      if (!mounted) return;
      setState(() => _saving = false);
      showMessage(context, err.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final s = AppScope.of(context);
    final st = s.cashSettings(s.currentChurchId!);
    final fieldStyle = const TextStyle(fontSize: 18, fontWeight: FontWeight.w600);
    final editing = widget.editing;
    final books = editing != null
        ? [editing.book]
        : widget.holder
        ? [
            CashBook.income,
            CashBook.expense,
            if (st.hasBank) CashBook.transfer,
            if (widget.event == null && s.openingAccountsLeft(s.currentChurchId!).isNotEmpty) CashBook.opening,
          ]
        : [CashBook.income];
    Widget section(String label, Widget child) => Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [FieldLabel(label), child]),
        );
    return Scaffold(
      appBar: AppBar(
          title: Text(editing != null
              ? 'Поправка · ${editing.ref.isEmpty ? editing.kindLabel : editing.ref}'
              : widget.holder
                  ? 'Нов запис в касата'
                  : 'Предай приход')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          children: [
            if (editing != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Поправя се на място – номерът остава. В историята на записа се пази какво е било преди.',
                    style: TextStyle(fontSize: 16, color: p.textMuted)),
              ),
            if (books.length > 1)
              section(
                'Какво',
                SegmentedButton<CashBook>(
                  showSelectedIcon: false,
                  // Всяка книга в свой цвят и със своя стрелка – приход и разход да не се бъркат.
                  style: ButtonStyle(
                    backgroundColor: WidgetStateProperty.resolveWith(
                        (st) => st.contains(WidgetState.selected) ? bookColor(context, _book) : null),
                    foregroundColor: WidgetStateProperty.resolveWith(
                        (st) => st.contains(WidgetState.selected) ? Colors.white : null),
                    side: WidgetStatePropertyAll(BorderSide(color: bookColor(context, _book), width: 1.5)),
                  ),
                  segments: [
                    for (final b in books)
                      ButtonSegment(
                          value: b,
                          icon: Icon(switch (b) {
                            CashBook.income => Icons.south_west_rounded,
                            CashBook.expense => Icons.north_east_rounded,
                            CashBook.transfer => Icons.account_balance_outlined,
                            CashBook.opening => Icons.flag_outlined,
                          }),
                          label: Text(b == CashBook.transfer
                              ? 'Банка'
                              : b == CashBook.opening
                                  ? 'Начало'
                                  : b.label)),
                  ],
                  selected: {_book},
                  onSelectionChanged: (v) => setState(() {
                    _book = v.first;
                    _category = _cats.first;
                    if (_book == CashBook.opening) {
                      final left = s.openingAccountsLeft(s.currentChurchId!);
                      if (left.isNotEmpty && !left.contains(_account)) _account = left.first;
                    }
                  }),
                ),
              ),
            if (_book == CashBook.transfer)
              section(
                'Посока',
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'to_bank', label: Text('Внасяне в банката')),
                    ButtonSegment(value: 'from_bank', label: Text('Теглене')),
                  ],
                  selected: {_direction},
                  onSelectionChanged: (v) => setState(() => _direction = v.first),
                ),
              ),
            section(
              'Сума (€)',
              TextField(
                controller: _amount,
                autofocus: widget.event != null,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(fontSize: 28, fontWeight: FontWeight.w700),
                decoration: const InputDecoration(hintText: '0,00', suffixText: '€'),
              ),
            ),
            if (_book == CashBook.opening)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(
                    'Колко пари има касата в деня, от който започвате да я водите в Кайрос. '
                    'Въвежда се веднъж${st.hasBank ? ' за брой и веднъж за банката' : ''}. '
                    'Ако е сгрешено: натиснете го в касата → „Сторно“ с причина → въведете ново. '
                    'Не се брои като приход.',
                    style: TextStyle(fontSize: 16, color: p.textMuted)),
              ),
            if (_book != CashBook.transfer && _book != CashBook.opening) ...[
              section(
                'Вид',
                DropdownButtonFormField<String>(
                  key: ValueKey('$_book-$_catRev'),
                  initialValue: _cats.contains(_category) ? _category : _cats.first,
                  isExpanded: true,
                  style: fieldStyle.copyWith(color: p.text),
                  selectedItemBuilder: (_) => [
                    for (final c in _cats) Text(c, overflow: TextOverflow.ellipsis),
                    if (widget.holder) const SizedBox.shrink(),
                  ],
                  items: [
                    for (final c in _cats)
                      DropdownMenuItem(
                        value: c,
                        child: () {
                          final own = s
                              .cashCategories(s.currentChurchId!, _book)
                              .where((x) => x.name == c)
                              .firstOrNull;
                          if (own == null || !widget.holder) return Text(c);
                          return _removable(c, () async {
                            await s.deleteCashCategory(own);
                            if (mounted) {
                              setState(() {
                                if (_category == c && widget.editing == null) _category = _cats.first;
                                _catRev++;
                              });
                            }
                          });
                        }(),
                      ),
                    if (widget.holder)
                      DropdownMenuItem(
                        value: _addCat,
                        child: Row(children: [
                          Icon(Icons.add_rounded, size: 20, color: p.primary),
                          const SizedBox(width: 6),
                          Text('Добави свой вид', style: TextStyle(color: p.primary)),
                        ]),
                      ),
                  ],
                  onChanged: (v) {
                    if (v == _addCat) {
                      setState(() => _catRev++); // менюто се връща на досегашния вид
                      _newCategory();
                      return;
                    }
                    setState(() => _category = v ?? _cats.first);
                  },
                ),
              ),
              if (_book == CashBook.income && _category == 'Дарение' && editing == null)
                section(
                  'Дарител (по желание)',
                  TextField(
                    controller: _donor,
                    textCapitalization: TextCapitalization.words,
                    style: fieldStyle,
                    decoration: const InputDecoration(hintText: 'име, ако дарителят желае'),
                  ),
                ),
              if (_category == 'Друго')
                section(
                  'Какъв вид',
                  TextField(
                    controller: _other,
                    textCapitalization: TextCapitalization.sentences,
                    style: fieldStyle,
                    decoration: const InputDecoration(hintText: 'например Хор, Иконопис'),
                  ),
                ),
            ],
            if (editing == null)
            section(
              'Дата',
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                    minimumSize: Size.fromHeight(tapH(52)), alignment: Alignment.centerLeft),
                onPressed: () async {
                  final d = await pickDate(
                    context,
                    initial: _date,
                    firstDate: DateTime(DateTime.now().year - 2),
                    lastDate: DateTime.now().add(const Duration(days: 1)),
                    title: 'Дата на записа',
                  );
                  if (d != null) setState(() => _date = d);
                },
                icon: const Icon(Icons.event_outlined),
                label: Text(_day.format(_date), style: fieldStyle),
              ),
            ),
            if (editing == null && st.hasBank && _book != CashBook.transfer && widget.holder)
              section(
                'Сметка',
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: [
                    ButtonSegment(
                        value: 'cash',
                        label: const Text('Брой'),
                        enabled: _book != CashBook.opening ||
                            s.openingAccountsLeft(s.currentChurchId!).contains('cash')),
                    ButtonSegment(
                        value: 'bank',
                        label: const Text('Банка'),
                        enabled: _book != CashBook.opening ||
                            s.openingAccountsLeft(s.currentChurchId!).contains('bank')),
                  ],
                  selected: {_account},
                  onSelectionChanged: (v) => setState(() => _account = v.first),
                ),
              ),
            if (editing == null && s.isMonthClosed(s.currentChurchId!, _date))
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                      color: Palette.yellow.withValues(alpha: .25),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Palette.yellow)),
                  child: Text(
                      'Месецът на тази дата е приключен. Записът ще е „със задна дата“ и '
                      '${s.cashierOf(s.currentChurchId!) == null ? 'ще бъде отбелязан така' : 'ще чака одобрение от другия от двамата'}.',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                ),
              ),
            if (_book == CashBook.income && widget.holder)
              section(
                'Предал (по желание)',
                Builder(builder: (context) {
                  final names = [
                    for (final h in s.cashHanders(s.currentChurchId!)) h.name,
                    if (_handed.text.isNotEmpty && !s.cashHanders(s.currentChurchId!).any((h) => h.name == _handed.text))
                      _handed.text,
                  ];
                  final saved = {for (final h in s.cashHanders(s.currentChurchId!)) h.name: h};
                  return DropdownButtonFormField<String>(
                    key: ValueKey('h-$_handRev'),
                    initialValue: _handed.text,
                    isExpanded: true,
                    style: fieldStyle.copyWith(color: p.text),
                    selectedItemBuilder: (_) => [
                      Text('—', style: TextStyle(color: p.textMuted)),
                      for (final n in names) Text(n, overflow: TextOverflow.ellipsis),
                      const SizedBox.shrink(),
                    ],
                    items: [
                      DropdownMenuItem(value: '', child: Text('—', style: TextStyle(color: p.textMuted))),
                      for (final n in names)
                        DropdownMenuItem(
                          value: n,
                          child: saved[n] == null
                              ? Text(n)
                              : _removable(n, () async {
                                  await s.deleteCashHander(saved[n]!);
                                  if (mounted) {
                                    setState(() {
                                      if (_handed.text == n) _handed.text = '';
                                      _handRev++;
                                    });
                                  }
                                }),
                        ),
                      DropdownMenuItem(
                        value: _addHand,
                        child: Row(children: [
                          Icon(Icons.add_rounded, size: 20, color: p.primary),
                          const SizedBox(width: 6),
                          Text('Добави име', style: TextStyle(color: p.primary)),
                        ]),
                      ),
                    ],
                    onChanged: (v) {
                      if (v == _addHand) {
                        setState(() => _handRev++);
                        _newHander();
                        return;
                      }
                      setState(() => _handed.text = v ?? '');
                    },
                  );
                }),
              ),
            section(
              'Бележка',
              TextField(
                controller: _note,
                maxLines: 3,
                minLines: 1,
                textCapitalization: TextCapitalization.sentences,
                style: fieldStyle,
              ),
            ),
            if (editing != null)
              section(
                'Защо се поправя (по желание)',
                TextField(
                  controller: _reason,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  style: fieldStyle,
                  decoration: const InputDecoration(hintText: 'например грешна сума'),
                ),
              ),
            if (editing == null)
            Text(
                st.approvalsOff
                    ? 'Второто одобрение е изключено (проба): записът влиза веднага.'
                    : !widget.holder
                    ? 'Приходът отива при касиера и влиза в Приходната книга, щом го приеме.'
                    : _book == CashBook.income
                        ? 'Приходът влиза направо в Приходната книга.'
                        : _book == CashBook.opening
                            ? (s.cashierOf(s.currentChurchId!) == null
                                ? 'Началното салдо влиза направо.'
                                : 'Началното салдо чака потвърждение от другия от двамата.')
                        : s.cashierOf(s.currentChurchId!) == null
                            ? 'Няма касиер: записът влиза направо, отбелязан „без второ одобрение“.'
                            : _book == CashBook.expense
                                ? 'До ${fmtEur(st.limitEur)} на ден влиза направо; над това чака другия от двамата.'
                                : 'Движението с банката чака одобрение от другия от двамата.',
                style: TextStyle(fontSize: 14, color: p.textMuted)),
            const SizedBox(height: 16),
            const ChurchConfirmLine(),
            const SizedBox(height: 12),
            FilledButton(
              style: FilledButton.styleFrom(
                  minimumSize: Size.fromHeight(tapH(56)),
                  backgroundColor: bookColor(context, _book),
                  foregroundColor: Colors.white),
              onPressed: _saving ? null : _save,
              child: Text(editing != null
                  ? 'Запази'
                  : !widget.holder
                      ? 'Предай приход'
                      : switch (_book) {
                          CashBook.income => 'Запиши приход',
                          CashBook.expense => 'Запиши разход',
                          CashBook.transfer => 'Запиши в банката',
                          CashBook.opening => 'Запиши началното салдо',
                        }),
            ),
          ],
        ),
      ),
    );
  }
}
