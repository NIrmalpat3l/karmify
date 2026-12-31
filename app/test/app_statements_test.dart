import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/narration.dart';
import 'package:karmify/core/statement.dart';

import 'layouts_test.dart' show Page;

/// Statements from UPI apps, with their columns where the apps put them. All
/// names and numbers are made up.
Statement googlePay() {
  final p = Page()
    ..at(30, 'Transaction statement')
    ..next()
    ..at(30, '9000000000, someone@example.com')
    ..next(30)
    ..at(30, 'Transaction statement period')
    ..at(300, 'Sent')
    ..at(420, 'Received')
    ..next()
    ..at(30, '01 September 2026 - 30 September 2026')
    ..at(300, '₹1,690.50')
    ..at(420, '₹30,150')
    ..next(30)
    ..at(30, 'Date & time')
    ..at(130, 'Transaction details')
    ..at(500, 'Amount')
    ..next(20);
  void row(String day, String time, String who, String id, String account, String amount) {
    p..at(30, '$day Sep, 2026')..at(130, who)..at(540, amount, right: true)..next(12);
    p..at(30, time)..at(130, 'UPI Transaction ID: $id')..next(12);
    p..at(130, account)..next(24);
  }

  row('01', '10:20 PM', 'Paid to SHARMA DHABA', '633512360001', 'Paid by HDFC Bank 4321', '₹450');
  row('02', '09:05 AM', 'Received from RAHUL KUMAR', '633512360002', 'Paid to HDFC Bank 4321', '₹150');
  row('05', '12:10 AM', 'Received from SURESH PATEL', '633512360003', 'Paid to State Bank of India 0917', '₹30,000');
  row('09', '01:45 PM', 'Paid to DMart Ready', '633512360004', 'Paid by HDFC Bank 4321', '₹1,240.50');
  p..at(30, 'Note: This statement reflects payments made by you on the Google Pay app.')..next()..at(30, 'Page 1 of 1');
  return readStatement(p.words);
}

Statement phonePe({String rupee = '₹'}) {
  final p = Page()
    ..at(30, 'Transaction Statement for +919000000000')
    ..next()
    ..at(30, 'Jan 01, 2026 - Jan 31, 2026')
    ..next(30)
    ..at(30, 'Date')
    ..at(130, 'Transaction Details')
    ..at(400, 'Type')
    ..at(500, 'Amount')
    ..next(20);
  void row(String date, String time, String who, String id, String utr, String account, String type, String amount) {
    p..at(30, date)..at(130, who)..at(400, type)..at(500, '$rupee$amount')..next(12);
    p..at(30, time)..at(130, 'Transaction ID $id')..next(12);
    p..at(130, 'UTR No. $utr')..next(12);
    p..at(130, account)..next(24);
  }

  row('Jan 05, 2026', '07:33 pm', 'Paid to Hostel Canteen', 'T2601051933120001', '600512360001', 'Paid by XXXX4321', 'DEBIT', '60');
  row('Jan 04, 2026', '08:00 am', 'Received from AMIT SINGH', 'T2601040800120002', '600412360002', 'Credited to XXXX4321', 'CREDIT', '1,200');
  row('Jan 02, 2026', '11:59 pm', 'Paid to Pizza Point', 'T2601022359120003', '600212360003', 'Paid by XXXX0917', 'DEBIT', '960');
  p..at(30, 'This is a system generated statement. For any queries, contact us.')..next();
  return readStatement(p.words);
}

Statement paytm() {
  final p = Page()
    ..at(30, 'UPI Statement for')
    ..next()
    ..at(30, "1 DEC'26 - 31 DEC'26")
    ..next()
    ..at(30, 'Total Money Paid')
    ..at(300, 'Total Money Received')
    ..next()
    ..at(30, '- Rs.1,410')
    ..at(300, '+ Rs.500')
    ..next(30)
    ..at(30, 'Date & Time')
    ..at(100, 'Transaction Details')
    ..at(300, 'Notes & Tags')
    ..at(410, 'Your Account')
    ..at(520, 'Amount')
    ..next(20);
  void row(String day, String time, String who, String vpa, String id, String tag, String? note, String account, String amount) {
    p..at(30, day)..at(100, who)..at(300, 'Tag:')..at(410, account)..at(570, amount, right: true)..next(12);
    p..at(30, time)..at(100, 'UPI ID: $vpa on')..at(300, tag)..next(12);
    p.at(100, 'UPI Ref No: $id');
    if (note != null) p.at(300, 'Note: $note');
    p.next(24);
  }

  row('24 Dec', '7:12 PM', 'Paid to Sharma Dhaba', 'sharmadhaba22@okaxis', '635812360001', '# Food', 'dinner rahul amit', 'HDFC Bank - 43', '- Rs.450');
  row('12 Dec', '1:02 PM', 'Received from Rahul Kumar', 'rahul.k@okicici', '634612360002', '# Money Received', null, 'HDFC Bank - 43', '+ Rs.500');
  row('3 Dec', '9:40 AM', 'Money sent to Priya S', 'priya.s@okaxis', '633712360003', '# Transfers', 'auto', 'State Bank Of India - 17', '- Rs.960');
  p..at(30, 'For any queries, contact us')..next();
  return readStatement(p.words);
}

