import 'dart:convert';

import '../core/categories.dart';
import '../core/money.dart';

/// What a transaction is.
/// - payment: money out, can be split with people
/// - income: money in (salary, a friend paying you back, ...)
/// - transfer: between two of your own accounts
enum TxnKind { payment, income, transfer }

/// One movement of money in or out of your accounts.
class Txn {
  final int? id;
  final DateTime at;
  final Paise amount;
  final bool isDebit;
  final String source; // 'sms' | 'app' | 'manual'
  final String? bank;
  final String? account;
  final String? vpa;
  final String? counterparty;
  final String? reference;
  final String? note; // raw note, e.g. "dinner ### me rahul". null = untagged
  final String? via; // UPI app used, when known
  final int? smsId;
  final Paise myShare;
  final TxnKind kind;
  final int? accountId; // money left (or, for income, arrived in) this account
  final int? toAccountId; // transfers only
  final SpendCategory? category; // payments only

  const Txn({
    this.id,
    required this.at,
    required this.amount,
    required this.isDebit,
    required this.source,
    this.bank,
    this.account,
    this.vpa,
    this.counterparty,
    this.reference,
    this.note,
    this.via,
    this.smsId,
    this.myShare = 0,
    this.kind = TxnKind.payment,
    this.accountId,
    this.toAccountId,
    this.category,
  });

  bool get tagged => note != null;
  bool get isPayment => kind == TxnKind.payment;
  bool get isTransfer => kind == TxnKind.transfer;
  bool get isIncome => kind == TxnKind.income;

  /// Who you paid or who paid you, as best we know.
  String get party => counterparty ?? vpa ?? (isDebit ? 'Payment' : 'Received');

  Map<String, Object?> toRow() => {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'amount': amount,
        'debit': isDebit ? 1 : 0,
        'source': source,
        'bank': bank,
        'account': account,
        'vpa': vpa,
        'counterparty': counterparty,
        'reference': reference,
        'note': note,
        'via': via,
        'sms_id': smsId,
        'my_share': myShare,
        'kind': kind.name,
        'account_id': accountId,
        'to_account_id': toAccountId,
        'category': category?.name,
      };

  static Txn fromRow(Map<String, Object?> r) => Txn(
        id: r['id'] as int?,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        amount: r['amount'] as int,
        isDebit: (r['debit'] as int) == 1,
        source: r['source'] as String,
        bank: r['bank'] as String?,
        account: r['account'] as String?,
        vpa: r['vpa'] as String?,
        counterparty: r['counterparty'] as String?,
        reference: r['reference'] as String?,
        note: r['note'] as String?,
        via: r['via'] as String?,
        smsId: r['sms_id'] as int?,
        myShare: (r['my_share'] as int?) ?? 0,
        kind: TxnKind.values.asNameMap()[r['kind'] as String? ?? ''] ?? (r['debit'] == 1 ? TxnKind.payment : TxnKind.income),
        accountId: r['account_id'] as int?,
        toAccountId: r['to_account_id'] as int?,
        category: SpendCategory.byName(r['category'] as String?),
      );

  Txn copyWith({String? note, Paise? myShare, String? via, String? counterparty, String? vpa, SpendCategory? category}) =>
      _copy(note: note, myShare: myShare, via: via, counterparty: counterparty, vpa: vpa, category: category);

  /// Same transaction, moved to another account (null: no account).
  Txn withAccount(int? id) => _copy(accountId: () => id);

  Txn _copy({String? note, Paise? myShare, String? via, String? counterparty, String? vpa, int? Function()? accountId, SpendCategory? category}) => Txn(
        id: id,
        at: at,
        amount: amount,
        isDebit: isDebit,
        source: source,
        bank: bank,
        account: account,
        vpa: vpa ?? this.vpa,
        counterparty: counterparty ?? this.counterparty,
        reference: reference,
        note: note ?? this.note,
        via: via ?? this.via,
        smsId: smsId,
        myShare: myShare ?? this.myShare,
        kind: kind,
        accountId: accountId != null ? accountId() : this.accountId,
        toAccountId: toAccountId,
        category: category ?? this.category,
      );
}

/// The two top lines of a payment's card: who was paid (the name from the QR
/// or receipt) and, smaller, what you wrote. With no name, what you wrote
/// moves up.
({String title, String? about}) paymentTitle(Txn t) {
  final note = t.note ?? '';
  final cut = note.indexOf('###');
  final about = (cut < 0 ? note : note.substring(0, cut)).trim();
  final name = [t.counterparty, t.vpa].map((s) => s?.trim() ?? '').firstWhere((s) => s.isNotEmpty, orElse: () => '');
  if (name.isEmpty) return (title: about.isEmpty ? 'Payment' : about, about: null);
  return (title: name, about: about.isEmpty || about.toLowerCase() == name.toLowerCase() ? null : about);
}

enum AccountKind {
  bank('Bank', 'Savings or current account'),
  cash('Cash', 'Money in your wallet'),
  wallet('Wallet', 'Paytm, Amazon Pay, ...'),
  card('Credit card', 'Spending you pay back later');

