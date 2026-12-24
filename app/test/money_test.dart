import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/money.dart';

void main() {
  test('decimal amounts parse to paise', () {
    expect(parseRupees('120.5'), 12050);
    expect(parseRupees('120.55'), 12055);
    expect(parseRupees('0.99'), 99);
    expect(parseRupees('1,200.50'), 120050);
    expect(inr(12050), '₹120.50');
  });

  test('amount fields allow one dot and two decimals', () {
    for (final ok in ['', '1', '12.', '12.5', '12.50', '.5', '9999999.99']) {
      expect(rupeeTyping.hasMatch(ok), isTrue, reason: ok);
    }
    for (final bad in ['12.3.4', '12.555', 'a', '1-2', '12345678']) {
      expect(rupeeTyping.hasMatch(bad), isFalse, reason: bad);
    }
  });
}
