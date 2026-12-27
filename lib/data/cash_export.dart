import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';

import 'app_state.dart';
import 'models.dart';

/// Касата за месец: страница за печат и файл за Excel (.xlsx) – всички
/// влезли в книгите записи (със сторната), сумите и салдото в края.
class CashMonthExport {
  final String church;
  final DateTime month;
  final List<CashEntry> rows;
  final double income, expense, cashEnd, bankEnd;
  final bool hasBank, closed;
  /// Само една книга (приходна/разходна); null – всичко.
  CashBook? book;

  CashMonthExport._(this.church, this.month, this.rows, this.income, this.expense, this.cashEnd, this.bankEnd,
      this.hasBank, this.closed);

  factory CashMonthExport(AppState s, String churchId, DateTime month, {CashBook? book}) {
    final from = DateTime(month.year, month.month, 1);
    final to = DateTime(month.year, month.month + 1, 1);
    final all = s.cashEntries(churchId);
    final rows = all
        .where((e) => e.isApproved && (book == null || e.book == book) && !e.date.isBefore(from) && e.date.isBefore(to))
        .toList()
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : a.ref.compareTo(b.ref);
      });
    final (c, b) = cashBalance(all.where((e) => e.date.isBefore(to)));
    return CashMonthExport._(
      s.churchName(churchId),
      from,
      rows,
      cashTotal(all, CashBook.income, from, to),
      cashTotal(all, CashBook.expense, from, to),
      c,
      b,
      s.cashSettings(churchId).hasBank,
      s.isMonthClosed(churchId, from),
    )..book = book;
  }

  String get bookTitle => switch (book) {
        CashBook.income => 'Приходна книга',
        CashBook.expense => 'Разходна книга',
        _ => 'Каса',
      };

  static final _d = DateFormat('dd.MM.yyyy');
  static final _m = DateFormat('LLLL yyyy', 'bg');
  static final _eur = NumberFormat('#,##0.00', 'bg');

  /// Сума на минус – подчертана (вижда се и на черно-бял принтер).
  static String _u(double v) => v < 0 ? '<u>${_eur.format(v)} €</u>' : '${_eur.format(v)} €';

  String get monthTitle {
    final t = _m.format(month);
    return t[0].toUpperCase() + t.substring(1);
  }

  String get fileName => '$bookTitle ${DateFormat('yyyy-MM').format(month)} – $church';

  /// Сума със знак: разходът е с минус; при банката – посоката.
  static double signed(CashEntry e) => switch (e.book) {
        CashBook.expense => -e.amount,
        CashBook.transfer => e.direction == 'from_bank' ? e.amount : -e.amount,
        _ => e.amount,
      };

  static String _account(CashEntry e) => e.book == CashBook.transfer
      ? (e.direction == 'from_bank' ? 'Банка → брой' : 'Брой → банка')
      : (e.account == 'bank' ? 'Банка' : 'Брой');

  static String _note(CashEntry e) => [
        if (e.donor.isNotEmpty) e.donor,
        if (e.note.isNotEmpty) e.note,
        if (e.isReversal) 'сторно',
      ].join(' · ');

  // ------------------------------------------------------------ печат

  String html() {
    String esc(String s) => const HtmlEscape().convert(s);
    final b = StringBuffer()
      ..write('<!doctype html><html lang="bg"><head><meta charset="utf-8">'
          '<title>${esc(fileName)}</title><style>'
          'body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:24px;font-size:12.5px}'
          'h1{font-size:20px;margin:0}h2{font-size:15px;margin:2px 0 14px;font-weight:normal;color:#444}'
          'table{border-collapse:collapse;width:100%}th,td{border:1px solid #bbb;padding:5px 7px;text-align:left;vertical-align:top}'
          'th{background:#eef2f6}td.n{text-align:right;white-space:nowrap}'
          '.sum{margin-top:14px;width:auto}.sum td{border:none;padding:3px 14px 3px 0;font-size:13.5px}'
          '.neg{color:#b42318}@media print{body{margin:10mm}}'
          '</style></head><body>')
      ..write('<h1>$bookTitle – ${esc(monthTitle)}</h1>')
      ..write('<h2>${esc(church)}${closed ? ' · месецът е приключен' : ''}</h2>')
      ..write('<table><tr><th>Дата</th><th>№</th><th>Книга</th><th>Вид</th><th>Дарител / бележка</th>'
          '<th>Брой / банка</th><th>Сума, €</th></tr>');
    if (rows.isEmpty) b.write('<tr><td colspan="7">Няма записи за месеца.</td></tr>');
    for (final e in rows) {
      final v = signed(e);
      b.write('<tr><td>${_d.format(e.date)}</td><td>${esc(e.ref)}</td><td>${esc(e.book.label)}</td>'
          '<td>${esc(e.categoryLabel)}</td><td>${esc(_note(e))}</td><td>${esc(_account(e))}</td>'
          '<td class="n${v < 0 ? ' neg' : ''}">${_eur.format(v)}</td></tr>');
    }
    if (book != null) {
      final total = book == CashBook.income ? income : expense;
      b.write('</table><table class="sum"><tr><td>Общо ${book == CashBook.income ? 'приходи' : 'разходи'}</td>'
          '<td class="n"><b>${_eur.format(total)} €</b></td></tr></table>'
          '<script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
      return b.toString();
    }
    b
      ..write('</table><table class="sum">')
      ..write('<tr><td>Приходи</td><td class="n"><b>${_eur.format(income)} €</b></td></tr>')
      ..write('<tr><td>Разходи</td><td class="n"><b>${_eur.format(expense)} €</b></td></tr>')
      ..write('<tr><td>Разлика</td><td class="n"><b>${_u(income - expense)}</b></td></tr>')
      ..write('<tr><td>Салдо в брой в края на месеца</td><td class="n"><b>${_u(cashEnd)}</b></td></tr>');
    if (hasBank) b.write('<tr><td>Салдо в банка в края на месеца</td><td class="n"><b>${_u(bankEnd)}</b></td></tr>');
    b.write('</table><script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
    return b.toString();
  }

  // ------------------------------------------------------------ Excel

  Uint8List xlsx() {
    String esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s).replaceAll('"', '&quot;');
    String col(int i) => String.fromCharCode(65 + i);
    final sheet = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
          '<cols><col min="1" max="1" width="12" customWidth="1"/><col min="2" max="2" width="8" customWidth="1"/>'
          '<col min="3" max="3" width="10" customWidth="1"/><col min="4" max="4" width="22" customWidth="1"/>'
          '<col min="5" max="5" width="36" customWidth="1"/><col min="6" max="6" width="14" customWidth="1"/>'
          '<col min="7" max="7" width="13" customWidth="1"/></cols><sheetData>');
    var r = 0;
    void row(List<Object?> cells, {int style = 0}) {
      r++;
      sheet.write('<row r="$r">');
      for (var i = 0; i < cells.length; i++) {
        final v = cells[i];
        if (v == null) continue;
        final ref = '${col(i)}$r';
        if (v is num) {
          sheet.write('<c r="$ref" s="${style == 1 ? (v < 0 ? 5 : 3) : 2}"><v>$v</v></c>');
        } else if (v is DateTime) {
          // Дата като число на Excel (дни от 1899-12-30).
          final days = DateTime.utc(v.year, v.month, v.day).difference(DateTime.utc(1899, 12, 30)).inDays;
          sheet.write('<c r="$ref" s="4"><v>$days</v></c>');
        } else {
          sheet.write('<c r="$ref" t="inlineStr" s="$style"><is><t>${esc('$v')}</t></is></c>');
        }
      }
      sheet.write('</row>');
    }

    row(['$bookTitle – $monthTitle'], style: 1);
    row([church]);
    row([]);
    row(['Дата', '№', 'Книга', 'Вид', 'Дарител / бележка', 'Брой / банка', 'Сума, €'], style: 1);
    for (final e in rows) {
      row([e.date, e.ref, e.book.label, e.categoryLabel, _note(e), _account(e), signed(e)]);
    }
    row([]);
    if (book != null) {
      row(['Общо ${book == CashBook.income ? 'приходи' : 'разходи'}', null, null, null, null, null,
          book == CashBook.income ? income : expense], style: 1);
    } else {
      row(['Приходи', null, null, null, null, null, income], style: 1);
      row(['Разходи', null, null, null, null, null, expense], style: 1);
      row(['Разлика', null, null, null, null, null, income - expense], style: 1);
      row(['Салдо в брой', null, null, null, null, null, cashEnd], style: 1);
      if (hasBank) row(['Салдо в банка', null, null, null, null, null, bankEnd], style: 1);
    }
    sheet.write('</sheetData></worksheet>');

    const styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
        '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd.mm.yyyy"/></numFmts>'
        '<fonts count="4"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><u/><sz val="11"/><name val="Calibri"/></font><font><u/><sz val="11"/><name val="Calibri"/></font></fonts>'
        '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
        '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
        '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
        '<cellXfs count="7">'
        '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
        '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
        '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="4" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
        '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="4" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
        '<xf numFmtId="4" fontId="3" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
        '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
    final files = <String, String>{
      '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
          '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
          '<Default Extension="xml" ContentType="application/xml"/>'
          '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
          '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
          '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
          '</Types>',
      '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
          '</Relationships>',
      'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
          '<sheets><sheet name="Каса" sheetId="1" r:id="rId1"/></sheets></workbook>',
      'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
          '</Relationships>',
      'xl/styles.xml': styles,
      'xl/worksheets/sheet1.xml': sheet.toString(),
    };
    return storedZip({for (final f in files.entries) f.key: utf8.encode(f.value)});
  }
}

