import '../data/models.dart';
import 'money.dart';

/// Current balance of every account: what you started with, plus money in,
/// minus money out, with transfers moving money between them.
Map<int, Paise> accountBalances(Iterable<Account> accounts, Iterable<Txn> txns) {
  final b = <int, Paise>{for (final a in accounts) a.id!: a.opening};
  void add(int? id, Paise v) {
    if (id != null && b.containsKey(id)) b[id] = b[id]! + v;
  }

  for (final t in txns) {
    switch (t.kind) {
      case TxnKind.payment:
        add(t.accountId, t.isDebit ? -t.amount : t.amount);
      case TxnKind.income:
        add(t.accountId, t.amount);
      case TxnKind.transfer:
        add(t.accountId, -t.amount);
        add(t.toAccountId, t.amount);
    }
  }
  return b;
}

/// Money in and out of one account during a month. Transfers count on both
/// sides, since money really moved in or out of that account.
({Paise inflow, Paise outflow}) accountFlow(int accountId, Iterable<Txn> txns, DateTime month) {
  var inflow = 0, outflow = 0;
  for (final t in txns) {
    if (t.at.year != month.year || t.at.month != month.month) continue;
    final out = (t.accountId == accountId && (t.isTransfer || (t.isPayment && t.isDebit)));
    final into = (t.isTransfer && t.toAccountId == accountId) || (t.accountId == accountId && (t.isIncome || (t.isPayment && !t.isDebit)));
    if (out) outflow += t.amount;
    if (into) inflow += t.amount;
  }
  return (inflow: inflow, outflow: outflow);
}
