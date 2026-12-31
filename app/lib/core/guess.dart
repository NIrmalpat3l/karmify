import 'dart:math';

import 'categories.dart';
import 'money.dart';
import 'note_parser.dart';

/// A payment you already sorted, to learn from.
class PastPayment {
  const PastPayment({required this.at, required this.amount, this.payee, this.vpa, required this.about, required this.people, required this.category});
  final DateTime at;
  final Paise amount;
  final String? payee, vpa;
  final String about;
  final List<String> people; // keys; empty: just you
  final SpendCategory category;
}

enum GuessFrom {
  note, // you typed their names in the UPI app
  payee, // you sent it to a person you know
  past, // how you sorted this shop before
  model, // the phone's AI model
}

/// Who a payment was for and what it was, as far as Karmify can tell.
class Guess {
  const Guess({required this.people, this.about = '', required this.category, required this.sure, required this.why, required this.from});
  final List<String> people; // empty: just you
  final String about;
  final SpendCategory category;
  final double sure; // 0 to 1
  final String why;
  final GuessFrom from;

  /// Sure enough to fill in, for you to glance over. Below that it only
  /// becomes the first suggestion.
  bool get fills => sure >= .7;
}

/// Someone whose name can appear in a payment.
typedef Known = ({String key, String name, String? vpa});

/// Learns from the payments you sorted. Everything happens on the phone, and
/// each answer you give counts for the next guess straight away.
class Guesser {
  Guesser(Iterable<PastPayment> past, this.people) : _past = [...past];
  final List<PastPayment> _past;
  final List<Known> people;

  void learn(PastPayment p) => _past.add(p);
  void forget(PastPayment p) => _past.remove(p);

  Guess? guess({required DateTime at, required Paise amount, String? payee, String? vpa, String? note}) {
    final named = namesIn(note);
    final past = _fromPast(at, amount, payee, vpa);
    final about = named.about.isNotEmpty ? _whole(named.about) : past?.about ?? '';
    final category = categoryFromText(about) ?? past?.category ?? guessCategory(payee: payee, vpa: vpa);
    if (named.people.isNotEmpty) {
      final who = [if (!named.people.contains(meKey)) meKey, ...named.people];
      return Guess(people: who, about: about, category: category, sure: .95, why: 'You wrote “${note!.trim()}”', from: GuessFrom.note);
    }
    if (past == null) return null;
    return Guess(people: past.people, about: about, category: category, sure: past.sure, why: past.why, from: GuessFrom.past);
  }

  // ---------- names in the note ----------

  /// The people named in what you typed in the UPI app, and the rest of it:
  /// "DINNER RAHUL AMIT" is dinner, with Rahul and Amit. Notes get cut off, so
  /// the start of a name is enough if it can only be one person.
  ({List<String> people, String about}) namesIn(String? note) {
    if (note == null) return (people: const [], about: '');
    final who = <String>[], rest = <String>[];
    var afterMark = false;
    for (final part in note.replaceAll('###', ' ### ').split(RegExp(r'[\s,+&/]+'))) {
      if (part == '###') {
        afterMark = true;
        continue;
      }
      final t = part.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
      if (t.isEmpty) continue;
      final key = _person(t, afterMark);
      if (key == null) {
        rest.add(part);
      } else if (!who.contains(key)) {
        who.add(key);
      }
    }
    // "me" on its own isn't a name: "me" could be part of a sentence.
    if (who.length == 1 && who.single == meKey) return (people: const [], about: rest.join(' ').toLowerCase());
    while (rest.isNotEmpty && _joining.contains(rest.last.toLowerCase())) {
      rest.removeLast();
    }
    return (people: who, about: rest.join(' ').toLowerCase());
  }

  static const _joining = {'with', 'for', 'and', 'n', 'w', 'to', 'from', '-', 'of', 'at'};

  String? _person(String t, bool sure) {
    if (t == 'me' || t == 'myself') return meKey;
    final exact = [for (final p in people) if (p.key == t || _names(p).contains(t)) p.key];
    if (exact.length == 1) return exact.single;
    if (exact.isNotEmpty || t.length < (sure ? 1 : 3) || (!sure && _word(t))) return null;
    final starts = [for (final p in people) if (p.key.startsWith(t) || _names(p).any((n) => n.startsWith(t))) p.key];
    return starts.length == 1 ? starts.single : null;
  }

