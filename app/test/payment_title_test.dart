import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/data/models.dart';

Txn pay({String? name, String? vpa, String? note}) =>
    Txn(at: DateTime(2026), amount: 100, isDebit: true, source: 'manual', counterparty: name, vpa: vpa, note: note);

void main() {
  test('name on top, description below, without the people', () {
    expect(paymentTitle(pay(name: 'SHARMA DHABA', note: 'dinner ### me rahul')), (title: 'SHARMA DHABA', about: 'dinner'));
  });
  test('no description: just the name', () {
    expect(paymentTitle(pay(name: 'Rahul', note: '')), (title: 'Rahul', about: null));
    expect(paymentTitle(pay(name: 'Rahul')), (title: 'Rahul', about: null));
  });
  test('no name: UPI ID, then the description', () {
    expect(paymentTitle(pay(name: '', vpa: 'a@ybl', note: 'chai')), (title: 'a@ybl', about: 'chai'));
    expect(paymentTitle(pay(note: 'chai ### me amit')), (title: 'chai', about: null));
  });
  test('the same words are not shown twice', () {
    expect(paymentTitle(pay(name: 'Zomato', note: 'zomato')), (title: 'Zomato', about: null));
  });
}
