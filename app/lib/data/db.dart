import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'models.dart';

/// Thin wrapper over the on-device SQLite database. Nothing leaves the phone.
class AppDb {
  AppDb._(this._db);
  final Database _db;

  static Future<AppDb> open() async {
    final path = p.join(await getDatabasesPath(), 'karmify.db');
    final db = await openDatabase(path, version: 1, onCreate: (db, _) async {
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
    });
    return AppDb._(db);
  }

  Future<List<Txn>> txns() async =>
      (await _db.query('txns', orderBy: 'at DESC, id DESC')).map(Txn.fromRow).toList();
  Future<List<Person>> people() async => (await _db.query('people', orderBy: 'name')).map(Person.fromRow).toList();
  Future<List<Entry>> entries() async => (await _db.query('entries', orderBy: 'at DESC')).map(Entry.fromRow).toList();

  /// Returns the new id, or null when this SMS was already imported.
  Future<int?> insertTxn(Txn t) async {
    final row = t.toRow()..remove('id');
    final id = await _db.insert('txns', row, conflictAlgorithm: ConflictAlgorithm.ignore);
    return id == 0 ? null : id;
  }

  Future<void> updateTxn(Txn t) => _db.update('txns', t.toRow()..remove('id'), where: 'id = ?', whereArgs: [t.id]);

  Future<void> upsertPerson(Person p) =>
      _db.insert('people', p.toRow(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> addEntry(Entry e) => _db.insert('entries', e.toRow()..remove('id'));

  /// Replaces all split entries of one transaction in a single step.
  Future<void> replaceSplits(int txnId, List<Entry> entries) => _db.transaction((tx) async {
        await tx.delete('entries', where: 'txn_id = ? AND kind = ?', whereArgs: [txnId, 'split']);
        for (final e in entries) {
          await tx.insert('entries', e.toRow()..remove('id'));
        }
      });

  Future<String?> meta(String k) async {
    final r = await _db.query('meta', where: 'k = ?', whereArgs: [k]);
    return r.isEmpty ? null : r.first['v'] as String?;
  }

  Future<void> setMeta(String k, String? v) => v == null
      ? _db.delete('meta', where: 'k = ?', whereArgs: [k])
      : _db.insert('meta', {'k': k, 'v': v}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> wipe() => _db.transaction((tx) async {
        for (final t in ['people', 'txns', 'entries', 'meta']) {
          await tx.delete(t);
        }
      });
}