  static Iterable<String> _names(Known p) => p.name.toLowerCase().split(' ').map((n) => n.replaceAll(RegExp(r'[^a-z0-9]'), '')).where((n) => n.isNotEmpty).take(1);

  /// The start of an everyday word, which mustn't pass for a name.
  static bool _word(String t) => categoryFromText(t) != null || _everyday.any((w) => w.startsWith(t));
  static const _everyday = [
    'dinner', 'lunch', 'breakfast', 'snacks', 'chai', 'coffee', 'share', 'split', 'money', 'movie', 'auto', 'rent', 'room', 'recharge', 'grocery',
    'market', 'birthday', 'party', 'cash', 'return', 'thanks', 'medicine', 'ticket', 'train', 'petrol', 'water', 'milk', 'daily', 'mess', 'food',
    'night', 'morning', 'bill', 'online', 'order', 'gift', 'fees', 'print', 'cold', 'drink', 'juice', 'maggi', 'pizza', 'sharing', 'pani', 'paani',
  ];

  // ---------- a friend as the payee ----------

  /// The person you know that this money went to or came from. Banks cut names
  /// ("RAHUL KU") and UPI IDs ("rahul.k@ok"), so both may be shortened.
  ({String key, bool sure})? personNamed(String? payee, String? vpa) {
    final id = _id(vpa);
    if (id != null) {
      for (final p in people) {
        final own = _id(p.vpa);
        if (own != null && own == id) return (key: p.key, sure: true);
        if (own != null && id.length >= 7 && own.startsWith(id)) return (key: p.key, sure: true);
      }
    }
    final words = (payee ?? '').toLowerCase().split(RegExp(r'[^a-z0-9]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty || _shopWords.hasMatch(payee!)) return null;
    final full = [for (final p in people) if (p.name.contains(' ') && _sameName(p.name, payee)) p.key];
    if (full.length == 1) return (key: full.single, sure: true);
    final first = [for (final p in people) if (_names(p).firstOrNull == words.first) p.key];
    // Another Rahul may be a stranger, so ask.
    return first.length == 1 && words.length <= 3 ? (key: first.single, sure: false) : null;
  }

  static final _shopWords = RegExp(
      r'\b(store|stores|shop|dhaba|cafe|canteen|traders|trading|enterprises?|mart|kirana|medicals?|pharmacy|restaurant|hotel|foods?|sweets|bakery|services?|pvt|ltd|limited|company|co|electricals|mobile|recharge|tea|juice|corner|point|centre|center|general|provision|dairy|garments|salon|petrol|auto|cab)\b',
      caseSensitive: false);

  // ---------- how you sorted it before ----------

  ({List<String> people, String about, SpendCategory category, double sure, String why})? _fromPast(DateTime at, Paise amount, String? payee, String? vpa) {
    final groups = <String, List<(PastPayment, double)>>{};
    var total = .0, best = .0;
    for (final p in _past) {
      final same = samePayee(p.payee, p.vpa, payee, vpa);
      if (same < .5) continue;
      final age = at.difference(p.at).inDays.abs();
      final size = exp(-(log(max(amount, 1) / max(p.amount, 1))).abs() * .4);
      final day = p.at.weekday == at.weekday ? 1.1 : 1.0;
      final w = same * pow(.5, age / 60) * (.4 + .6 * size) * day;
      groups.putIfAbsent(_set(p.people), () => []).add((p, w));
      total += w;
      best = max(best, same);
    }
    if (groups.isEmpty || total == 0) return null;
    final sums = {for (final e in groups.entries) e.key: e.value.fold(.0, (a, x) => a + x.$2)};
    final top = groups[sums.entries.reduce((a, b) => b.value > a.value ? b : a).key]!..sort((a, b) => b.$2.compareTo(a.$2));
    final n = top.length;
    final share = sums[_set(top.first.$1.people)]! / total;
    final like = top.first.$1;
    return (
      people: like.people,
      about: _usual([for (final (p, _) in top) p.about]),
      category: like.category,
      sure: best * share * (1 - pow(.45, n)),
      why: n == 1 ? 'Same as last time' : 'Same as the last $n times',
    );
  }

  static String _set(List<String> people) => (people.where((p) => p != meKey).toList()..sort()).join(' ') + (people.isEmpty || people.contains(meKey) ? '' : ' !me');

  /// What you usually call it there, if you call it the same each time.
  static String _usual(List<String> abouts) {
    final n = <String, int>{};
    for (final a in abouts) {
      if (a.isNotEmpty) n[a.toLowerCase()] = (n[a.toLowerCase()] ?? 0) + 1;
    }
    if (n.isEmpty) return '';
    final top = n.entries.reduce((a, b) => b.value > a.value ? b : a);
    return top.value * 2 >= abouts.length ? abouts.firstWhere((a) => a.toLowerCase() == top.key) : '';
  }

  /// "dinn" -> "dinner", if you've written that before.
  String _whole(String about) {
    if (about.length < 3 || about.contains(' ')) return about;
    final words = {for (final p in _past) for (final w in p.about.toLowerCase().split(' ')) if (w.length > about.length && w.startsWith(about)) w, for (final w in _everyday) if (w.length > about.length && w.startsWith(about)) w};
    return words.length == 1 && about.length < 6 ? words.single : about;
  }

  // ---------- choices to offer ----------

  /// The groups you share with most, those for this payee first. Never holds
  /// "just you", which is always offered.
  List<List<String>> usualGroups({String? payee, String? vpa, SpendCategory? category, int limit = 3}) {
    final score = <String, double>{}, groups = <String, List<String>>{};
    final newest = _past.fold<DateTime?>(null, (a, p) => a == null || p.at.isAfter(a) ? p.at : a);
    for (final p in _past) {
      if (p.people.every((k) => k == meKey)) continue;
      final k = _set(p.people);
      groups.putIfAbsent(k, () => p.people);
      final near = samePayee(p.payee, p.vpa, payee, vpa) * 6 + (p.category == category && category != SpendCategory.other ? 1 : 0) + 1;
      score[k] = (score[k] ?? 0) + near * pow(.5, newest!.difference(p.at).inDays / 60);
    }
    final keys = score.keys.toList()..sort((a, b) => score[b]!.compareTo(score[a]!));
    return [for (final k in keys.take(limit)) groups[k]!];
  }

  /// A few past payments that say most about how you sort things, for the AI
  /// model: one per payee, newest first.
  List<PastPayment> examples(int n) {
    final seen = <String>{};
    return [
      for (final p in _past.toList()..sort((a, b) => b.at.compareTo(a.at)))
        if ((p.payee ?? '').isNotEmpty && seen.add(_plain(p.payee))) p,
    ].take(n).toList();
  }
}

/// How sure it is that two payments went to the same place, 0 to 1. The same
/// shop is written differently in a QR, in HDFC's statement and in SBI's, which
/// keeps only the first few letters.
double samePayee(String? nameA, String? vpaA, String? nameB, String? vpaB) {
  final a = _id(vpaA), b = _id(vpaB);
  if (a != null && b != null) {
    if (a == b) return 1;
    if (min(a.length, b.length) >= 7 && (a.startsWith(b) || b.startsWith(a))) return .95;
  }
  final x = _plain(nameA), y = _plain(nameB);
  if (x.length < 3 || y.length < 3) return 0;
  if (x == y) return a != null && b != null && _personal(a) && _personal(b) ? .6 : 1; // two people can share a name
  if (min(x.length, y.length) >= 6 && (x.startsWith(y) || y.startsWith(x))) return .9;
  return 0;
}

bool _sameName(String a, String b) {
  final x = _plain(a), y = _plain(b);
  return x == y || (min(x.length, y.length) >= 6 && (x.startsWith(y) || y.startsWith(x)));
}

/// Compared again and again while a statement is sorted, so kept.
String _plain(String? s) => s == null ? '' : _plains[s] ??= s.toLowerCase().replaceAll(_notPlain, '');
final _plains = <String, String>{};
final _notPlain = RegExp(r'[^a-z0-9]');

/// A UPI ID without the bank's part if that got cut off.
String? _id(String? vpa) {
  final v = vpa?.trim().toLowerCase() ?? '';
  return v.isEmpty ? null : v;
}

bool _personal(String vpa) => !_shopId.hasMatch(vpa);
final _shopId = RegExp(r'^(paytmqr|paytm-|bharatpe|q\d{6,}|gpay-|mab\.|vyapar|eazypay|merchant)');
