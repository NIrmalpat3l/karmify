import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/platform/upi.dart';

void main() {
  group('parseUpiResponse', () {
    test('success with approval ref', () {
      final r = parseUpiResponse('txnId=AXI9&responseCode=00&Status=SUCCESS&txnRef=KMF1&ApprovalRefNo=435911802276', -1);
      expect(r.status, UpiStatus.success);
      expect(r.reference, '435911802276');
    });

    test('lower-case keys and submitted', () {
      final r = parseUpiResponse('status=submitted&txnref=KMF2', -1);
      expect(r.status, UpiStatus.submitted);
      expect(r.reference, 'KMF2');
    });

    test('failure', () {
      expect(parseUpiResponse('Status=FAILURE&responseCode=ZD', -1).status, UpiStatus.failure);
    });

    test('no reply: cancelled vs unknown', () {
      expect(parseUpiResponse(null, 0).status, UpiStatus.cancelled);
      expect(parseUpiResponse(null, -1).status, UpiStatus.unknown);
    });

    test('ignores null-ish refs', () {
      final r = parseUpiResponse('Status=SUCCESS&ApprovalRefNo=null&txnId=T77', -1);
      expect(r.reference, 'T77');
    });
  });

  group('parseUpiQr', () {
    test('merchant QR with amount', () {
      final q = parseUpiQr('upi://pay?pa=sharmadhaba@okaxis&pn=Sharma%20Dhaba&mc=5812&am=900.00&cu=INR')!;
      expect(q.vpa, 'sharmadhaba@okaxis');
      expect(q.name, 'Sharma Dhaba');
      expect(q.amount, 90000);
      expect(q.merchant, true);
      expect(q.mcc, '5812');
    });

    test('personal QR without name', () {
      final q = parseUpiQr('UPI://pay?pa=rahul.k@okicici')!;
      expect(q.name, 'rahul.k@okicici');
      expect(q.amount, isNull);
      expect(q.merchant, false);
    });

    test('not a UPI QR', () {
      expect(parseUpiQr('https://example.com'), isNull);
      expect(parseUpiQr('upi://pay?pn=NoId'), isNull);
    });
  });
}
