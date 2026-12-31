import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/categories.dart';
import 'package:karmify/core/guess.dart';
import 'package:karmify/core/narration.dart';

void main() {
  const people = <Known>[(key: 'rahul', name: 'Rahul Kumar', vpa: null), (key: 'amit', name: 'Amit', vpa: 'amit99@ybl'), (key: 'dinesh', name: 'Dinesh', vpa: null)];
  PastPayment past(String payee, List<String> who, {String about = 'dinner', int day = 1, int amount = 30000, String? vpa}) =>
      PastPayment(at: DateTime(2026, 11, day), amount: amount, payee: payee, vpa: vpa, about: about, people: who, category: SpendCategory.food);
  final at = DateTime(2026, 12, 1);

  test('names in the note', () {
    final g = Guesser(const [], people);
    final dinner = g.namesIn('DINNER RAHUL AMIT');
    expect((dinner.people.join(' '), dinner.about), ('rahul amit', 'dinner'));
    final chai = g.namesIn('chai with rah');
    expect((chai.people.join(' '), chai.about), ('rahul', 'chai'));
    expect(g.namesIn('dinner ### me rahul a').people, ['me', 'rahul', 'amit'], reason: 'after ### one letter is enough');
    expect(g.namesIn('din').people, isEmpty, reason: 'that is dinner, not Dinesh');
    expect(g.namesIn('money for me').people, isEmpty);
    expect(g.namesIn(null).people, isEmpty);
  });

  test('a name you typed is filled in, and you are in it too', () {
    final x = Guesser(const [], people).guess(at: at, amount: 45000, payee: 'Sharma Dhaba', note: 'DINNER RAHUL AMIT')!;
    expect((x.people.join(' '), x.about, x.category, x.fills), ('me rahul amit', 'dinner', SpendCategory.food, true));
  });

  test('it learns: a suggestion after one, filled in after two', () {
    final g = Guesser([past('Sharma Dhaba', ['me', 'rahul'])], people);
    // SBI writes only the first letters.
    final one = g.guess(at: at, amount: 32000, payee: 'Sharma D')!;
    expect((one.people.join(' '), one.fills, one.why), ('me rahul', false, 'Same as last time'));
    g.learn(past('SHARMA DHABA', ['rahul', 'me'], day: 20));
    final two = g.guess(at: at, amount: 32000, payee: 'Sharma D')!;
    expect((two.fills, two.why, two.about), (true, 'Same as the last 2 times', 'dinner'));
  });

  test('it asks when you sort the same shop in different ways', () {
    final g = Guesser([past('Canteen A', const []), past('Canteen A', ['me', 'rahul'], day: 3), past('Canteen A', const [], day: 5), past('Canteen A', ['me', 'amit'], day: 6)], people);
    expect(g.guess(at: at, amount: 6000, payee: 'Canteen A')!.fills, isFalse);
  });

  test('just you counts as an answer', () {
    final g = Guesser([past('Metro', const [], day: 2), past('Metro', const [], day: 3)], people);
    final x = g.guess(at: at, amount: 3000, payee: 'Metro')!;
    expect((x.people.isEmpty, x.fills), (true, true));
  });

  test('an unknown shop gets no guess', () {
    expect(Guesser([past('Sharma Dhaba', ['me', 'rahul'])], people).guess(at: at, amount: 100, payee: 'Krishna Stores'), isNull);
  });

  test('friends as the payee', () {
    final g = Guesser(const [], people);
    expect(g.personNamed('RAHUL KU', null), (key: 'rahul', sure: true));
    expect(g.personNamed('RAHUL VERMA', null), (key: 'rahul', sure: false), reason: 'maybe another Rahul');
    expect(g.personNamed('A SINGH', 'amit99@ybl'), (key: 'amit', sure: true));
    expect(g.personNamed('RAHUL MEDICAL STORE', null), isNull);
  });

  test('two people with the same name are not the same payee', () {
    expect(samePayee('Rahul Kumar', 'rahul1@okaxis', 'Rahul Kumar', 'rk77@ybl'), lessThan(.9));
    expect(samePayee('Hostel Canteen', 'paytmqr281005050101@paytm', 'Hostel C', null), greaterThanOrEqualTo(.9));
  });

  test('the groups you share with most', () {
    final g = Guesser([past('A shop', ['me', 'rahul']), past('B shop', ['me', 'rahul']), past('C shop', ['me', 'amit']), past('D shop', const [])], people);
    expect(g.usualGroups(), [['me', 'rahul'], ['me', 'amit']]);
    expect(g.usualGroups(payee: 'C shop').first, ['me', 'amit']);
  });

  test('bank texts in other orders', () {
    Narration n(String s) => readNarration(s);
    expect((n('UPI/P2M/633512360001/CHAI TAPRI/YES BANK/chai rahul').payee, n('UPI/P2M/633512360001/CHAI TAPRI/YES BANK/chai rahul').note), ('Chai Tapri', 'chai rahul'));
    final icici = n('UPI/633512360001/dinner/zomato@hdfcbank/HDFC BANK');
    expect((icici.payee, icici.vpa, icici.note), ('zomato', 'zomato@hdfcbank', 'dinner'));
    final dash = n('UPI-TEA-TIME CAFE-TEATIME@YBL-YESB0YBLUPI-633512360001-MORNING-CHAI');
    expect((dash.payee, dash.vpa, dash.note), ('Tea-Time Cafe', 'teatime@ybl', 'MORNING-CHAI'));
    expect(n('NWD-416021XXXXXX4321-ATM0001-PUNE').channel, Channel.cash);
    expect(n('BIL/BPAY/CREDIT CARD/HDFC').channel, Channel.cardBill);
  });
}
