import 'categories.dart';
import 'guess.dart';
import 'money.dart';
import 'note_parser.dart';

/// What the phone's AI model said about a payment. A part it got wrong, or
/// made up, is null.
typedef ModelAnswer = ({String? about, SpendCategory? category, List<String>? people});

const _days = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Asks about one payment, showing how you sorted similar ones. Small models do
/// best with a few examples and a fixed form to copy.
String modelPrompt({required DateTime at, required Paise amount, required String payee, String? note, required List<Known> people, required List<PastPayment> examples}) {
  String clean(String s) => s.replaceAll(RegExp(r'[|\n]'), ' ').trim();
  final b = StringBuffer()
    ..writeln('You sort the UPI payments of a student living in a hostel in India.')
    ..writeln('Say what the last payment was probably for, its category, and who shared it.')
    ..writeln('Categories: ${[for (final c in SpendCategory.values) c.name].join(', ')}')
    ..writeln('People: ${[meKey, for (final p in people.take(20)) p.key].join(', ')}')
    ..writeln('If nothing suggests others, people is: me')
    ..writeln();
  if (examples.isNotEmpty) {
    b.writeln('shop | amount | day | note = what for | category | people');
  }
  for (final e in examples) {
    b.writeln('${clean(e.payee!)} | ${e.amount ~/ 100} | ${_days[e.at.weekday - 1]} | - = '
        '${e.about.isEmpty ? e.category.name : clean(e.about)} | ${e.category.name} | ${e.people.isEmpty ? meKey : e.people.join(' ')}');
  }
  b.write('${clean(payee)} | ${amount ~/ 100} | ${_days[at.weekday - 1]} | ${note == null ? '-' : clean(note)} =');
  return '$b';
}

/// Reads "lunch | food | me rahul". Only people you know count, so it can't
/// make anyone up, and it never gets to change an amount.
ModelAnswer? readModelAnswer(String? text, List<Known> people) {
  final line = (text ?? '').split('\n').map((l) => l.trim()).where((l) => l.contains('|')).firstOrNull;
  if (line == null) return null;
  final parts = line.substring(line.lastIndexOf('=') + 1).split('|').map((p) => p.trim().toLowerCase()).toList();
  if (parts.length < 2) return null;
  final last3 = parts.length > 3 ? parts.sublist(parts.length - 3) : parts;
  final about = last3[0].replaceAll(RegExp(r'[^a-z0-9 &\-]'), '').trim();
  final category = SpendCategory.byName(last3[1].replaceAll(RegExp('[^a-z]'), ''));
  List<String>? who;
  if (last3.length > 2) {
    final names = last3[2].split(RegExp(r'[\s,]+')).where((n) => n.isNotEmpty).toList();
    final known = {meKey, for (final p in people) p.key};
    if (names.isNotEmpty && names.every(known.contains)) {
      who = names.toSet().toList();
      if (who.length == 1 && who.single == meKey) who = const [];
    }
  }
  return (
    about: about.isEmpty || about.length > 30 || about.split(' ').length > 4 || about == category?.name ? null : about,
    category: category,
    people: who,
  );
}
