import '../nl_wcdb_dart.dart';

/// ORM column definition; same shape as the WINQ column definition.
typedef NlWcdbColumn = NlWinqColumn;

/// ORM column type; same values as the WINQ column type.
typedef NlWcdbColumnType = NlWinqType;

/// A table schema with Map-based CRUD on top of the SQL API.
class NlWcdbTable {
  NlWcdbTable(this.name, this.columns);

  final String name;
  final List<NlWcdbColumn> columns;

  Future<void> create(NlWcdbDatabase db, {bool ifNotExists = false}) {
    return db.createTable(
      NlWinqCreateTable(name, columns, ifNotExists: ifNotExists),
    );
  }

  Future<void> drop(NlWcdbDatabase db, {bool ifExists = false}) {
    return db.dropTable(NlWinqDropTable(name, ifExists: ifExists));
  }

  Future<void> insert(NlWcdbDatabase db, Map<String, Object?> row) {
    return db.insert(NlWinqInsert(name, row));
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
