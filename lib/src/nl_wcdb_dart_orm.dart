import '../nl_wcdb_dart.dart';

/// ORM column definition; same shape as the WINQ column definition.
typedef NlWcdbColumn = NlWinqColumn;

/// ORM column type; same values as the WINQ column type.
typedef NlWcdbColumnType = NlWinqType;

/// A table schema with Map-based CRUD on top of the SQL API.
///
/// [primaryKey] declares a table-level (possibly composite) primary key;
/// [foreignKeys] declares table-level foreign key constraints; [indexes]
/// are created by [create] with the same `ifNotExists` flag.
class NlWcdbTable {
  NlWcdbTable(
    this.name,
    this.columns, {
    this.primaryKey = const <String>[],
    this.foreignKeys = const <NlWinqForeignKey>[],
    this.indexes = const <NlWinqCreateIndex>[],
  });

  final String name;
  final List<NlWcdbColumn> columns;
  final List<String> primaryKey;
  final List<NlWinqForeignKey> foreignKeys;
  final List<NlWinqCreateIndex> indexes;

  Future<void> create(NlWcdbDatabase db, {bool ifNotExists = false}) async {
    await db.createTable(
      NlWinqCreateTable(
        name,
        columns,
        ifNotExists: ifNotExists,
        primaryKey: primaryKey,
        foreignKeys: foreignKeys,
      ),
    );
    for (final NlWinqCreateIndex index in indexes) {
      await db.createIndex(
        NlWinqCreateIndex(
          index.name,
          index.table,
          index.columns,
          unique: index.unique,
          ifNotExists: ifNotExists || index.ifNotExists,
        ),
      );
    }
  }

  Future<void> drop(NlWcdbDatabase db, {bool ifExists = false}) {
    return db.dropTable(NlWinqDropTable(name, ifExists: ifExists));
  }

  Future<void> insert(NlWcdbDatabase db, Map<String, Object?> row) {
    return db.insert(NlWinqInsert(name, row));
  }

  Future<void> insertMany(NlWcdbDatabase db, List<Map<String, Object?>> rows) {
    return db.insertMany(name, rows);
  }

  Future<List<Map<String, Object?>>> query(
    NlWcdbDatabase db, {
    String? where,
    List<Object?> arguments = const [],
    String? orderBy,
    bool descending = false,
    int? limit,
    int? offset,
  }) {
    final NlWinqSelect select = NlWinqSelect(name);
    if (where != null) {
      select.where(where, arguments);
    }
    if (orderBy != null) {
      select.orderBy(orderBy, descending: descending);
    }
    if (limit != null) {
      select.limit(limit, offset: offset);
    }
    return db.select(select);
  }

  Future<void> update(
    NlWcdbDatabase db,
    Map<String, Object?> values, {
    String? where,
    List<Object?> arguments = const [],
  }) {
    final NlWinqUpdate update = NlWinqUpdate(name, values);
    if (where != null) {
      update.where(where, arguments);
    }
    return db.update(update);
  }

  Future<void> delete(
    NlWcdbDatabase db, {
    String? where,
    List<Object?> arguments = const [],
  }) {
    final NlWinqDelete delete = NlWinqDelete(name);
    if (where != null) {
      delete.where(where, arguments);
    }
    return db.delete(delete);
  }
}

/// Typed model access over a table via toMap/fromMap callbacks.
class NlWcdbDao<T> {
  NlWcdbDao({
    required this.table,
    required this.toMap,
    required this.fromMap,
  });

  final NlWcdbTable table;
  final Map<String, Object?> Function(T model) toMap;
  final T Function(Map<String, Object?> row) fromMap;

  Future<void> insert(NlWcdbDatabase db, T model) {
    return table.insert(db, toMap(model));
  }

  Future<void> insertAll(NlWcdbDatabase db, List<T> models) {
    return table.insertMany(db, models.map(toMap).toList());
  }

  Future<List<T>> query(
    NlWcdbDatabase db, {
    String? where,
    List<Object?> arguments = const [],
    String? orderBy,
    bool descending = false,
    int? limit,
    int? offset,
  }) async {
    final List<Map<String, Object?>> rows = await table.query(
      db,
      where: where,
      arguments: arguments,
      orderBy: orderBy,
      descending: descending,
      limit: limit,
      offset: offset,
    );
    return rows.map(fromMap).toList();
  }

  Future<void> update(
    NlWcdbDatabase db,
    T model, {
    String? where,
    List<Object?> arguments = const [],
  }) {
    return table.update(db, toMap(model), where: where, arguments: arguments);
  }

  Future<void> delete(
    NlWcdbDatabase db, {
    String? where,
    List<Object?> arguments = const [],
  }) {
    return table.delete(db, where: where, arguments: arguments);
  }
}
