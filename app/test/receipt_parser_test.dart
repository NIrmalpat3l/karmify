import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/receipt_parser.dart';

final now = DateTime(2026, 12, 25, 20, 0);

/// Lines top to bottom; a height is given only where size matters.
Receipt read(List<(String, double)> rows) => parseReceipt([
      for (final (i, r) in rows.indexed) ReceiptLine(r.$1, top: i * 60.0, height: r.$2),
    ], now: now);

void main() {
  // The layout of a real super.money receipt, with made-up name and numbers.
  List<(String, double)> superMoney({String amount = '₹50', String status = 'Payment Failed'}) => [
        ('19:47', 24),
        ('Ramesh Kumar', 26),
        ('ramesh.k2406.hp-4@...', 20),
        ('Help', 24),
        (amount, 70),
        (status, 20),
        ('December 25 at 2:24 PM', 20),
        ('Uh-oh! UPI system is facing some', 22),
        ('technical issue. Please try again after', 22),
        ('and max 72 hours. Check source A/c', 22),
        ('statement for refund.', 22),
        ('UPI Reference ID', 20),
        ('672500001234', 24),
        ('Payment method', 20),
        ('SBI 1150', 24),
        ('Check balance', 24),
        ('View more', 24),
        ('Past Transactions', 30),
        ("December '26", 22),
        ('You Sent', 24),
        ('₹50', 26),
      ];

  group('super.money', () {
    test('a failed payment is read as failed', () {
      final r = read(superMoney());
      expect(r.status, ReceiptStatus.failed);
      expect(r.amount, 5000);
      expect(r.amountSure, isTrue);
      expect(r.payee, 'Ramesh Kumar');
      expect(r.vpa, isNull, reason: 'the ID is cut short on screen');
      expect(r.reference, '672500001234');
      expect(r.last4, '1150');
      expect(r.at, DateTime(2026, 12, 25, 14, 24));
    });

    test('a successful one is paid', () => expect(read(superMoney(status: 'Payment Successful')).status, ReceiptStatus.paid));

    test('₹ misread as a digit: small ₹50 below corrects it, still flagged', () {
      final r = read(superMoney(amount: '750'));
      expect(r.amount, 5000);
      expect(r.amountSure, isFalse);
    });

    test('₹ misread as a letter', () {
      final r = read(superMoney(amount: 'F1,250.50'));
      expect(r.amount, 125050);
      expect(r.amountSure, isFalse);
    });
  });

  test('GPay: your own name and ID are not taken for the payee', () {
    final r = read([
      ('To RAHUL SHARMA', 30),
      ('₹1,234.50', 80),
      ('Completed', 24),
      ('24 Dec 2026, 9:05 pm', 22),
      ('HDFC Bank 4321', 24),
      ('UPI transaction ID', 20),
      ('435911802276', 20),
      ('To: RAHUL SHARMA', 20),
      ('Google Pay • rahul.s@okicici', 20),
      ('From: NIRMAL PATEL (HDFC Bank)', 20),
      ('Google Pay • me@okhdfcbank', 20),
    ]);
    expect(r.status, ReceiptStatus.paid);
    expect(r.amount, 123450);
    expect(r.payee, 'RAHUL SHARMA');
    expect(r.vpa, 'rahul.s@okicici');
    expect(r.reference, '435911802276');
    expect(r.last4, '4321');
    expect(r.at, DateTime(2026, 12, 24, 21, 5));
  });

  test('PhonePe: name under "Paid to", time before date', () {
    final r = read([
      ('Transaction Successful', 28),
      ('02:24 PM on 20 Dec 2026', 20),
      ('Paid to', 20),
      ('Sharma Dhaba', 26),
      ('sharmadhaba@ybl', 20),
      ('₹340', 40),
      ('Transaction ID', 20),
      ('T2612201424001234567890', 20),
      ('Debited from', 20),
      ('XXXXXX0917', 22),
      ('UTR: 672519887766', 20),
    ]);
    expect(r.status, ReceiptStatus.paid);
    expect(r.payee, 'Sharma Dhaba');
    expect(r.vpa, 'sharmadhaba@ybl');
    expect(r.amount, 34000);
    expect(r.last4, '0917');
    expect(r.reference, '672519887766');
    expect(r.at, DateTime(2026, 12, 20, 14, 24));
  });

  test('PhonePe: "Transaction Failed" beats a nearer "Paid to"', () {
    expect(read([('Transaction Failed', 28), ('x', 20), ('Paid to', 20), ('₹340', 40)]).status, ReceiptStatus.failed);
  });

  test('money received', () {
    expect(read([('Transaction Successful', 28), ('Received from', 20), ('Amit', 24), ('₹200', 40)]).status, ReceiptStatus.received);
  });

  test('cashback and balance are not the amount', () {
    expect(read([('You won ₹500 cashback', 90), ('₹60', 60), ('Paid', 20), ('Balance ₹9,000', 80)]).amount, 6000);
  });

  test('phone numbers and support emails are ignored', () {
    final r = read([('To Priya', 24), ('+91 98765 43210', 20), ('₹10', 60), ('help support@paytm.com', 18)]);
    expect(r.reference, isNull);
    expect(r.vpa, isNull);
    expect(r.payee, 'Priya');
  });

  test('shared as plain text', () {
    final r = read([('You paid Rs. 75.50 to chai@ybl', 0), ('UPI Ref No 435812345678', 0)]);
    expect(r.amount, 7550);
    expect(r.vpa, 'chai@ybl');
    expect(r.reference, '435812345678');
    expect(r.status, ReceiptStatus.paid);
  });

  test('a December receipt opened in January was last year', () {
    final r = parseReceipt(const [ReceiptLine('₹50'), ReceiptLine('December 25 at 2:24 PM', top: 9)], now: DateTime(2027, 1, 3));
    expect(r.at, DateTime(2026, 12, 25, 14, 24));
  });

  test('an unrelated picture is empty', () {
    expect(read([('Happy birthday!', 40), ('See you at 8', 20)]).isEmpty, isTrue);
  });

  test('matching a waiting payment', () {
    expect(const Receipt(amount: 5000, amountSure: true).matchesAmount(5000), isTrue);
    expect(const Receipt(amount: 75000).matchesAmount(5000), isTrue);
    expect(const Receipt(amount: 75000, amountSure: true).matchesAmount(5000), isFalse);
  });
}