/// Лист за преброяване на склада: наличността по Кайрос и празни колони.
class StockCountExport {
  final String church;
  final DateTime at;
  final List<(StockItem, int)> items;
  StockCountExport._(this.church, this.at, this.items);

  factory StockCountExport(AppState s, String churchId) {
    final bal = s.stockOf(churchId);
    return StockCountExport._(s.churchName(churchId), DateTime.now(),
        [for (final i in s.stockItems(churchId)) (i, bal[i] ?? 0)]);
  }

  static String section(StockSection x) => x == StockSection.candles ? 'Свещи' : 'Ценни книжа';
  String get fileName => 'Склад – преброяване ${DateFormat('yyyy-MM-dd').format(at)} – $church';

  String html() {
    String esc(String s) => const HtmlEscape().convert(s);
    final b = StringBuffer()
      ..write('<!doctype html><html lang="bg"><head><meta charset="utf-8"><title>${esc(fileName)}</title><style>'
          'body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:24px;font-size:14px}'
          'h1{font-size:20px;margin:0}h2{font-size:15px;margin:2px 0 14px;font-weight:normal;color:#444}'
          'h3{font-size:15px;margin:16px 0 6px}table{border-collapse:collapse;width:100%}'
          'th,td{border:1px solid #999;padding:9px 8px;text-align:left}th{background:#eef2f6}'
          'td.n{text-align:right;white-space:nowrap}td.e{width:16%}@media print{body{margin:10mm}}'
          '</style></head><body>')
      ..write('<h1>Склад – лист за преброяване</h1>')
      ..write('<h2>${esc(church)} · наличност към ${DateFormat('dd.MM.yyyy, HH:mm').format(at)}</h2>');
    for (final sec in StockSection.values) {
      final rows = items.where((x) => x.$1.section == sec).toList();
      if (rows.isEmpty) continue;
      b.write('<h3>${section(sec)}</h3><table><tr><th>Артикул</th><th>Наличност по Кайрос</th>'
          '<th>Преброено</th><th>Разлика</th><th>Бележка</th></tr>');
      for (final (i, q) in rows) {
        b.write('<tr><td>${esc(i.label)}</td><td class="n">${esc(i.qty(q))}</td>'
            '<td class="e"></td><td class="e"></td><td></td></tr>');
      }
      b.write('</table>');
    }
    b.write('<script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
    return b.toString();
  }

  /// Excel: „Разлика“ се смята сама = преброено − наличност.
  Uint8List xlsx() {
    final rows = <(List<Object?>, bool)>[
      (['Склад – лист за преброяване'], true),
      (['$church · наличност към ${DateFormat('dd.MM.yyyy, HH:mm').format(at)}'], false),
      (<Object?>[], false),
      (['Раздел', 'Артикул', 'Мярка', 'Наличност по Кайрос', 'Преброено', 'Разлика', 'Бележка'], true),
    ];
    for (final (i, q) in items) {
      final r = rows.length + 1;
      rows.add(([section(i.section), i.label, i.unit, q, null, _Formula('IF(E$r="","",E$r-D$r)'), null], false));
    }
    return simpleXlsx('Преброяване', rows, [14, 26, 8, 20, 12, 12, 28]);
  }
}

/// Формула за клетка в Excel.
class _Formula {
  final String f;
  const _Formula(this.f);
}

/// Касата за година – по месеци: приходи, разходи, разлика и салдото в края.
class CashYearExport {
  final String church;
  final int year;
  final bool hasBank;
  final List<(DateTime, double, double, double, double)> months; // месец, приход, разход, брой, банка

