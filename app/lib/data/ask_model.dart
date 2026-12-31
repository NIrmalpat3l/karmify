import '../core/guess.dart';
import '../core/model_prompt.dart';
import '../core/money.dart';
import '../platform/phone_model.dart';

/// Asks the phone's AI model what a payment was for and who shared it, showing
/// it how you sorted others. Null if it said nothing useful.
Future<ModelAnswer?> askModel(Guesser guesser, {required DateTime at, required Paise amount, required String payee, String? note}) async {
  final people = guesser.people, examples = guesser.examples(20);
  final a = readModelAnswer(await PhoneModel.ask(modelPrompt(at: at, amount: amount, payee: payee, note: note, people: people, examples: examples)), people);
  // With hardly any of your payments to go by, who shared it would be made up.
  return a == null ? null : (about: a.about, category: a.category, people: examples.length < 3 ? null : a.people);
}