List<int> amounts(Statement s) => [for (final r in s.rows) r.debit ? -r.amount : r.amount];

void main() {
  test('Google Pay', () {
    final s = googlePay();
    expect(s.app, isTrue);
    expect(amounts(s), [-45000, 15000, 3000000, -124050]);
    expect((s.unread, s.unsure, s.card, s.last4), (0, 0, false, '4321'));
    expect(s.totalsSeen, isTrue);
    expect(s.rows.first.at, DateTime(2026, 9, 1, 22, 20));
    expect(s.rows[2].at, DateTime(2026, 9, 5, 0, 10));
    final n = [for (final r in s.rows) readNarration(r.narration)];
    expect([for (final x in n) x.payee], ['Sharma Dhaba', 'Rahul Kumar', 'Suresh Patel', 'DMart Ready']);
    expect([for (final x in n) x.reference], ['633512360001', '633512360002', '633512360003', '633512360004']);
    expect([for (final x in n) x.account], ['4321', '4321', '0917', '4321']);
  });

  test('PhonePe', () {
    for (final rupee in ['₹', '₹ ', 'Rs. ', 'INR ', '']) {
      final s = phonePe(rupee: rupee);
      expect(amounts(s), [-96000, 120000, -6000], reason: '"$rupee"');
      expect((s.app, s.unread, s.unsure), (true, 0, 0), reason: '"$rupee"');
      expect(s.rows.last.at, DateTime(2026, 1, 5, 19, 33));
      final n = readNarration(s.rows.last.narration);
      expect((n.payee, n.reference, n.account), ('Hostel Canteen', '600512360001', '4321'));
    }
  });

  test('Paytm, with the notes you typed', () {
    final s = paytm();
    expect(amounts(s), [-96000, 50000, -45000]);
    expect((s.app, s.unread, s.unsure, s.totalsSeen), (true, 0, 0, true));
    expect(s.rows.last.at, DateTime(2026, 12, 24, 19, 12));
    final n = readNarration(s.rows.last.narration);
    expect((n.payee, n.vpa, n.reference, n.note, n.account), ('Sharma Dhaba', 'sharmadhaba22@okaxis', '635812360001', 'dinner rahul amit', '43'));
    expect(readNarration(s.rows[1].narration).note, isNull);
  });

  test('dates without a year around New Year', () {
    final p = Page()..at(30, "15 DEC'25 - 14 JAN'26")..next(30)..at(30, 'Date')..at(100, 'Transaction Details')..at(520, 'Amount')..next(20);
    for (final (d, a) in [('10 Jan', '- Rs.20'), ('28 Dec', '- Rs.30'), ('16 Dec', '+ Rs.40')]) {
      p..at(30, d)..at(100, '${a[0] == '+' ? 'Received from' : 'Paid to'} Someone')..at(570, a, right: true)..next(24);
    }
    final s = readStatement(p.words);
    expect([for (final r in s.rows) r.date], [DateTime(2025, 12, 16), DateTime(2025, 12, 28), DateTime(2026, 1, 10)]);
    expect(amounts(s), [4000, -3000, -2000]);
  });

  test('an amount under the date line', () {
    final p = Page()..at(30, 'Date')..at(130, 'Transaction Details')..at(500, 'Amount')..next(20);
    for (final (d, w, a) in [('01/12/2026', 'Paid to Sharma Dhaba', '₹450'), ('02/12/2026', 'Received from Rahul', '₹150'), ('03/12/2026', 'Paid to Canteen', '₹60')]) {
      p..at(30, d)..at(130, w)..next(12);
      p..at(130, 'UPI Transaction ID: 633512360001')..at(540, a, right: true)..next(24);
    }
    expect(amounts(readStatement(p.words)), [-45000, 15000, -6000]);
  });

  test('self transfers and refunds', () {
    expect(readNarration('Self transfer to SBI 0917 UPI Transaction ID: 633512360001 Paid by HDFC Bank 4321').own, isTrue);
    expect(readNarration('Received from Swiggy UPI Ref No: 633512360001').payee, 'Swiggy');
    expect(readNarration('Paid to Tag Heuer Paid by HDFC Bank 4321').payee, 'Tag Heuer');
  });
}
