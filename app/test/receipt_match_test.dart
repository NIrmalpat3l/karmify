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
  PendingPayment? find(Receipt r, [List<PendingPayment>? w]) => waitingFor(r, w ?? [juice, canteen], now);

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

    test('saved from the PIN is found under the bank\'s name for it', () {
      final saved = t('Sharma Dhaba', 'shop@okaxis', 10);
      const r = Receipt(amount: 2000, amountSure: true, payee: 'RAMESH KUMAR');
      expect(savedFor(r, [saved], now), saved);
      expect(savedFor(r, [t('Sharma Dhaba', 'shop@okaxis', 10, source: 'manual')], now), isNull);
    });

    test('is found by its reference', () {
      final saved = t('A', 'a@upi', 10, source: 'app', ref: '435911802276');
      expect(savedFor(const Receipt(amount: 2000, amountSure: true, reference: '435911802276'), [saved], now), saved);
      expect(savedFor(const Receipt(amount: 2000, amountSure: true, reference: '435911800000', payee: 'A'), [saved], now), isNull);
    });
  });
}
