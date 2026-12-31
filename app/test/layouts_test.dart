import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/statement.dart';

/// The same payments printed the way different banks and apps do. What went out
/// must never come back as money in.
const pays = [
  ('01', 'UPI/633512360001/SHARMA DHABA/dinner', -45000),
  ('02', 'UPI/633512360002/HOSTEL CANTEEN/chai', -6000),
  ('03', 'UPI/633512360003/RAHUL KUMAR/share', 15000),
  ('05', 'NEFT/SBIN326339/SURESH PATEL', 800000),
  ('06', 'UPI/633512360004/PIZZA POINT/pizza', -96000),
  ('08', 'UPI/633512360005/DMART READY/groceries', -124050),
  ('09', 'UPI/633512360006/METRO/card', -20000),
];
const start = 1000000;

String money(int p) {
  final s = '${p.abs() ~/ 100}', d = (p.abs() % 100).toString().padLeft(2, '0');
  if (s.length <= 3) return '$s.$d';
  final head = s.substring(0, s.length - 3).replaceAllMapped(RegExp(r'(\d)(?=(\d\d)+$)'), (m) => '${m[1]},');
  return '$head,${s.substring(s.length - 3)}.$d';
}

/// A page being filled, with text 4 wide per letter.
class Page {
  final words = <Word>[];
  double y = 40;
  void at(double x, String t, {bool right = false}) {
    var left = right ? x - t.length * 4 : x;
    for (final w in t.split(' ')) {
      if (w.isNotEmpty) words.add(Word(w, left: left, right: left + w.length * 4, top: y, bottom: y + 8));
      left += (w.length + 1) * 4;
    }
  }

  void next([double by = 14]) => y += by;
}

typedef Line = ({String day, String text, int amount, int balance});

List<Line> ledger({bool owing = false}) {
  var b = start;
  return [for (final (d, t, a) in pays) (day: d, text: t, amount: a, balance: b += owing ? -a : a)];
}

Statement make(void Function(Page p) head, void Function(Page p, Line l) row, {bool newestFirst = false, bool owing = false, List<String> title = const ['SOME BANK']}) {
  final p = Page();
  for (final t in title) {
    p.at(30, t);
    p.next();
  }
  p.next();
  head(p);
  p.next();
  final rows = ledger(owing: owing);
  for (final l in newestFirst ? rows.reversed : rows) {
    row(p, l);
    p.next();
  }
  return readStatement(p.words);
}