  /// Само една книга – тогава видовете са в отделни колони.
  final CashBook? book;
  final List<String> cats;
  final List<Map<String, double>> byCat; // по месеци

  CashYearExport._(this.church, this.year, this.hasBank, this.months, this.book, this.cats, this.byCat);

  factory CashYearExport(AppState s, String churchId, int year, {CashBook? book}) {
    final all = s.cashEntries(churchId);
    final now = DateTime.now();
    final list = <(DateTime, double, double, double, double)>[];
    final byCat = <Map<String, double>>[];
    for (var m = 1; m <= 12; m++) {
      final from = DateTime(year, m, 1);
      if (from.isAfter(now)) break;
      final to = DateTime(year, m + 1, 1);
      final (c, b) = cashBalance(all.where((e) => e.date.isBefore(to)));
      list.add((from, cashTotal(all, CashBook.income, from, to), cashTotal(all, CashBook.expense, from, to), c, b));
      if (book != null) byCat.add(cashByCategory(all, book, from, to));
    }
    // Видовете – по голяма сума за годината.
    final tot = <String, double>{};
    for (final m in byCat) {
      m.forEach((k, v) => tot[k] = (tot[k] ?? 0) + v);
    }
    final cats = tot.keys.toList()..sort((a, b) => tot[b]!.compareTo(tot[a]!));
    return CashYearExport._(
        s.churchName(churchId), year, s.cashSettings(churchId).hasBank, list, book, cats, byCat);
  }