  const AccountKind(this.label, this.hint);
  final String label;
  final String hint;
}

/// Where your money sits: a bank account, cash, a wallet or a credit card.
class Account {
  final int? id;
  final String name;
  final AccountKind kind;
  final String? last4;
  final Paise opening; // balance when you added it (for cards: what was due, as negative)
  final int color;
  final bool archived;
  const Account({this.id, required this.name, required this.kind, this.last4, this.opening = 0, this.color = 0, this.archived = false});

  /// "HDFC ••4321"
  String get label => last4 == null || last4!.isEmpty ? name : '$name ••$last4';

  Map<String, Object?> toRow() => {
        'id': id,
        'name': name,
        'kind': kind.name,
        'last4': last4,
        'opening': opening,
        'color': color,
        'archived': archived ? 1 : 0,
      };
  static Account fromRow(Map<String, Object?> r) => Account(
        id: r['id'] as int?,
        name: r['name'] as String,
        kind: AccountKind.values.asNameMap()[r['kind'] as String] ?? AccountKind.bank,
        last4: r['last4'] as String?,
        opening: r['opening'] as int,
        color: r['color'] as int,
        archived: r['archived'] == 1,
      );
}

class Person {
  final String key; // lower-case, as typed after ###
  final String name;
  final String? vpa;
  final int color; // index into the avatar palette
  const Person(this.key, this.name, {this.vpa, this.color = 0});

  Map<String, Object?> toRow() => {'key': key, 'name': name, 'vpa': vpa, 'color': color};
  static Person fromRow(Map<String, Object?> r) =>
      Person(r['key'] as String, r['name'] as String, vpa: r['vpa'] as String?, color: (r['color'] as int?) ?? 0);

  Person copyWith({String? name, String? vpa}) => Person(key, name ?? this.name, vpa: vpa ?? this.vpa, color: color);
}

/// A change to what someone owes you. Positive: they owe you more.
/// A person's balance is the sum of their entries.
class Entry {
  final int? id;
  final String person;
  final Paise amount;
  final int? txnId;
  final String kind; // 'split' | 'settle' | 'received' | 'they_paid'
  final DateTime at;
  final String? memo;
  const Entry({this.id, required this.person, required this.amount, this.txnId, required this.kind, required this.at, this.memo});

  Map<String, Object?> toRow() => {
        'id': id,
        'person': person,
        'amount': amount,
        'txn_id': txnId,
        'kind': kind,
        'at': at.millisecondsSinceEpoch,
        'memo': memo,
      };
  static Entry fromRow(Map<String, Object?> r) => Entry(
        id: r['id'] as int?,
        person: r['person'] as String,
        amount: r['amount'] as int,
        txnId: r['txn_id'] as int?,
        kind: r['kind'] as String,
        at: DateTime.fromMillisecondsSinceEpoch(r['at'] as int),
        memo: r['memo'] as String?,
      );
}

/// A payment started from Karmify and handed to a UPI app, waiting for the
/// app's reply or for you to confirm whether it went through.
class PendingPayment {
  final Paise amount;
  final String note;
  final String payee;
  final String vpa;
  final DateTime startedAt;
  final String? via; // UPI app label
  final int? accountId;
  final SpendCategory? category;
  const PendingPayment(this.amount, this.note, this.payee, this.vpa, this.startedAt, {this.via, this.accountId, this.category});

  /// The same payment, started again now. The start time is what tells two
  /// payments apart, so it's kept to the millisecond, as it is when saved.
  PendingPayment again() =>
      PendingPayment(amount, note, payee, vpa, DateTime.fromMillisecondsSinceEpoch(DateTime.now().millisecondsSinceEpoch),
          via: via, accountId: accountId, category: category);

  Map<String, Object?> toJson() => {
        'amount': amount,
        'note': note,
        'payee': payee,
        'vpa': vpa,
        'at': startedAt.millisecondsSinceEpoch,
        'via': via,
        'account': accountId,
        'category': category?.name,
      };
  /// Reads the saved list. Before 0.4.0 only one payment was kept, as a map.
  static List<PendingPayment> decodeList(String? raw) => switch (raw == null ? null : jsonDecode(raw)) {
        final Map<String, dynamic> one => [fromJson(one)],
        final List<dynamic> many => [for (final m in many) fromJson(m as Map<String, dynamic>)],
        _ => const [],
      };
  static String encodeList(List<PendingPayment> all) => jsonEncode([for (final p in all) p.toJson()]);

  static PendingPayment fromJson(Map<String, dynamic> j) => PendingPayment(
      j['amount'] as int, j['note'] as String, j['payee'] as String, j['vpa'] as String,
      DateTime.fromMillisecondsSinceEpoch(j['at'] as int),
      via: j['via'] as String?,
      accountId: j['account'] as int?,
      category: SpendCategory.byName(j['category'] as String?));
}
