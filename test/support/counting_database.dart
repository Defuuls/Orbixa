import 'package:imageboard_database/imageboard_database.dart';
import 'package:sqlite3/sqlite3.dart';

/// A real in-memory database that counts how often the app reads it.
class ReadCounter {
  ReadCounter() {
    database = OrbixaDatabase.withConnection(
      _CountingConnection(sqlite3.openInMemory(), this),
    );
  }

  late final OrbixaDatabase database;
  int reads = 0;

  /// Reads made while [action] runs.
  Future<int> during(Future<void> Function() action) async {
    final before = reads;
    await action();
    return reads - before;
  }
}

class _CountingConnection implements Database {
  _CountingConnection(this._db, this._counter);

  final Database _db;
  final ReadCounter _counter;

  @override
  ResultSet select(String sql, [List<Object?> parameters = const []]) {
    _counter.reads++;
    return _db.select(sql, parameters);
  }

  @override
  void execute(String sql, [List<Object?> parameters = const []]) =>
      _db.execute(sql, parameters);

  @override
  PreparedStatement prepare(
    String sql, {
    bool persistent = false,
    bool vtab = true,
    bool checkNoTail = false,
  }) {
    if (sql.trimLeft().toUpperCase().startsWith('SELECT')) _counter.reads++;
    return _db.prepare(
      sql,
      persistent: persistent,
      vtab: vtab,
      checkNoTail: checkNoTail,
    );
  }

  @override
  int get userVersion => _db.userVersion;

  @override
  set userVersion(int value) => _db.userVersion = value;

  @override
  void dispose() => _db.dispose();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
