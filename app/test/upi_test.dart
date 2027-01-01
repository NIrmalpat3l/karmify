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

    test('success with an error code is not a success', () {
      expect(parseUpiResponse('Status=SUCCESS&responseCode=ZM&txnId=T1', -1).status, UpiStatus.unknown);
      expect(parseUpiResponse('Status=Success&responseCode=0&ApprovalRefNo=undefined&txnId=T1', -1).status, UpiStatus.success);
      expect(parseUpiResponse('Status=Success&responseCode=0&ApprovalRefNo=undefined&txnId=T1', -1).reference, 'T1');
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

  test('shop stickers without a merchant code still count as shops', () {
    bool shop(String q) => parseUpiQr('upi://pay?$q')!.merchant;
    expect(shop('pa=paytmqr281005050101@paytm&pn=Paytm%20Merchant'), true);
    expect(shop('pa=Q123456789@ybl&pn=PhonePeMerchant&mc=0000&mode=02'), true);
    expect(shop('pa=BHARATPE.900012345@fbpe&pn=BharatPe'), true);
    expect(shop('pa=gpay-11200000000@okbizaxis&pn=Canteen'), true);
    expect(shop('pa=shop@upi&pn=Shop&orgid=000000&sign=MEUC'), true);
    // Payment apps sign people's QRs too: the shape in NPCI's linking spec.
    expect(shop('pa=rahul@npci&pn=Rahul&mc=0000&mode=02&orgid=123456&sign=MEUC'), false);
    for (final person in ['rahul@okaxis', '9876543210@ybl', 'quentin@ybl', 'amit.pos@oksbi', 'paytmuser1@ybl']) {
      expect(shop('pa=$person&pn=X&mc=0000'), false, reason: person);
    }
  });

  group('payment handoff', () {
    const gpay = UpiApp('com.google.android.apps.nbu.paisa.user', 'GPay', null);
    const other = UpiApp('com.example.upi', 'Other UPI app', null);

    test('person payments never use a UPI link, even when another app is picked', () {
      expect(Upi.shouldUsePaymentLink(app: other, amount: 5050, toPerson: true), false);
    });

    test('a bank-account QR without merchant fields uses the P2P handoff', () {
      final qr = parseUpiQr('upi://pay?aid=upi&pa=person@okaxis&pn=Someone')!;
      expect(qr.merchant, false);
      expect(Upi.shouldUsePaymentLink(app: other, amount: 5050, toPerson: !qr.merchant, qr: qr), false);
    });

    test('Google Pay uses a QR for supported merchant codes, otherwise a link', () {
      expect(Upi.shouldUsePaymentLink(
        app: gpay,
        amount: 5050,
        toPerson: false,
        qr: const UpiQr('shop@ybl', 'Shop', null, true, mcc: '7407'),
      ), false);
      expect(Upi.shouldUsePaymentLink(
        app: gpay,
        amount: 5050,
        toPerson: false,
        qr: const UpiQr('shop@ybl', 'Shop', null, true, mcc: '5812'),
      ), true);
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

    test('signed shop QR is never changed, even without an amount', () {
      const raw = 'upi://pay?pa=shop@ybl&am=&pn=Shop&mc=5411&tn=&orgid=000000&sign=abc==';
      final u = Upi.payUri(vpa: 'shop@ybl', name: 'Shop', amount: 34000, note: 'lunch', qrRaw: raw);
      expect(u, raw);
      expect(Upi.hasAmount(u), false);
    });

    test('a friend\'s signed QR becomes the plain form with the amount', () {
      const raw = 'upi://pay?pa=rahul@npci&pn=Rahul&mc=0000&mode=02&orgid=123456&sign=abc';
      final u = Upi.payUri(vpa: 'rahul@npci', name: 'Rahul', amount: 100, note: '', qrRaw: raw);
      expect(u, 'upi://pay?pa=rahul%40npci&pn=Rahul&am=1.00&cu=INR');
      expect(Upi.hasAmount(u), true);
    });

    test('a printed zero amount is replaced, not repeated', () {
      const raw = 'upi://pay?pa=shop@ybl&am=0.00&pn=Shop&mc=5411&cu=INR';
      final u = Upi.payUri(vpa: 'shop@ybl', name: 'Shop', amount: 34000, note: '', qrRaw: raw);
      expect(u, 'upi://pay?pa=shop@ybl&pn=Shop&mc=5411&cu=INR&am=340.00');
      expect(Upi.hasAmount('upi://pay?pa=a@b&am=0.50'), true);
      expect(Upi.hasAmount(raw), false);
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