void main() {
  test('a savings account that mentions credit cards is not one', () {
    Statement of(bool balance, List<String> title) => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(300, 'Debit')..at(390, 'Credit');
          if (balance) p.at(480, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, '${l.text} CREDIT CARD')..at(l.amount < 0 ? 340 : 430, money(l.amount), right: true);
          if (balance) p.at(530, money(l.balance), right: true);
        }, title: title);
    expect(of(true, ['SOME BANK', 'Credit card outstanding 1,200.00']).card, isFalse);
    expect(of(true, ['SOME BANK', 'Credit card outstanding 1,200.00']).addsUp, isTrue);
    expect(of(false, ['SOME BANK', 'Savings account', 'Get a credit card today']).card, isFalse);
    expect(of(false, ['SOME BANK']).card, isFalse);
    expect(of(false, ['SOME BANK Credit Card Statement']).card, isTrue);
  });

  final all = <String, Statement Function()>{
    'titles left, numbers right, no balance': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(330, 'Debit')..at(430, 'Credit');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(l.amount < 0 ? 420 : 520, money(l.amount), right: true);
        }),
    'titles left, numbers right, with balance': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(300, 'Debit')..at(390, 'Credit')..at(480, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(l.amount < 0 ? 385 : 475, money(l.amount), right: true)..at(560, money(l.balance), right: true);
        }),
    'credit before debit': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(330, 'Deposits')..at(430, 'Withdrawals')..at(520, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(l.amount < 0 ? 475 : 380, money(l.amount), right: true)..at(570, money(l.balance), right: true);
        }),
    'money out, money in': () => make((p) {
          p..at(30, 'Date')..at(100, 'Description')..at(330, 'Money out')..at(430, 'Money in');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(l.amount < 0 ? 380 : 480, money(l.amount), right: true);
        }),
    'one amount, type column before it': () => make((p) {
          p..at(30, 'Date')..at(100, 'Description')..at(330, 'Type')..at(400, 'Amount')..at(500, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(330, l.amount < 0 ? 'DR' : 'CR')..at(450, money(l.amount), right: true)..at(560, money(l.balance), right: true);
        }),
    'type column, no balance': () => make((p) {
          p..at(30, 'Date')..at(100, 'Description')..at(330, 'Type')..at(400, 'Amount');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(330, l.amount < 0 ? 'Debit' : 'Credit')..at(450, money(l.amount), right: true);
        }),
    'type column after the balance': () => make((p) {
          p..at(30, 'Date')..at(100, 'Description')..at(330, 'Amount')..at(430, 'Balance')..at(500, 'Dr/Cr');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(380, money(l.amount), right: true)..at(480, money(l.balance), right: true)..at(500, l.amount < 0 ? 'DR' : 'CR');
        }),
    'minus sign from typography': () => make((p) {
          p..at(30, 'Date')..at(100, 'Description')..at(400, 'Amount');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(450, '${l.amount < 0 ? '\u2212' : '+'}${money(l.amount)}', right: true);
        }),
    'only money in is marked': () => make((p) {
          p..at(30, 'Date')..at(100, 'Transaction Details')..at(400, 'Amount');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(450, '${money(l.amount)}${l.amount < 0 ? '' : ' Cr'}', right: false);
        }),
    'newest first': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(330, 'Amount')..at(430, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(380, money(l.amount), right: true)..at(480, money(l.balance), right: true);
        }, newestFirst: true),
    'what you owe goes up when you spend': () => make((p) {
          p..at(30, 'Date')..at(100, 'Transaction Details')..at(330, 'Amount')..at(430, 'Outstanding');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(380, money(l.amount), right: true)..at(490, money(l.balance), right: true);
        }, owing: true, title: ['Credit card statement', 'Total amount due 1,234.00']),
    'a card that ends up paid too much': () => make((p) {
          p..at(30, 'Date')..at(100, 'Transaction Details')..at(330, 'Amount')..at(430, 'Outstanding');
        }, (p, l) {
          final left = l.balance - start + 500000;
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(380, money(l.amount), right: true)..at(490, '${money(left)}${left < 0 ? ' Cr' : ''}', right: true);
        }, owing: true, title: ['Credit card statement', 'Total amount due 1,234.00']),
    'what you owe, with columns': () => make((p) {
          p..at(30, 'Date')..at(100, 'Transaction Details')..at(300, 'Debit')..at(390, 'Credit')..at(480, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(l.amount < 0 ? 340 : 430, money(l.amount), right: true)..at(530, money(l.balance), right: true);
        }, owing: true, title: ['Pay later statement']),
    'balance before the amounts': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(300, 'Balance')..at(390, 'Debit')..at(480, 'Credit');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(340, money(l.balance), right: true)..at(l.amount < 0 ? 430 : 520, money(l.amount), right: true);
        }),
    'zeros in the empty column': () => make((p) {
          p..at(30, 'Date')..at(100, 'Particulars')..at(300, 'Withdrawal')..at(390, 'Deposit')..at(480, 'Balance');
        }, (p, l) {
          p..at(30, '${l.day}/12/2026')..at(100, l.text)..at(340, l.amount < 0 ? money(l.amount) : '0.00', right: true)..at(430, l.amount > 0 ? money(l.amount) : '0.00', right: true)..at(530, money(l.balance), right: true);
        }),
  };
  final want = [for (final (_, _, a) in pays) a].join(' ');
  for (final e in all.entries) {
    test(e.key, () {
      final s = e.value();
      final got = [for (final r in s.rows) r.debit ? -r.amount : r.amount].join(' ');
      expect(got, want, reason: 'unread ${s.unread}, wrong ${s.wrong}, addsUp ${s.addsUp}');
    });
  }
}
