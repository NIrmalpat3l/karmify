import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/categories.dart';
import 'models.dart';

/// Thin wrapper over the on-device SQLite database. Nothing leaves the phone.
class AppDb {
  AppDb._(this._db);
  final Database _db;

  static Future<AppDb> open() async {
    final path = p.join(await getDatabasesPath(), 'karmify.db');
    final db = await openDatabase(path, version: 4, onUpgrade: (db, from, _) async {
      if (from < 2) await _addAccounts(db);
      if (from < 3) await _addCategories(db);
      if (from < 4) await _addImports(db);
    }, onCreate: (db, _) async {
      await db.execute('''CREATE TABLE people(
        key TEXT PRIMARY KEY, name TEXT NOT NULL, vpa TEXT, color INTEGER NOT NULL DEFAULT 0)''');
      await db.execute('''CREATE TABLE txns(
        id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, amount INTEGER NOT NULL,
        debit INTEGER NOT NULL, source TEXT NOT NULL, bank TEXT, account TEXT, vpa TEXT,
        counterparty TEXT, reference TEXT, note TEXT, via TEXT, sms_id INTEGER UNIQUE,
        my_share INTEGER NOT NULL DEFAULT 0)''');
      await db.execute('''CREATE TABLE entries(
        id INTEGER PRIMARY KEY AUTOINCREMENT, person TEXT NOT NULL, amount INTEGER NOT NULL,
        txn_id INTEGER, kind TEXT NOT NULL, at INTEGER NOT NULL, memo TEXT)''');
      await db.execute('CREATE TABLE meta(k TEXT PRIMARY KEY, v TEXT)');
      await db.execute('CREATE INDEX idx_entries_txn ON entries(txn_id)');
      await _addAccounts(db);
      await _addCategories(db);
      await _addImports(db);
    });
    return AppDb._(db);
  }

  /// Version 2: accounts, and a kind for every transaction.
  static Future<void> _addAccounts(Database db) async {
    await db.execute('''CREATE TABLE accounts(
      id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, kind TEXT NOT NULL, last4 TEXT,
      opening INTEGER NOT NULL DEFAULT 0, color INTEGER NOT NULL DEFAULT 0, archived INTEGER NOT NULL DEFAULT 0)''');
    await db.execute("ALTER TABLE txns ADD COLUMN kind TEXT NOT NULL DEFAULT 'payment'");
    await db.execute('ALTER TABLE txns ADD COLUMN account_id INTEGER');
    await db.execute('ALTER TABLE txns ADD COLUMN to_account_id INTEGER');
    await db.execute("UPDATE txns SET kind = 'income' WHERE debit = 0");
  }

  /// Version 3: a category for every payment, guessed for the ones already
  /// there from their note and payee.
  static Future<void> _addCategories(Database db) async {
    await db.execute('ALTER TABLE txns ADD COLUMN category TEXT');
    final rows = await db.query('txns', columns: ['id', 'note', 'counterparty', 'vpa'], where: "kind = 'payment'");
    for (final r in rows) {
      final note = r['note'] as String?;
      final desc = note == null ? null : (note.contains('###') ? note.substring(0, note.indexOf('###')) : note);
      final c = guessCategory(description: desc, payee: r['counterparty'] as String?, vpa: r['vpa'] as String?);
      await db.update('txns', {'category': c.name}, where: 'id = ?', whereArgs: [r['id']]);
    }
  }

  /// Version 4: which statement lines have been imported, so importing the same
  /// statement again adds nothing twice.
  static Future<void> _addImports(Database db) async {
    await db.execute('CREATE TABLE imported(key TEXT PRIMARY KEY, txn_id INTEGER NOT NULL)');
    await db.execute('ALTER TABLE txns ADD COLUMN narration TEXT');
  }

  Future<Map<String, int>> imported() async =>
      {for (final r in await _db.query('imported')) r['key'] as String: r['txn_id'] as int};

  /// Runs [work] in a single step: all of it is saved, or none.
  Future<T> all<T>(Future<T> Function(Transaction tx) work) => _db.transaction(work);

  Future<List<Account>> accounts() async => (await _db.query('accounts', orderBy: 'archived, id')).map(Account.fromRow).toList();

  Future<int> saveAccount(Account a) async {
    if (a.id == null) return _db.insert('accounts', a.toRow()..remove('id'));
    await _db.update('accounts', a.toRow()..remove('id'), where: 'id = ?', whereArgs: [a.id]);
    return a.id!;
  }

