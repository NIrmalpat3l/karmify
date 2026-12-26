import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/models.dart';

void main() {
  final a = PendingPayment(100, 'chai ### me rahul', 'Rahul', 'rahul@okaxis', DateTime(2026, 12, 26, 10, 1), via: 'GPay', accountId: 2);
  final b = PendingPayment(4550, 'auto', 'Amit', 'amit@ybl', DateTime(2026, 12, 26, 10, 3));

  test('two payments in a row are both kept', () {
    final back = PendingPayment.decodeList(PendingPayment.encodeList([b, a]));
    expect(back.map((p) => p.payee), ['Amit', 'Rahul']);
    expect(back.last.note, a.note);
    expect(back.last.accountId, 2);
    expect(back.last.startedAt, a.startedAt);
  });

  test('a payment left waiting by 0.3.2 survives the update', () {
    expect(PendingPayment.decodeList(jsonEncode(a.toJson())).single.payee, 'Rahul');
  });

  test('nothing waiting', () => expect(PendingPayment.decodeList(null), isEmpty));
}
