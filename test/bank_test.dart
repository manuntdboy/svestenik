import 'package:flutter_test/flutter_test.dart';
import 'package:kairos/data/models.dart';

// Сметките за банковото извлечение – същият пример като в теста на базата
// (cash_bank_statement): начално салдо 1350, внесени 3000, изтеглени 500.
CashEntry _e(String id, CashBook book, double amount, DateTime d,
        {String account = 'cash', String? direction, String status = 'approved', String? reverses, String? reversedBy}) =>
    CashEntry(
      id: id,
      churchId: 'c',
      book: book,
      amount: amount,
      account: account,
      direction: direction,
      category: 'x',
      date: d,
      createdBy: 'u',
      createdAt: d,
      status: status,
      reverses: reverses,
      reversedBy: reversedBy,
    );

void main() {
  final m1 = DateTime(2026, 9); // месецът на началното салдо
  final m2 = DateTime(2026, 10);
  final base = [
    _e('o', CashBook.opening, 1350, DateTime(2026, 9, 5), account: 'bank'),
    _e('cashop', CashBook.opening, 900, DateTime(2026, 9, 5)), // брой – не влияе на банката
    _e('t1', CashBook.transfer, 3000, DateTime(2026, 10, 12), direction: 'to_bank'),
    _e('t2', CashBook.transfer, 500, DateTime(2026, 10, 25), direction: 'from_bank'),
  ];

  test('месецът на началното салдо', () {
    expect(bankOpeningMonth(base), m1);
    expect(bankBalanceAt(base, monthEnd(m1)), 1350);
  });

  test('пример на счетоводителя: 5000 / 750 → 2000 / 250', () {
    final (i, o) = bankRecordedInMonth(base, m2);
    expect(i, 3000);
    expect(o, 500);
    expect(5000 - i, 2000);
    expect(750 - o, 250);
    expect(bankBalanceAt(base, monthEnd(m2)) + 2000 - 250, 5600);
  });

  test('сторнираната двойка не се брои, дори сторното да е по-късно', () {
    final withRev = [
      ...base,
      _e('x', CashBook.income, 2000, DateTime(2026, 10, 31), account: 'bank', reversedBy: 'rx'),
      _e('rx', CashBook.income, -2000, DateTime(2026, 12, 1), account: 'bank', reverses: 'x'),
    ];
    expect(bankRecordedInMonth(withRev, m2), (3000.0, 500.0));
    expect(bankBalanceAt(withRev, DateTime(2026, 12, 31)), 3850);
  });

  test('чакащ запис по банката до края на месеца спира извлечението', () {
    expect(bankPendingUntil(base, m2), isFalse);
    final p = [...base, _e('p', CashBook.expense, 40, DateTime(2026, 10, 3), account: 'bank', status: 'pending')];
    expect(bankPendingUntil(p, m2), isTrue);
    final later = [...base, _e('q', CashBook.expense, 40, DateTime(2026, 11, 3), account: 'bank', status: 'pending')];
    expect(bankPendingUntil(later, m2), isFalse);
    final cashOnly = [...base, _e('r', CashBook.expense, 40, DateTime(2026, 10, 3), status: 'pending')];
    expect(bankPendingUntil(cashOnly, m2), isFalse);
  });
}