  Future<void> deleteAccount(int id) => _db.delete('accounts', where: 'id = ?', whereArgs: [id]);

  /// Deletes a transaction and the splits that came from it.
  Future<void> deleteTxn(int id) => _db.transaction((tx) async {
        await tx.delete('entries', where: 'txn_id = ?', whereArgs: [id]);
        await tx.delete('imported', where: 'txn_id = ?', whereArgs: [id]);
        await tx.delete('txns', where: 'id = ?', whereArgs: [id]);
      });

  Future<List<Txn>> txns() async =>
      (await _db.query('txns', orderBy: 'at DESC, id DESC')).map(Txn.fromRow).toList();
  Future<List<Person>> people() async => (await _db.query('people', orderBy: 'name')).map(Person.fromRow).toList();
  Future<List<Entry>> entries() async => (await _db.query('entries', orderBy: 'at DESC')).map(Entry.fromRow).toList();

  /// Returns the new id.
  Future<int?> insertTxn(Txn t) async {
    final row = t.toRow()..remove('id');
    final id = await _db.insert('txns', row, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id == 0 ? null : id;
  }

  Future<void> updateTxn(Txn t) => _db.update('txns', t.toRow()..remove('id'), where: 'id = ?', whereArgs: [t.id]);

  Future<void> upsertPerson(Person p) =>
      _db.insert('people', p.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> addEntry(Entry e) => _db.insert('entries', e.toRow()..remove('id'));

  /// Saves [t] and its new splits in a single step. False if it's gone, so no
  /// one is left owing for a payment that no longer exists.
  Future<bool> retag(Txn t, List<Entry> entries) => _db.transaction((tx) async {
        if (await tx.update('txns', t.toRow()..remove('id'), where: 'id = ?', whereArgs: [t.id]) == 0) return false;
        await tx.delete('entries', where: 'txn_id = ? AND kind = ?', whereArgs: [t.id, 'split']);
        for (final e in entries) {
          await tx.insert('entries', e.toRow()..remove('id'));
        }
        return true;
      });

  /// Adds a payment together with its splits.
  Future<int> insertPayment(Txn t, List<Entry> Function(int id) splits) => _db.transaction((tx) => insertIn(tx, t, splits));

  static Future<int> insertIn(Transaction tx, Txn t, List<Entry> Function(int id) splits) async {
    final id = await tx.insert('txns', t.toRow()..remove('id'));
    for (final e in splits(id)) {
      await tx.insert('entries', e.toRow()..remove('id'));
    }
    return id;
  }

  Future<String?> meta(String k) async {
    final r = await _db.query('meta', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> setMeta(String k, String? v) => v == null
      ? _db.delete('meta', where: 'k = ?', whereArgs: [k])
      : _db.insert('meta', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  /// Changes one value in a single step, so two open Karmify windows can't
  /// overwrite each other. Returns what was saved.
  Future<String?> editMeta(String k, String? Function(String? now) edit) => _db.transaction((tx) async {
        final r = await tx.query('meta', where: 'k = ?', whereArgs: [k]);
        final v = edit(r.isEmpty ? null : r.first['v'] as String?);
        if (v == null) {
          await tx.delete('meta', where: 'k = ?', whereArgs: [k]);
        } else {
          await tx.insert('meta', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);
        }
        return v;
      });

  /// Turns a waiting payment into a saved one in a single step, so it can't be
  /// saved twice or lost halfway. [take] removes it from the saved waiting list,
  /// or returns null if it's no longer there; then nothing changes. Returns the
  /// new id and what's still waiting.
  Future<({int id, String? waiting})?> settle(
          ({String? left})? Function(String? now) take, Txn t, List<Entry> Function(int id) splits) =>
      _db.transaction((tx) async {
        final r = await tx.query('meta', where: 'k = ?', whereArgs: ['pending']);
        final taken = take(r.isEmpty ? null : r.first['v'] as String?);
        if (taken == null) return null;
        if (taken.left == null) {
          await tx.delete('meta', where: 'k = ?', whereArgs: ['pending']);
        } else {
          await tx.update('meta', {'v': taken.left}, where: 'k = ?', whereArgs: ['pending']);
        }
        return (id: await insertIn(tx, t, splits), waiting: taken.left);
      });

  Future<void> wipe() => _db.transaction((tx) async {
        for (final t in ['people', 'txns', 'entries', 'meta', 'accounts', 'imported']) {
          await tx.delete(t);
        }
      });
}
