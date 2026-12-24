import 'package:flutter_test/flutter_test.dart';
import 'package:karmify/core/note_parser.dart';

void main() {
  test('equal three-way split', () {
    final p = parseNote('dinner at shop ### me rahul amit', 90000);
    expect(p.description, 'dinner at shop');
    expect(p.shares, [Share('me', 30000), Share('rahul', 30000), Share('amit', 30000)]);
    expect(p.owedToMe, 60000);
    expect(p.personal, false);
  });

  test('uneven paise go to the first people listed', () {
    final p = parseNote('x ### me a b', 10000); // ₹100 / 3
    expect(p.shares.map((s) => s.paise).toList(), [3334, 3333, 3333]);
    expect(p.shares.fold<int>(0, (a, s) => a + s.paise), 10000);
  });

  test('exact amounts, rest is mine when me is not listed', () {
    final p = parseNote('groceries ### rahul:400 amit:300', 112000);
    expect(p.shares, [Share('me', 42000), Share('rahul', 40000), Share('amit', 30000)]);
  });

  test('fixed amount plus equal split of the remainder', () {
    final p = parseNote('chai ### me rahul:20 amit', 10000);
    expect(p.shares, [Share('me', 4000), Share('rahul', 2000), Share('amit', 4000)]);
  });

  test('paid for others only', () {
    final p = parseNote('movie ### rahul amit', 60000);
    expect(p.myShare, 0);
    expect(p.owedToMe, 60000);
  });

  test('no ### means personal', () {
    final p = parseNote('shampoo', 25000);
    expect(p.personal, true);
    expect(p.shares, [Share('me', 25000)]);
  });

  test('case, commas and duplicates are tolerated', () {
    final p = parseNote('Pizza ###  Me, RAHUL rahul', 40000);
    expect(p.shares, [Share('me', 20000), Share('rahul', 20000)]);
  });

  test('empty description gets a placeholder', () {
    expect(parseNote('### me rahul', 100).description, 'Untitled payment');
  });

  group('drafts', () {
    test('round trip keeps people, order and exact amounts', () {
      final d = draftFromNote('chai ### me rahul:20 amit');
      expect(d.description, 'chai');
      expect(d.people, ['me', 'rahul', 'amit']);
      expect(d.fixed, {'rahul': 2000});
      expect(noteFromDraft(d.description, d.people, d.fixed), 'chai ### me rahul:20 amit');
    });

    test('just you is a personal note', () {
      expect(noteFromDraft('shampoo', ['me'], {}), 'shampoo');
      expect(noteFromDraft('shampoo', [], {}), 'shampoo');
      expect(draftFromNote('shampoo').people, isEmpty);
    });

    test('decimal exact amounts survive', () {
      final n = noteFromDraft('juice', ['me', 'rahul'], {'rahul': 4550});
      expect(n, 'juice ### me rahul:45.50');
      expect(parseNote(n, 10000).shares, [const Share('me', 5450), const Share('rahul', 4550)]);
    });

    test('names become keys', () {
      expect(keyFromName('Rahul Kumar'), 'rahul.kumar');
      expect(keyFromName('  Priya!  '), 'priya');
    });
  });
}
