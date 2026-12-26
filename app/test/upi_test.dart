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

    test('an empty reply is never taken as cancelled', () {
      // What Google Pay sent after a payment that did go through.
      expect(parseUpiResponse(null, 0).status, UpiStatus.unknown);
      expect(parseUpiResponse(null, -1).status, UpiStatus.unknown);
      expect(parseUpiResponse('Status=CANCELLED', 0).status, UpiStatus.cancelled);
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

  group('payment link', () {
    test('typed UPI ID: plain P2P form, no transaction reference', () {
      final u = Upi.payUri(vpa: 'rahul@okhdfc', name: 'Rahul K', amount: 5050, note: 'chai');
      expect(u, 'upi://pay?pa=rahul%40okhdfc&pn=Rahul%20K&am=50.50&cu=INR&tn=chai');
      expect(u.contains('tr='), isFalse);
      expect(u.contains('mc='), isFalse);
    });

    test('merchant QR with its own amount is passed through untouched', () {
      const raw = 'upi://pay?pa=shop@ybl&pn=Shop&mc=5812&tr=ABC123&am=120.00&cu=INR&sign=XYZ';
      expect(Upi.payUri(vpa: 'shop@ybl', name: 'Shop', amount: 12000, note: 'lunch', qrRaw: raw), raw);
    });

    test('unsigned QR with an amount gains only the note', () {
      const raw = 'upi://pay?pa=shop@ybl&pn=Shop&mc=5812&am=120.00&cu=INR';
      expect(Upi.payUri(vpa: 'shop@ybl', name: 'Shop', amount: 12000, note: 'lunch', qrRaw: raw), '$raw&tn=lunch');
    });

    test('merchant QR without an amount keeps its fields and gains am', () {
      const raw = 'upi://pay?pa=shop@ybl&pn=Shop&mc=5411&tr=REF9&mode=02';
      final u = Upi.payUri(vpa: 'shop@ybl', name: 'Shop', amount: 34000, note: '', qrRaw: raw);
      expect(u, '$raw&am=340.00&cu=INR');
    });

    test('QR is ignored when the UPI ID was changed by hand', () {
      const raw = 'upi://pay?pa=shop@ybl&pn=Shop&mc=5411&tr=REF9';
      final u = Upi.payUri(vpa: 'other@ybl', name: 'Other', amount: 100, note: '', qrRaw: raw);
      expect(u.contains('tr='), isFalse);
      expect(u.startsWith('upi://pay?pa=other%40ybl'), isTrue);
    });
  });
}
