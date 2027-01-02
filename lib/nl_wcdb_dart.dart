import 'package:flutter/services.dart';

import 'src/nl_wcdb_dart_guard.dart';

export 'src/nl_wcdb_dart_annotations.dart';
export 'src/nl_wcdb_dart_model.dart';
export 'src/nl_wcdb_dart_orm.dart';
export 'src/nl_wcdb_dart_winq.dart';

/// Entry point of the nl_wcdb_dart plugin.
class NlWcdb {
  NlWcdb._();

  static const MethodChannel _channel = MethodChannel('nl_wcdb');

  /// Opens (or creates) the database at [path].
  ///
  /// When [cipherKey] is non-null the database is encrypted with it. The same
  /// key must be supplied on every subsequent open of an encrypted database.
  static Future<NlWcdbDatabase> open(String path, {String? cipherKey}) async {
    final int? id = await _channel.invokeMethod<int>('open', <String, Object?>{
      'path': path,
      'cipherKey': cipherKey,
    });
    return NlWcdbDatabase._(id!);
  }
}

/// An open WCDB database.
///
/// All operations run on one dedicated serial thread on the native side, so
/// concurrent calls from Dart are safe.
class NlWcdbDatabase {
  NlWcdbDatabase._(this._id);

  final int _id;
  final Map<String, List<Map<String, Object?>>> _schemaCache =
      <String, List<Map<String, Object?>>>{};

  static final RegExp _ddl = RegExp(r'^\s*(CREATE|ALTER|DROP)\b', caseSensitive: false);

  /// Executes [sql] with optional positional [arguments].
  ///
  /// Supported argument types: null, int, double, String, Uint8List.
  /// INSERT/REPLACE statements binding NULL into a primary key column are
  /// rejected before reaching the native side with a [PlatformException] of
  /// code `null_primary_key` naming the table, column and row.
  Future<void> execute(String sql, [List<Object?> arguments = const []]) async {
    if (_ddl.hasMatch(sql)) {
      _schemaCache.clear();
    }
    await NlWcdbInsertGuard.checkNullPrimaryKey(query, sql, arguments, _schemaCache);
    return NlWcdb._channel.invokeMethod<void>('execute', <String, Object?>{
      'id': _id,
      'sql': sql,
      'arguments': arguments,
    });
  }

  /// Inserts [rows] into [table] in one channel call and one transaction.
  ///
  /// The column set is taken from the first row; every row must carry the
  /// same keys. An empty batch is a no-op. On failure the whole batch is
  /// rolled back and the error rethrown. Inside [runInTransaction] the batch
  /// joins the outer transaction instead of starting its own.
  /// The null primary key guard applies to every row.
  Future<void> insertMany(String table, List<Map<String, Object?>> rows) async {
    if (rows.isEmpty) {
      return;
    }
    final List<String> columns = rows.first.keys.toList();
    for (final Map<String, Object?> row in rows) {
      if (row.length != columns.length || !columns.every(row.containsKey)) {
        throw ArgumentError(
          'insertMany requires identical column sets in every row',
        );
      }
    }
    final List<List<Object?>> values = rows
        .map(
          (Map<String, Object?> row) =>
              columns.map((String column) => row[column]).toList(),
        )
        .toList();
    await NlWcdbInsertGuard.checkNullPrimaryKeyRows(
      query,
      table,
      columns,
      values,
      _schemaCache,
    );
    return NlWcdb._channel.invokeMethod<void>('insertMany', <String, Object?>{
      'id': _id,
      'table': table,
      'columns': columns,
      'rows': values,
    });
  }

  /// Runs [sql] and returns all rows as column-name keyed maps.
  ///
  /// Supported argument types: null, int, double, String, Uint8List.
  Future<List<Map<String, Object?>>> query(
    String sql, [
    List<Object?> arguments = const [],
  ]) async {
    final List<Object?>? rows = await NlWcdb._channel.invokeListMethod<Object?>(
      'query',
      <String, Object?>{'id': _id, 'sql': sql, 'arguments': arguments},
    );
    if (rows == null) {
      return <Map<String, Object?>>[];
    }
    return rows
        .map(
          (Object? row) =>
              (row! as Map<Object?, Object?>).cast<String, Object?>(),
        )
        .toList();
  }

  /// Runs [action] inside a BEGIN/COMMIT transaction.
  ///
  /// On error the transaction is rolled back and the original error is
  /// rethrown, even if the rollback itself fails. Nested transactions are not
  /// supported.
  Future<T> runInTransaction<T>(Future<T> Function() action) async {
    await execute('BEGIN');
    try {
      final T result = await action();
      await execute('COMMIT');
      return result;
    } catch (_) {
      try {
        await execute('ROLLBACK');
      } catch (_) {
        // A failed rollback must not mask the original action error.
      }
      rethrow;
    }
  }

  /// Repairs a corrupted database.
  ///
  /// iOS only. On Android this throws a [PlatformException] with code
  /// `unsupported`.
  Future<void> repair() {
    return NlWcdb._channel.invokeMethod<void>('repair', <String, Object?>{
      'id': _id,
    });
  }

  /// Backs up the database.
  ///
  /// Each call writes one full material file, alternating between
  /// `<database file name>-first.material` and `<database file name>-last.material`
  /// in the database's directory, plus `<database file name>-incremental.material`
  /// for incremental backup data.
  /// iOS only. On Android this throws a [PlatformException] with code
  /// `unsupported`.
  Future<void> backup() {
    return NlWcdb._channel.invokeMethod<void>('backup', <String, Object?>{
      'id': _id,
    });
  }

  /// Closes the database. Further operations on this instance fail.
  Future<void> close() {
    return NlWcdb._channel.invokeMethod<void>('close', <String, Object?>{
      'id': _id,
    });
  }
}
