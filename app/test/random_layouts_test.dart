import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/statement.dart';

import 'layouts_test.dart' show Page, money;

/// Thousands of made-up statements, each with its own mix of columns, titles,
/// signs and order. A line may be left open for you to decide, but it must
/// never be sure of the wrong direction, or lose a payment without saying so.
void main() {
  const shops = ['SHARMA DHABA', 'HOSTEL CANTEEN', 'RAHUL KUMAR', 'DMART READY', 'PIZZA POINT', 'METRO CARD', 'SURESH PATEL'];
  const outTitles = ['Debit', 'Withdrawal', 'Withdrawals', 'Withdrawal Amt.', 'Debit Amount', 'Money Out', 'Paid Out', 'Dr', 'Dr Amount', 'Debit (Rs)'];
  const inTitles = ['Credit', 'Deposit', 'Deposits', 'Deposit Amt.', 'Credit Amount', 'Money In', 'Paid In', 'Cr', 'Cr Amount', 'Credit (Rs)'];

  ({Statement s, List<int> want, String how}) one(int seed) {
    final r = Random(seed);
    final n = 1 + r.nextInt(12), newest = r.nextInt(4) == 0, balance = r.nextInt(5) > 1, owing = r.nextInt(6) == 0;
    final style = r.nextInt(5); // 0-1 two columns, 2 a sign, 3 a type column, 4 only money in is marked
    final titleAlign = r.nextInt(3), numberAlign = r.nextInt(3) == 0 ? titleAlign : 1; // 0 left, 1 right, 2 middle
    final swapped = r.nextInt(4) == 0, words = r.nextInt(3), whole = r.nextInt(6) == 0;
    final width = 75.0 + r.nextInt(25);
    var total = 200000 + r.nextInt(5000000);
    final rows = <({int day, String text, int amount, int balance})>[];
    var day = 1;
    for (var i = 0; i < n; i++) {
      day += r.nextInt(3);
      final up = r.nextInt(4) == 0;
      final a = (up ? 1 : -1) * (whole ? 100 * (1 + r.nextInt(900)) : 100 + r.nextInt(r.nextBool() ? 90000 : 900000));
      if (!owing && total + a < 0) continue;
      total += owing ? -a : a;
      if (total < 0) {
        total += a;
        continue;
      }
      final shop = shops[r.nextInt(shops.length)], ref = 633512360000 + r.nextInt(9999);
      rows.add((day: min(day, 28), text: words == 0 ? 'UPI/$ref/$shop' : words == 1 ? 'UPI/${up ? 'CR' : 'DR'}/$ref/$shop' : 'UPI-$shop-$ref', amount: a, balance: total));
    }

    final p = Page()
      ..at(30, owing ? 'CREDIT CARD STATEMENT' : 'SOME BANK')
      ..next()
      ..at(30, 'Account No : 50100123454321')
      ..next(30);
    final c1 = 290.0, c2 = c1 + width, c3 = c2 + width;
    void cell(double x, String t, int align) => switch (align) { 0 => p.at(x, t), 1 => p.at(x + width - 12, t, right: true), _ => p.at(x + (width - 12) / 2 - t.length * 2, t) };
    final k = r.nextInt(outTitles.length);
    p..at(30, 'Date')..at(90, r.nextBool() ? 'Particulars' : 'Transaction Details');
    if (style < 2) {
      cell(swapped ? c2 : c1, outTitles[k], titleAlign);
      cell(swapped ? c1 : c2, inTitles[k], titleAlign);
    } else {
      if (style == 3) cell(c1, 'Type', 0);
      cell(c2, 'Amount', titleAlign);
    }
    if (balance) cell(c3, 'Balance', titleAlign);
    p.next(18);
    for (final l in newest ? rows.reversed : rows) {
      p..at(30, '${'${l.day}'.padLeft(2, '0')}/12/2026')..at(90, l.text);
      final out = l.amount < 0;
      switch (style) {
        case 0 || 1:
          cell(out != swapped ? c1 : c2, money(l.amount), numberAlign);
          if (style == 1) cell(out != swapped ? c2 : c1, '-', numberAlign);
        case 2:
          cell(c2, '${out ? '-' : '+'}${money(l.amount)}', numberAlign);
        case 3:
          cell(c1, out ? 'DR' : 'CR', 0);
          cell(c2, money(l.amount), numberAlign);
        case 4:
          cell(c2, '${money(l.amount)}${out ? '' : ' Cr'}', numberAlign);
      }
      if (balance) cell(c3, money(l.balance), numberAlign);
      p.next();
    }
    return (
      s: readStatement(p.words),
      want: [for (final l in rows) l.amount],
      how: 'seed $seed: style $style, titles $titleAlign, numbers $numberAlign, balance $balance, owing $owing, newest $newest, swapped $swapped, words $words, $n lines, wide $width',
    );
  }

  test('never sure of the wrong direction', () {
    var lines = 0, open = 0, clean = 0;
    final bad = <String>[], unclear = <String>[];
    const runs = 4000;
    for (var seed = 0; seed < runs; seed++) {
      final (:s, :want, :how) = one(seed);
      if (want.isEmpty) continue;
      final got = [for (final r in s.rows) r.debit ? -r.amount : r.amount];
      lines += want.length;
      open += s.unsure;
      if (got.length != want.length) {
        if (s.unread == 0) bad.add('$how\n  lost: $want\n   got: $got');
        continue;
      }
      if (s.unsure > 0) unclear.add(how);
      // Nothing tells the order when they're all from one day.
      if (s.rows.every((r) => r.date == s.rows.first.date) && s.rows.every((r) => r.sure)) {
        got.sort();
        want.sort();
      }
      final wrong = [for (var i = 0; i < got.length; i++) if (got[i] != want[i] && s.rows[i].sure) i];
      if (wrong.isNotEmpty) bad.add('$how\n  want: $want\n   got: $got\n  sure: ${[for (final r in s.rows) r.sure ? 1 : 0]} addsUp ${s.addsUp}');
      if (s.unsure == 0 && wrong.isEmpty) clean++;
    }
    // ignore: avoid_print
    print('$lines lines, $open left open, $clean of $runs statements fully read, ${bad.length} bad');
    // ignore: avoid_print
    if (const bool.fromEnvironment('show')) print(unclear.take(40).join('\n'));
    expect(bad, isEmpty, reason: bad.take(6).join('\n'));
  });
}
