import 'dart:async';
import 'dart:math';

import 'package:sqflite_sqlcipher/sqflite.dart';

/// Coordinates token rotation and session writes between Flutter engines.
/// SQLite holds only a temporary lease. Credentials remain in secure storage.
class AuthSessionLock {
  static const _leaseDuration = Duration(minutes: 2);
  static const _waitTimeout = Duration(minutes: 2, seconds: 5);
  static const _pollInterval = Duration(milliseconds: 100);

  Future<T> synchronized<T>(Future<T> Function() operation) async {
    final path = '${await getDatabasesPath()}/file_cast_auth_lock.db';
    final db = await openDatabase(
      path,
      version: 1,
      onCreate: (db, _) => db.execute(
        'CREATE TABLE auth_lock (id INTEGER PRIMARY KEY, owner TEXT NOT NULL, expires_at INTEGER NOT NULL)',
      ),
    );
    final owner =
        '${DateTime.now().microsecondsSinceEpoch}-${Random.secure().nextInt(1 << 32)}';
    final elapsed = Stopwatch()..start();

    while (true) {
      final acquired = await db.transaction((txn) async {
        final now = DateTime.now().millisecondsSinceEpoch;
        final expiry = now + _leaseDuration.inMilliseconds;
        await txn.rawInsert(
          'INSERT OR IGNORE INTO auth_lock (id, owner, expires_at) VALUES (1, ?, ?)',
          [owner, expiry],
        );
        await txn.rawUpdate(
          'UPDATE auth_lock SET owner = ?, expires_at = ? WHERE id = 1 AND expires_at <= ?',
          [owner, expiry, now],
        );
        final rows = await txn.query(
          'auth_lock',
          columns: ['owner'],
          where: 'id = 1',
        );
        return rows.single['owner'] == owner;
      });
      if (acquired) break;
      if (elapsed.elapsed >= _waitTimeout) {
        throw TimeoutException('La renovación de sesión sigue en curso.');
      }
      await Future<void>.delayed(_pollInterval);
    }

    try {
      return await operation();
    } finally {
      await db.delete(
        'auth_lock',
        where: 'id = 1 AND owner = ?',
        whereArgs: [owner],
      );
    }
  }
}