  String get bookTitle => switch (book) {
        CashBook.income => 'Приходна книга',
        CashBook.expense => 'Разходна книга',
        _ => 'Каса',
      };

  double bookTotal(int i) => book == CashBook.income ? months[i].$2 : months[i].$3;

  String _bookHtml() {
    String esc(String s) => const HtmlEscape().convert(s);
    final b = StringBuffer()
      ..write('<!doctype html><html lang="bg"><head><meta charset="utf-8"><title>${esc(fileName)}</title><style>'
          'body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:24px;font-size:12.5px}'
          'h1{font-size:20px;margin:0}h2{font-size:15px;margin:2px 0 14px;font-weight:normal;color:#444}'
          'table{border-collapse:collapse;width:100%}th,td{border:1px solid #bbb;padding:5px 6px;text-align:right}'
          'th{background:#eef2f6}td:first-child,th:first-child{text-align:left}tr.t td{font-weight:bold;background:#f6f8fa}'
          '@media print{body{margin:8mm}}</style></head><body>')
      ..write('<h1>$bookTitle – $year г.</h1><h2>${esc(church)}</h2><table><tr><th>Месец</th>');
    for (final c in cats) {
      b.write('<th>${esc(c)}</th>');
    }
    b.write('<th>Общо, €</th></tr>');
    for (var i = 0; i < months.length; i++) {
      b.write('<tr><td>${monthName(months[i].$1)}</td>');
      for (final c in cats) {
        final v = byCat[i][c];
        b.write('<td>${v == null ? '' : _eur.format(v)}</td>');
      }
      b.write('<td><b>${_eur.format(bookTotal(i))}</b></td></tr>');
    }
    b.write('<tr class="t"><td>Общо</td>');
    for (final c in cats) {
      b.write('<td>${_eur.format(byCat.fold<double>(0.0, (a, m) => a + (m[c] ?? 0)))}</td>');
    }
    b
      ..write('<td>${_eur.format(book == CashBook.income ? income : expense)}</td></tr></table>')
      ..write('<script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
    return b.toString();
  }

  static final _m = DateFormat('LLLL', 'bg');
  static final _eur = NumberFormat('#,##0.00', 'bg');
  static String monthName(DateTime d) {
    final t = _m.format(d);
    return t[0].toUpperCase() + t.substring(1);
  }

  static String _u(double v) => v < 0 ? '<u>${_eur.format(v)} €</u>' : _eur.format(v);

  double get income => months.fold(0.0, (a, m) => a + m.$2);
  double get expense => months.fold(0.0, (a, m) => a + m.$3);
  String get fileName => '$bookTitle $year – $church';

  String html() {
    if (book != null) return _bookHtml();
    String esc(String s) => const HtmlEscape().convert(s);
    final b = StringBuffer()
      ..write('<!doctype html><html lang="bg"><head><meta charset="utf-8"><title>${esc(fileName)}</title><style>'
          'body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:24px;font-size:13px}'
          'h1{font-size:20px;margin:0}h2{font-size:15px;margin:2px 0 14px;font-weight:normal;color:#444}'
          'table{border-collapse:collapse;width:100%}th,td{border:1px solid #bbb;padding:6px 8px;text-align:right}'
          'th{background:#eef2f6}td:first-child,th:first-child{text-align:left}tr.t td{font-weight:bold;background:#f6f8fa}'
          '.neg{color:#b42318}@media print{body{margin:10mm}}</style></head><body>')
      ..write('<h1>Каса – $year г.</h1><h2>${esc(church)}</h2>')
      ..write('<table><tr><th>Месец</th><th>Приходи, €</th><th>Разходи, €</th><th>Разлика, €</th>'
          '<th>Салдо в брой, €</th>${hasBank ? '<th>Салдо в банка, €</th>' : ''}</tr>');
    for (final (m, i, e, c, bk) in months) {
      final d = i - e;
      b.write('<tr><td>${monthName(m)}</td><td>${_eur.format(i)}</td><td>${_eur.format(e)}</td>'
          '<td>${_u(d)}</td><td>${_u(c)}</td>'
          '${hasBank ? '<td>${_u(bk)}</td>' : ''}</tr>');
    }
    final d = income - expense;
    b
      ..write('<tr class="t"><td>Общо за годината</td><td>${_eur.format(income)}</td><td>${_eur.format(expense)}</td>'
          '<td>${_u(d)}</td><td></td>${hasBank ? '<td></td>' : ''}</tr>')
      ..write('</table><script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
    return b.toString();
  }

  Uint8List xlsx() => book != null
      ? simpleXlsx('$bookTitle $year', [
          (['$bookTitle – $year г.'], true),
          ([church], false),
          (<Object?>[], false),
          (['Месец', ...cats, 'Общо, €'], true),
          for (var i = 0; i < months.length; i++)
            ([monthName(months[i].$1), for (final c in cats) byCat[i][c], bookTotal(i)], false),
          (['Общо', for (final c in cats) byCat.fold<double>(0.0, (a, m) => a + (m[c] ?? 0)), book == CashBook.income ? income : expense], true),
        ], [14, for (final _ in cats) 14, 14])
      : simpleXlsx('Каса $year', [
        (['Каса – $year г.'], true),
        ([church], false),
        (<Object?>[], false),
        (['Месец', 'Приходи, €', 'Разходи, €', 'Разлика, €', 'Салдо в брой, €', if (hasBank) 'Салдо в банка, €'], true),
        for (final (m, i, e, c, bk) in months) ([monthName(m), i, e, i - e, c, if (hasBank) bk], false),
        (['Общо за годината', income, expense, income - expense], true),
      ], [18, 14, 14, 14, 16, 16]);
}

/// Прост .xlsx: редове (клетки + удебелен ли е), ширини на колоните.
Uint8List simpleXlsx(String sheetName, List<(List<Object?>, bool)> rows, List<double> widths) {
  String esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s).replaceAll('"', '&quot;');
  String col(int i) => i < 26 ? String.fromCharCode(65 + i) : String.fromCharCode(64 + i ~/ 26) + String.fromCharCode(65 + i % 26);
  final sheet = StringBuffer()
    ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><cols>');
  for (var i = 0; i < widths.length; i++) {
    sheet.write('<col min="${i + 1}" max="${i + 1}" width="${widths[i]}" customWidth="1"/>');
  }
  sheet.write('</cols><sheetData>');
  var r = 0;
  for (final (cells, bold) in rows) {
    r++;
    sheet.write('<row r="$r">');
    for (var i = 0; i < cells.length; i++) {
      final v = cells[i];
      if (v == null) continue;
      final ref = '${col(i)}$r';
      if (v is _Formula) {
        sheet.write('<c r="$ref"><f>${esc(v.f)}</f></c>');
      } else if (v is num) {
        sheet.write('<c r="$ref" s="${v < 0 ? (bold ? 5 : 6) : (bold ? 3 : 2)}"><v>$v</v></c>');
      } else if (v is DateTime) {
        final days = DateTime.utc(v.year, v.month, v.day).difference(DateTime.utc(1899, 12, 30)).inDays;
        sheet.write('<c r="$ref" s="4"><v>$days</v></c>');
      } else {
        sheet.write('<c r="$ref" t="inlineStr" s="${bold ? 1 : 0}"><is><t>${esc('$v')}</t></is></c>');
      }
    }
    sheet.write('</row>');
  }
  sheet.write('</sheetData></worksheet>');
  return _xlsxPackage(sheetName, sheet.toString());
}

Uint8List _xlsxPackage(String sheetName, String sheetXml) {
  String esc(String s) => const HtmlEscape(HtmlEscapeMode.element).convert(s).replaceAll('"', '&quot;');
  const styles = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
      '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
      '<numFmts count="1"><numFmt numFmtId="164" formatCode="dd.mm.yyyy"/></numFmts>'
      '<fonts count="4"><font><sz val="11"/><name val="Calibri"/></font><font><b/><sz val="11"/><name val="Calibri"/></font>'
        '<font><b/><u/><sz val="11"/><name val="Calibri"/></font><font><u/><sz val="11"/><name val="Calibri"/></font></fonts>'
      '<fills count="2"><fill><patternFill patternType="none"/></fill><fill><patternFill patternType="gray125"/></fill></fills>'
      '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
      '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
      '<cellXfs count="7">'
      '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
      '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
      '<xf numFmtId="4" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
      '<xf numFmtId="4" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
      '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
        '<xf numFmtId="4" fontId="2" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
        '<xf numFmtId="4" fontId="3" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>'
      '</cellXfs><cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>';
  final files = <String, String>{
    '[Content_Types].xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
        '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
        '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
        '</Types>',
    '_rels/.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
        '</Relationships>',
    'xl/workbook.xml': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
        '<sheets><sheet name="${esc(sheetName)}" sheetId="1" r:id="rId1"/></sheets></workbook>',
    'xl/_rels/workbook.xml.rels': '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
        '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
        '</Relationships>',
    'xl/styles.xml': styles,
    'xl/worksheets/sheet1.xml': sheetXml,
  };
  return storedZip({for (final f in files.entries) f.key: utf8.encode(f.value)});
}

// --------------------------------------------------------------- ZIP

final _crcTable = List<int>.generate(256, (n) {
  var c = n;
  for (var k = 0; k < 8; k++) {
    c = (c & 1) != 0 ? 0xEDB88320 ^ (c >>> 1) : c >>> 1;
  }
  return c;
});

int _crc32(List<int> data) {
  var c = 0xFFFFFFFF;
  for (final b in data) {
    c = _crcTable[(c ^ b) & 0xFF] ^ (c >>> 8);
  }
  return (c ^ 0xFFFFFFFF) & 0xFFFFFFFF;
}

/// ZIP без компресия (достатъчно за .xlsx – Excel го отваря нормално).
Uint8List storedZip(Map<String, List<int>> files) {
  final out = BytesBuilder();
  final central = BytesBuilder();
  void u16(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF]);
  void u32(BytesBuilder b, int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, (v >> 24) & 0xFF]);
  for (final f in files.entries) {
    final name = utf8.encode(f.key);
    final data = f.value;
    final crc = _crc32(data);
    final offset = out.length;
    u32(out, 0x04034b50);
    u16(out, 20);
    u16(out, 0x0800); // имената са UTF-8
    u16(out, 0); // без компресия
    u16(out, 0);
    u16(out, 0x21);
    u32(out, crc);
    u32(out, data.length);
    u32(out, data.length);
    u16(out, name.length);
    u16(out, 0);
    out.add(name);
    out.add(data);

    u32(central, 0x02014b50);
    u16(central, 20);
    u16(central, 20);
    u16(central, 0x0800);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0x21);
    u32(central, crc);
    u32(central, data.length);
    u32(central, data.length);
    u16(central, name.length);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u16(central, 0);
    u32(central, 0);
    u32(central, offset);
    central.add(name);
  }
  final cd = central.toBytes();
  final cdOffset = out.length;
  out.add(cd);
  u32(out, 0x06054b50);
  u16(out, 0);
  u16(out, 0);
  u16(out, files.length);
  u16(out, files.length);
  u32(out, cd.length);
  u32(out, cdOffset);
  u16(out, 0);
  return out.toBytes();
}

