import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/sms_parser.dart';

// Sample messages written in the common formats banks use. Account numbers,
// names and references are made up. Add real (masked) samples here as you
// find formats that do not parse.
void main() {
  test('HDFC UPI sent', () {
    final s = parseBankSms('VM-HDFCBK',
        'Sent Rs.900.00\nFrom HDFC Bank A/C *4421\nTo SHARMA DHABA\nOn 24/12/26\nRef 435911802276\nNot You?\nCall 18002586161/SMS BLOCK UPI to 7308080808')!;
    expect(s.direction, Direction.debit);
    expect(s.amount, 90000);
    expect(s.bank, 'HDFC');
    expect(s.account, '4421');
    expect(s.counterparty, 'Sharma Dhaba');
    expect(s.reference, '435911802276');
  });

  test('SBI UPI debit with trf to', () {
    final s = parseBankSms('AD-SBIUPI-S',
        'Dear UPI user A/C X0937 debited by 240.0 on date 23Dec26 trf to RAHUL KUMAR Refno 435812345678. If not u? call 1800111109. -SBI')!;
    expect(s.direction, Direction.debit);
    expect(s.amount, 24000);
    expect(s.bank, 'SBI');
    expect(s.account, '0937');
    expect(s.counterparty, 'Rahul Kumar');
    expect(s.reference, '435812345678');
  });

  test('SBI credit with Rs', () {
    final s = parseBankSms('JD-SBIINB',
        'Dear SBI User, your A/c X0937-credited by Rs.500 on 22Dec26 transfer from AMIT SINGH Ref No 435700011122 -SBI')!;
    expect(s.direction, Direction.credit);
    expect(s.amount, 50000);
    expect(s.account, '0937');
    expect(s.counterparty, 'Amit Singh');
    expect(s.reference, '435700011122');
  });

  test('ICICI debit with VPA', () {
    final s = parseBankSms('JD-ICICIT',
        'ICICI Bank Acct XX512 debited for Rs 450.00 on 24-Dec-26; zomato@hdfcbank credited. UPI:435999887766. Call 18002662 for dispute.')!;
    expect(s.direction, Direction.debit);
    expect(s.amount, 45000);
    expect(s.bank, 'ICICI');
    expect(s.account, '512');
    expect(s.vpa, 'zomato@hdfcbank');
  });

  test('Axis INR format', () {
    final s = parseBankSms('AX-AXISBK',
        'INR 1,120.00 debited\nA/c no. XX7788\n24-12-26, 18:20:11\nUPI/P2M/435912340000/DMART\nNot you? SMS BLOCKUPI to 919951860002')!;
    expect(s.amount, 112000);
    expect(s.account, '7788');
  });

  test('ignores OTP and promotions', () {
    expect(parseBankSms('VM-HDFCBK', 'OTP for txn of Rs 900 at Amazon is 123456. Do not share.'), isNull);
    expect(parseBankSms('VM-HDFCBK', 'Your EMI of Rs 2,000 is due on 05-Jan.'), isNull);
    expect(parseBankSms('VM-HDFCBK', 'Rs 500 will be debited from your a/c for autopay.'), isNull);
  });

  test('ignores non-bank senders', () {
    expect(parseBankSms('VM-ZOMATO', 'Paid Rs 450 for your order'), isNull);
  });
}
