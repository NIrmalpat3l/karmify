import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/categories.dart';

void main() {
  test('merchant codes from shop QRs', () {
    expect(categoryFromMcc('5812'), SpendCategory.food);
    expect(categoryFromMcc('5411'), SpendCategory.groceries);
    expect(categoryFromMcc('4121'), SpendCategory.transport);
    expect(categoryFromMcc('5912'), SpendCategory.health);
    expect(categoryFromMcc('7832'), SpendCategory.entertainment);
    expect(categoryFromMcc('4814'), SpendCategory.bills);
    expect(categoryFromMcc('7997'), SpendCategory.personal);
    expect(categoryFromMcc('0000'), isNull);
    expect(categoryFromMcc(null), isNull);
  });

  test('words in the note or shop name', () {
    expect(categoryFromText('Maggi run'), SpendCategory.food);
    expect(categoryFromText('D-Mart groceries'), SpendCategory.groceries);
    expect(categoryFromText('Uber to station'), SpendCategory.transport);
    expect(categoryFromText('Jio recharge'), SpendCategory.bills);
    expect(categoryFromText('PVR movie night'), SpendCategory.entertainment);
    expect(categoryFromText('Apollo Pharmacy'), SpendCategory.health);
    expect(categoryFromText('Hostel canteen'), SpendCategory.food);
    expect(categoryFromText('Medical store'), SpendCategory.health);
    expect(categoryFromText('random thing'), isNull);
  });

  test('whole words only', () {
    expect(categoryFromText('autograph'), isNull); // not "auto"
    expect(categoryFromText('steady'), isNull); // not "tea"
  });

  test('your note beats the merchant code, which beats the shop name', () {
    expect(guessCategory(description: 'birthday cake', payee: 'Croma', mcc: '5732'), SpendCategory.food);
    expect(guessCategory(description: 'stuff', payee: 'Croma', mcc: '5812'), SpendCategory.food);
    expect(guessCategory(description: 'stuff', payee: 'Croma Electronics'), SpendCategory.shopping);
    expect(guessCategory(vpa: 'zomato.order@ybl'), SpendCategory.food);
    expect(guessCategory(description: 'xyz'), SpendCategory.other);
  });
}