/// Приходът за един ден – по хората, които са го предали, и по видове.
/// За пангара: всяка вечер се отчита кой колко е предал.
class CashDayExport {
  final String church;
  final DateTime day;
  final List<CashEntry> rows;
  CashDayExport._(this.church, this.day, this.rows);

  factory CashDayExport(AppState s, String churchId, DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final rows = s
        .cashEntries(churchId)
        .where((e) =>
            e.isApproved && e.book == CashBook.income && e.date.year == d.year && e.date.month == d.month && e.date.day == d.day)
        .toList()
      ..sort((a, b) => a.ref.compareTo(b.ref));
    return CashDayExport._(s.churchName(churchId), d, rows);
  }

  static final _d = DateFormat('dd.MM.yyyy');
  static final _eur = NumberFormat('#,##0.00', 'bg');
  static const noName = 'Без посочен предал';

  String get fileName => 'Приход за ${_d.format(day)} – $church';
  double get total => rows.fold(0.0, (a, e) => a + e.amount);

  /// Предал → вид → сума (сторната са с минус и се приспадат).
  Map<String, Map<String, double>> get byPerson {
    final m = <String, Map<String, double>>{};
    for (final e in rows) {
      final who = e.handedBy.isEmpty ? noName : e.handedBy;
      final per = m.putIfAbsent(who, () => {});
      per[e.categoryLabel] = (per[e.categoryLabel] ?? 0) + e.amount;
    }
    final keys = m.keys.toList()
      ..sort((a, b) => a == noName ? 1 : b == noName ? -1 : a.compareTo(b));
    return {for (final k in keys) k: m[k]!};
  }

