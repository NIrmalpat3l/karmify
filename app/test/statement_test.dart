import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/narration.dart';
import 'package:karmify/core/statement.dart';
import 'package:karmify/platform/pdf_words.dart';

import 'statements/pdfium.dart';

/// Reads the made-up PDFs in test/statements; make.py there says what's in them.
void main() {
  setUpAll(loadPdfium);

  Future<Statement> read(String name, {String? password}) async => readStatement(await readPdfWords('test/statements/$name.pdf', password: password));
  List<int> amounts(Statement s) => [for (final r in s.rows) r.debit ? -r.amount : r.amount];
  List<String> days(Statement s) => [for (final r in s.rows) '${r.date.day}/${r.date.month}/${r.date.year}'];
  List<Narration> texts(Statement s) => [for (final r in s.rows) readNarration(r.narration, reference: r.reference, card: s.card)];

  const hdfc = [-45000, -6000, 15000, -200000, -124050, 800000, -96000, -149900, -350000, -6000, -250000, -20000, -23600, -32000, 4200];
  const sbi = [-27000, 9000, -4000, -100000, -31400, -12000, 3100];

  test('HDFC from NetBanking: locked, two pages, text cut mid-word', () async {
    await expectLater(read('hdfc_netbanking'), throwsA(isA<PdfLocked>()));
    await expectLater(read('hdfc_netbanking', password: 'wrong'), throwsA(isA<PdfLocked>()));
    final s = await read('hdfc_netbanking', password: '98765432');
    expect((s.bank, s.last4, s.card, s.addsUp, s.closingSeen, s.unread), ('HDFC', '4321', false, true, true, 0));
    expect(amounts(s), [...hdfc, ...hdfc]);
    expect(texts(s).first.note, 'DINNER RAHUL AMIT');
    expect(texts(s).first.reference, '633512340001');
  });

  test('HDFC by email', () async {
    final s = await read('hdfc_email');
    expect((s.bank, s.last4, s.addsUp, s.closingSeen), ('HDFC', '4321', true, true));
    expect(amounts(s), hdfc);
    expect(days(s).last, '31/12/2026');
    final t = texts(s);
    expect([for (final n in t) n.channel.name], [
      'upi', 'upi', 'upi', 'cash', 'upi', 'transfer', 'upi', 'card', 'cardBill', 'upi', 'transfer', 'upi', 'charge', 'upi', 'interest', //
    ]);
    expect((t[4].payee, t[4].vpa, t[4].note), ('Dmart Ready', 'dmart-22@hdfcbank', 'GROCERIES HOSTEL'));
    expect((t[10].payee, t[10].reference, t[10].note), ('Amit Singh', '634612340009', 'RENT'));
    expect(t[11].note, isNull, reason: 'the app wrote it, not you');
    expect(t[12].payee, 'Debit Card Annual Fee');
  });

  test('SBI by email, with names and notes cut short', () async {
    final s = await read('sbi_email');
    expect((s.bank, s.last4, s.addsUp, s.closingSeen), ('SBI', '0917', true, true));
    expect(amounts(s), sbi);
    final t = texts(s);
    expect((t[0].payee, t[0].note, t[0].vpa, t[0].cut, t[0].reference), ('Sharma D', 'DINN', null, true, '633512350001'));
    expect(t[4].note, isNull, reason: '"Paym" is all that is left of "Payment from PhonePe"');
  });

  test('SBI from YONO, with dates over two lines and a branch column', () async {
    final s = await read('sbi_yono');
    expect((s.bank, s.last4, s.addsUp), ('SBI', '0917', true));
    expect(amounts(s), sbi);
    expect(days(s), ['1/12/2026', '2/12/2026', '5/12/2026', '7/12/2026', '10/12/2026', '15/12/2026', '25/12/2026']);
    expect(s.rows.first.narration, 'TO TRANSFER-UPI/DR/633512350001/SHARMA D/UTIB/sharmadhab/DINN--');
  });

  test('credit cards', () async {
    const card = [-41200, -18000, 350000, -96000, -129950, 29950];
    final h = await read('hdfc_card'), s = await read('sbi_card');
    expect((h.bank, h.last4, h.card), ('HDFC', '7788', true));
    expect((s.bank, s.last4, s.card), ('SBI Card', null, true));
    expect(amounts(h), card);
    expect(amounts(s), card);
    expect(h.rows.first.time, const Duration(hours: 20, minutes: 57));
    expect(h.addsUp, isFalse, reason: 'a card has no running balance to check against');
    expect([for (final n in texts(h)) n.payee], ['Swiggy Bangalore', 'Campus Cafe', 'Credit card bill', 'Bookmyshow Mumbai', 'Amazon Pay India Private Limited', 'Amazon Refund']);
  });

  test('newest first is turned around', () async {
    final s = await read('axis_newest_first');
    expect(amounts(s), [-4000, 30000, -6000, -6000]);
    expect(s.addsUp, isTrue);
    expect(texts(s).first.note, 'chai rahul');
  });

  test('titles on the left, amounts on the right, no balance', () async {
    final s = await read('titles_left');
    expect(amounts(s), hdfc);
    expect((s.unsure, s.unread, s.addsUp, s.last4), (0, 0, false, '4321'));
  });

  test('a minus printed apart from the amount', () async {
    final s = await read('signs_apart');
    expect(amounts(s), hdfc.take(9));
    expect((s.unsure, s.unread), (0, 0));
    expect(texts(s).first.payee, 'Sharma Dhaba');
  });

  test('a UPI app, with your notes and two accounts', () async {
    final s = await read('upi_app');
    expect(amounts(s), [-196000, -6000, 50000, -45000]);
    expect((s.app, s.unsure, s.unread, s.bank, s.last4), (true, 0, 0, 'SBI', '0917'));
    final t = texts(s);
    expect([for (final n in t) n.payee], ['Priya S', 'Hostel Canteen', 'Rahul Kumar', 'Sharma Dhaba']);
    expect([for (final n in t) n.account], ['0917', '0917', '4321', '4321']);
    expect((t.last.note, t.last.vpa, t.last.reference), ('dinner rahul amit', 'sharmadhaba22@okaxis', '635812360001'));
    expect(s.rows.last.at, DateTime(2026, 12, 24, 19, 12));
  });

  test('a scan has no text', () async {
    expect(await readPdfWords('test/statements/scan.pdf'), isEmpty);
    expect(readStatement(const []).rows, isEmpty);
  });

  // One row per line, columns at fixed places.
  Statement table(List<List<String>> rows) => readStatement([
        for (final (i, r) in [
          ['Date', 'Narration', 'Debit', 'Credit', 'Balance'],
          ...rows,
        ].indexed)
          for (final (j, t) in r.indexed)
            if (t.isNotEmpty)
              for (final (k, w) in t.split(' ').indexed)
                Word(w, left: [30.0, 100.0, 330.0, 420.0, 510.0][j] + k * 30, right: [30.0, 100.0, 330.0, 420.0, 510.0][j] + k * 30 + w.length * 4, top: 50 + i * 14, bottom: 58 + i * 14),
      ]);

  test('a missing or misread line shows', () {
    final s = table([
      ['01/12/2026', 'UPI/A', '100.00', '', '900.00'],
      ['02/12/2026', 'UPI/B', '50.00', '', '850.00'],
      ['04/12/2026', 'UPI/D', '25.00', '', '800.00'], // one of 25 is missing before it
    ]);
    expect(s.rows.length, 3);
    expect((s.addsUp, s.wrong), (false, 1));
    expect(s.rows.last.debit, isTrue, reason: 'the column still tells which way it went');
  });

  test('an amount inside the text is not the payment', () {
    final s = table([
      ['01/12/2026', 'EMI 250.00 FOR TV', '100.00', '', '900.00'],
      ['02/12/2026', 'UPI/B', '', '50.00', '950.00'],
    ]);
    expect(amounts(s), [-10000, 5000]);
    expect(s.rows.first.narration, 'EMI 250.00 FOR TV');
  });

  test('an overdrawn balance', () {
    final s = table([
      ['01/12/2026', 'UPI/A', '100.00', '', '20.00'],
      ['02/12/2026', 'UPI/B', '50.00', '', '30.00Dr'],
      ['03/12/2026', 'UPI/C', '', '80.00', '50.00Cr'],
    ]);
    expect(amounts(s), [-10000, -5000, 8000]);
    expect(s.addsUp, isTrue);
  });
}
