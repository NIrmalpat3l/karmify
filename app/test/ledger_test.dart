import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/ledger.dart';
import 'package:karmify/data/models.dart';

void main() {
  final now = DateTime(2026, 12, 20);
  const bank = Account(id: 1, name: 'HDFC', kind: AccountKind.bank, opening: 1000000);
  const cash = Account(id: 2, name: 'Cash', kind: AccountKind.cash, opening: 50000);
  const card = Account(id: 3, name: 'Card', kind: AccountKind.card, opening: -200000);

  Txn pay(int account, int amount, {DateTime? at}) =>
      Txn(at: at ?? now, amount: amount, isDebit: true, source: 'manual', accountId: account);

  test('opening balance with no transactions', () {
    expect(accountBalances([bank, cash, card], []), {1: 1000000, 2: 50000, 3: -200000});
  });

  test('payments reduce, income adds', () {
    final b = accountBalances([bank], [
      pay(1, 30000),
      Txn(at: now, amount: 500000, isDebit: false, source: 'manual', kind: TxnKind.income, accountId: 1),
    ]);
    expect(b[1], 1000000 - 30000 + 500000);
  });

  test('transfer moves money without changing the total', () {
    final txns = [Txn(at: now, amount: 200000, isDebit: true, source: 'manual', kind: TxnKind.transfer, accountId: 1, toAccountId: 2)];
    final b = accountBalances([bank, cash], txns);
    expect(b[1], 800000);
    expect(b[2], 250000);
    expect(b.values.reduce((a, v) => a + v), 1050000);
  });

  test('paying a card bill clears what is due', () {
    final b = accountBalances([bank, card], [
      pay(3, 50000),
      Txn(at: now, amount: 250000, isDebit: true, source: 'manual', kind: TxnKind.transfer, accountId: 1, toAccountId: 3),
    ]);
    expect(b[3], 0);
    expect(b[1], 750000);
  });

  test('transactions without an account or for unknown accounts are ignored', () {
    final b = accountBalances([bank], [
      Txn(at: now, amount: 999, isDebit: true, source: 'manual'),
      pay(42, 999),
    ]);
    expect(b, {1: 1000000});
  });

  test('monthly flow counts transfers on both sides, only this month', () {
    final txns = [
      pay(1, 10000),
      pay(1, 70000, at: DateTime(2026, 11, 30)),
      Txn(at: now, amount: 20000, isDebit: true, source: 'manual', kind: TxnKind.transfer, accountId: 1, toAccountId: 2),
      Txn(at: now, amount: 5000, isDebit: false, source: 'manual', kind: TxnKind.income, accountId: 1),
    ];
    expect(accountFlow(1, txns, now), (inflow: 5000, outflow: 30000));
    expect(accountFlow(2, txns, now), (inflow: 20000, outflow: 0));
  });

  test('rows round-trip through the database format', () {
    final t = Txn(at: now, amount: 100, isDebit: true, source: 'manual', kind: TxnKind.transfer, accountId: 1, toAccountId: 2, note: 'ATM');
    final back = Txn.fromRow(t.toRow()..['id'] = 7);
    expect(back.kind, TxnKind.transfer);
    expect(back.accountId, 1);
    expect(back.toAccountId, 2);
    expect(back.withAccount(null).accountId, isNull);
    expect(Account.fromRow(card.toRow()).opening, -200000);
    // Rows written before accounts existed have no kind: credits become income.
    final old = t.toRow()..remove('kind')..['debit'] = 0;
    expect(Txn.fromRow(old).kind, TxnKind.income);
  });
}