  String html() {
    String esc(String s) => const HtmlEscape().convert(s);
    final b = StringBuffer()
      ..write('<!doctype html><html lang="bg"><head><meta charset="utf-8">'
          '<title>${esc(fileName)}</title><style>'
          'body{font-family:Arial,Helvetica,sans-serif;color:#111;margin:24px;font-size:13px}'
          'h1{font-size:20px;margin:0}h2{font-size:15px;margin:2px 0 14px;font-weight:normal;color:#444}'
          'table{border-collapse:collapse;width:100%;margin-bottom:14px}th,td{border:1px solid #bbb;padding:5px 7px;text-align:left}'
          'th{background:#eef2f6}td.n{text-align:right;white-space:nowrap}tr.t td{font-weight:bold;background:#f6f8fa}'
          '@media print{body{margin:10mm}}</style></head><body>')
      ..write('<h1>Приход за ${_d.format(day)}</h1><h2>${esc(church)}</h2>')
      ..write('<table><tr><th>Предал</th><th>Вид</th><th>Сума, €</th></tr>');
    if (rows.isEmpty) b.write('<tr><td colspan="3">Няма приход за деня.</td></tr>');
    for (final MapEntry(key: who, value: cats) in byPerson.entries) {
      var first = true;
      for (final c in cats.entries) {
        b.write('<tr><td>${first ? esc(who) : ''}</td><td>${esc(c.key)}</td><td class="n">${_eur.format(c.value)}</td></tr>');
        first = false;
      }
      final sum = cats.values.fold(0.0, (a, v) => a + v);
      b.write('<tr class="t"><td colspan="2">Общо ${esc(who)}</td><td class="n">${_eur.format(sum)}</td></tr>');
    }
    b
      ..write('<tr class="t"><td colspan="2">Общо за деня</td><td class="n">${_eur.format(total)} €</td></tr></table>')
      ..write('<table><tr><th>№</th><th>Предал</th><th>Вид</th><th>Бележка</th><th>Сума, €</th></tr>');
    for (final e in rows) {
      b.write('<tr><td>${esc(e.ref)}</td><td>${esc(e.handedBy)}</td><td>${esc(e.categoryLabel)}</td>'
          '<td>${esc(e.note)}</td><td class="n">${_eur.format(e.amount)}</td></tr>');
    }
    b.write('</table><script>window.onload=function(){setTimeout(function(){window.print()},300)}</script></body></html>');
    return b.toString();
  }
}
