import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/receipt_parser.dart';
import 'package:karmify/data/models.dart';
import 'package:karmify/ui/receipt_intake.dart';

void main() {
  final now = DateTime(2026, 12, 26, 14);
  PendingPayment p(String payee, String vpa, int minute) =>
      PendingPayment(2000, 'x', payee, vpa, DateTime(2026, 12, 26, 13, minute));
  final canteen = p('Canteen', 'canteen@okaxis', 10);
  final juice = p('Juice', 'juice@ybl', 40);
  PendingPayment? find(Receipt r, [List<PendingPayment>? w]) => findFor(r, const [], w ?? [juice, canteen], now)?.waiting;

  test('who was paid decides between two of the same amount', () {
    expect(find(const Receipt(amount: 2000, amountSure: true, vpa: 'canteen@okaxis')), canteen);
    expect(find(const Receipt(amount: 2000, amountSure: true, payee: 'CANTEEN')), canteen);
  });

  test('then the time does', () {
    expect(find(Receipt(amount: 2000, amountSure: true, at: DateTime(2026, 12, 26, 13, 12))), canteen);
    expect(find(const Receipt(amount: 2000, amountSure: true)), juice); // the latest
  });

  test('another payment of the same amount is left alone', () {
    final r = Receipt(amount: 2000, amountSure: true, vpa: 'stranger@upi', at: DateTime(2026, 12, 26, 11));
    expect(find(r, [canteen]), isNull);
  });

  test('your own UPI ID on the receipt does not hide the match', () {
    final r = Receipt(amount: 2000, amountSure: true, vpa: 'me@okicici', at: DateTime(2026, 12, 26, 13, 11));
    expect(find(r, [canteen]), canteen);
  });

  test('a different amount never matches', () => expect(find(const Receipt(amount: 2100, amountSure: true, payee: 'Canteen')), isNull));

  group('a payment you already have', () {
    Txn t(String payee, String vpa, int minute, {String source = 'pin', String? ref}) => Txn(
        id: minute, at: DateTime(2026, 12, 26, 13, minute), amount: 2000, isDebit: true, source: source, counterparty: payee, vpa: vpa,
        via: 'GPay', reference: ref);

    ReceiptMatch? of(Receipt r, List<Txn> have, [List<PendingPayment> waiting = const []]) => findFor(r, have, waiting, now);
    Receipt at(int minute, {String? payee, String? ref}) =>
        Receipt(amount: 2000, amountSure: true, payee: payee, reference: ref, at: DateTime(2026, 12, 26, 13, minute));

    test('saved from the PIN is found under the bank\'s name, but asked about', () {
      final saved = t('Sharma Dhaba', 'shop@okaxis', 10);
      final m = of(const Receipt(amount: 2000, amountSure: true, payee: 'RAMESH KUMAR'), [saved]);
      expect((m?.txn, m?.sure), (saved, false));
      expect(of(at(12, payee: 'Sharma Dhaba'), [saved])?.sure, true);
    });

    test('one you confirmed yourself needs the time to fit', () {
      final saved = t('Sharma Dhaba', 'shop@okaxis', 10, source: 'manual');
      expect(of(const Receipt(amount: 2000, amountSure: true, payee: 'RAMESH KUMAR'), [saved]), isNull);
      expect(of(at(12, payee: 'RAMESH KUMAR'), [saved])?.sure, false);
    });

    test('hours apart it is another payment', () {
      final r = Receipt(amount: 2000, amountSure: true, payee: 'Shop B', reference: '435911802276', at: DateTime(2026, 12, 26, 9));
      expect(of(r, [t('Shop A', 'a@upi', 10)], [canteen]), isNull);
    });

    test('a date without a time only rules out other days', () {
      Receipt on(int day) => Receipt(amount: 2000, amountSure: true, payee: 'Canteen', timed: false, at: DateTime(2026, 12, day, 12));
      expect(of(on(26), const [], [canteen])?.waiting, canteen);
      expect(of(on(25), const [], [canteen]), isNull);
    });

    test('of two tries, it belongs to the last one before it', () {
      final retry = t('Canteen', 'canteen@okaxis', 14);
      expect(of(at(13, payee: 'Canteen'), [retry], [canteen])?.waiting, canteen); // took 3 minutes
      expect(of(at(14, payee: 'Canteen'), [retry], [canteen])?.txn, retry);
    });

    test('is found by its reference', () {
      final saved = t('A', 'a@upi', 10, source: 'app', ref: '435911802276');
      expect(of(const Receipt(amount: 2000, amountSure: true, reference: '435911802276'), [saved])?.txn, saved);
      expect(of(const Receipt(amount: 2000, amountSure: true, reference: '435911800000', payee: 'A'), [saved]), isNull);
    });
  });
}
