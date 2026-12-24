import 'money.dart';

/// The key used for the app's owner in a note.
const meKey = 'me';

class Share {
  final String person; // lower-case key, e.g. "rahul" or "me"
  final Paise paise;
  const Share(this.person, this.paise);

  @override
  String toString() => '$person:$paise';
  @override
  bool operator ==(Object other) => other is Share && other.person == person && other.paise == paise;
  @override
  int get hashCode => Object.hash(person, paise);
}

class ParsedNote {
  final String description;
  final List<Share> shares;

  /// True when the note has no `###` part: the whole amount is yours.
  final bool personal;
  const ParsedNote(this.description, this.shares, this.personal);

  /// What comes back to you: everyone's share except your own.
  Paise get owedToMe =>
      shares.where((s) => s.person != meKey).fold(0, (a, s) => a + s.paise);
  Paise get myShare =>
      shares.where((s) => s.person == meKey).fold(0, (a, s) => a + s.paise);
}

/// Parses notes like:
///   "dinner at shop ### me rahul amit"      equal 3-way split
///   "groceries ### me rahul:200 amit:150"   exact amounts (rupees); `me` gets the rest
///   "groceries ### rahul:200 amit:150"      exact amounts; the rest is yours
///   "movie ### rahul amit"                  you paid for them; you owe nothing
///   "chai ### me rahul:20 amit"             fixed + equal split of the remainder
///
/// Equal splits are exact to the paisa: any leftover paise go to the first
/// people listed, so shares always add up to [total].
ParsedNote parseNote(String note, Paise total) {
  final at = note.indexOf('###');
  final rawDesc = (at < 0 ? note : note.substring(0, at)).trim();
  final description = rawDesc.isEmpty ? 'Untitled payment' : rawDesc;
  if (at < 0) {
    return ParsedNote(description, [Share(meKey, total)], true);
  }

  final tokens = note
      .substring(at + 3)
      .toLowerCase()
      .split(RegExp(r'[\s,]+'))
      .where((t) => t.isNotEmpty);

  final order = <String>[];
  final fixed = <String, Paise>{};
  final seen = <String>{};
  for (final t in tokens) {
    final parts = t.split(':');
    final key = parts[0].replaceAll(RegExp(r'[^a-z0-9_.\-]'), '');
    if (key.isEmpty || !seen.add(key)) continue;
    order.add(key);
    if (parts.length > 1) {
      final p = parseRupees(parts[1]);
      if (p != null) fixed[key] = p;
    }
  }
  if (order.isEmpty) {
    return ParsedNote(description, [Share(meKey, total)], true);
  }

  final fixedSum = fixed.values.fold<int>(0, (a, b) => a + b);
  final free = order.where((k) => !fixed.containsKey(k)).toList();
  final rest = (total - fixedSum).clamp(0, total);

  final shares = <Share>[];
  final each = free.isEmpty ? 0 : rest ~/ free.length;
  var leftover = free.isEmpty ? 0 : rest - each * free.length;
  for (final k in order) {
    if (fixed.containsKey(k)) {
      shares.add(Share(k, fixed[k]!));
    } else {
      final extra = leftover > 0 ? 1 : 0;
      leftover -= extra;
      shares.add(Share(k, each + extra));
    }
  }
  if (free.isEmpty && rest > 0 && !seen.contains(meKey)) {
    shares.insert(0, Share(meKey, rest));
  }
  return ParsedNote(description, shares, false);
}

/// "rahul" -> "Rahul"
String displayName(String key) =>
    key == meKey ? 'You' : (key.isEmpty ? key : key[0].toUpperCase() + key.substring(1));

/// A note taken apart for editing: what it was for, who was in, and any
/// exact amounts.
class SplitDraft {
  final String description; // as typed, may be empty
  final List<String> people; // keys in order, including "me" when listed
  final Map<String, Paise> fixed;
  const SplitDraft(this.description, this.people, this.fixed);
}

SplitDraft draftFromNote(String note) {
  final at = note.indexOf('###');
  if (at < 0) return SplitDraft(note.trim(), const [], const {});
  final people = <String>[];
  final fixed = <String, Paise>{};
  for (final t in note.substring(at + 3).toLowerCase().split(RegExp(r'[\s,]+'))) {
    final parts = t.split(':');
    final key = parts[0].replaceAll(RegExp(r'[^a-z0-9_.\-]'), '');
    if (key.isEmpty || people.contains(key)) continue;
    people.add(key);
    if (parts.length > 1) {
      final p = parseRupees(parts[1]);
      if (p != null) fixed[key] = p;
    }
  }
  return SplitDraft(note.substring(0, at).trim(), people, fixed);
}

/// Builds the stored note back from a draft. Just you (or nobody) means a
/// personal payment with no `###` part.
String noteFromDraft(String description, List<String> people, Map<String, Paise> fixed) {
  final desc = description.trim();
  if (people.isEmpty || (people.length == 1 && people.first == meKey && fixed.isEmpty)) return desc;
  String amount(Paise p) => p % 100 == 0 ? '${p ~/ 100}' : (p / 100).toStringAsFixed(2);
  final tokens = [for (final k in people) fixed.containsKey(k) ? '$k:${amount(fixed[k]!)}' : k];
  return '${desc.isEmpty ? '' : '$desc '}### ${tokens.join(' ')}';
}

/// "Rahul Kumar" -> "rahul.kumar", usable after `###`.
String keyFromName(String name) =>
    name.trim().toLowerCase().replaceAll(RegExp(r'\s+'), '.').replaceAll(RegExp(r'[^a-z0-9_.\-]'), '');
