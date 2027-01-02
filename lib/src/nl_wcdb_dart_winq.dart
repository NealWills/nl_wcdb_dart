import 'dart:typed_data';

import '../nl_wcdb_dart.dart';

export 'nl_wcdb_dart_types.dart';

/// Column value types supported by WINQ table definitions.
enum NlWinqType { integer, real, text, blob }

extension on NlWinqFkAction {
  String get sqlName {
    switch (this) {
      case NlWinqFkAction.cascade:
        return 'CASCADE';
      case NlWinqFkAction.setNull:
        return 'SET NULL';
      case NlWinqFkAction.setDefault:
        return 'SET DEFAULT';
      case NlWinqFkAction.restrict:
        return 'RESTRICT';
      case NlWinqFkAction.noAction:
        return 'NO ACTION';
    }
  }
}

/// Column-level foreign key: `REFERENCES table(column)` with optional
/// referential actions.
class NlWinqReference {
  const NlWinqReference(this.table, this.column, {this.onDelete, this.onUpdate});

  final String table;
  final String column;
  final NlWinqFkAction? onDelete;
  final NlWinqFkAction? onUpdate;

  String get definition {
    final StringBuffer buffer = StringBuffer('REFERENCES $table($column)');
    if (onDelete != null) {
      buffer.write(' ON DELETE ${onDelete!.sqlName}');
    }
    if (onUpdate != null) {
      buffer.write(' ON UPDATE ${onUpdate!.sqlName}');
    }
    return buffer.toString();
  }
}

/// Table-level foreign key constraint, covering composite keys.
class NlWinqForeignKey {
  const NlWinqForeignKey(
    this.columns,
    this.referencesTable,
    this.referencesColumns, {
    this.onDelete,
    this.onUpdate,
  });

  final List<String> columns;
  final String referencesTable;
  final List<String> referencesColumns;
  final NlWinqFkAction? onDelete;
  final NlWinqFkAction? onUpdate;

  String get definition {
    final StringBuffer buffer = StringBuffer(
      'FOREIGN KEY (${columns.join(', ')}) '
      'REFERENCES $referencesTable(${referencesColumns.join(', ')})',
    );
    if (onDelete != null) {
      buffer.write(' ON DELETE ${onDelete!.sqlName}');
    }
    if (onUpdate != null) {
      buffer.write(' ON UPDATE ${onUpdate!.sqlName}');
    }
    return buffer.toString();
  }
}

/// A column definition for [NlWinqCreateTable].
class NlWinqColumn {
  const NlWinqColumn(
    this.name,
    this.type, {
    this.primaryKey = false,
    this.autoIncrement = false,
    this.notNull = false,
    this.unique = false,
    this.defaultValue,
    this.references,
  });

  final String name;
  final NlWinqType type;
  final bool primaryKey;
  final bool autoIncrement;
  final bool notNull;
  final bool unique;
  final Object? defaultValue;
  final NlWinqReference? references;

  String get definition {
    final StringBuffer buffer = StringBuffer('$name ${type.sqlName}');
    if (primaryKey) {
      buffer.write(' PRIMARY KEY');
    }
    if (autoIncrement) {
      buffer.write(' AUTOINCREMENT');
    }
    if (notNull) {
      buffer.write(' NOT NULL');
    }
    if (unique) {
      buffer.write(' UNIQUE');
    }
    if (defaultValue != null) {
      buffer.write(' DEFAULT ${_literal(defaultValue)}');
    }
    if (references != null) {
      buffer.write(' ${references!.definition}');
    }
    return buffer.toString();
  }

  static String _literal(Object? value) {
    if (value == null) {
      return 'NULL';
    }
    if (value is num) {
      return '$value';
    }
    if (value is String) {
      return "'${value.replaceAll("'", "''")}'";
    }
    if (value is Uint8List) {
      final String hex = value
          .map((int byte) => byte.toRadixString(16).padLeft(2, '0'))
          .join();
      return "X'$hex'";
    }
    throw ArgumentError('unsupported default value type: ${value.runtimeType}');
  }
}

extension on NlWinqType {
  String get sqlName {
    switch (this) {
      case NlWinqType.integer:
        return 'INTEGER';
      case NlWinqType.real:
        return 'REAL';
      case NlWinqType.text:
        return 'TEXT';
      case NlWinqType.blob:
        return 'BLOB';
    }
  }
}

/// SELECT builder: columns / where / join / order / limit+offset.
///
/// Names and condition fragments are inserted into SQL as written; bind values
/// are passed as positional arguments. Calling [where] again replaces the
/// previous condition.
class NlWinqSelect {
  NlWinqSelect(this._table);

  final String _table;
  List<String> _columns = const <String>[];
  String? _where;
  List<Object?> _whereArguments = const <Object?>[];
  final List<String> _joins = <String>[];
  final List<String> _orderBy = <String>[];
  int? _limit;
  int? _offset;

  NlWinqSelect columns(List<String> columns) {
    _columns = columns;
    return this;
  }

  NlWinqSelect where(String condition, [List<Object?> arguments = const []]) {
    _where = condition;
    _whereArguments = arguments;
    return this;
  }

  NlWinqSelect join(String table, {required String on, String type = 'INNER'}) {
    _joins.add('$type JOIN $table ON $on');
    return this;
  }

  NlWinqSelect orderBy(String column, {bool descending = false}) {
    _orderBy.add('$column ${descending ? 'DESC' : 'ASC'}');
    return this;
  }

  NlWinqSelect limit(int limit, {int? offset}) {
    _limit = limit;
    _offset = offset;
    return this;
  }

  String get sql {
    final StringBuffer buffer = StringBuffer(
      'SELECT ${_columns.isEmpty ? '*' : _columns.join(', ')} FROM $_table',
    );
    for (final String join in _joins) {
      buffer.write(' $join');
    }
    if (_where != null) {
      buffer.write(' WHERE $_where');
    }
    if (_orderBy.isNotEmpty) {
      buffer.write(' ORDER BY ${_orderBy.join(', ')}');
    }
    if (_limit != null) {
      buffer.write(' LIMIT $_limit');
    }
    if (_offset != null) {
      buffer.write(' OFFSET $_offset');
    }
    return buffer.toString();
  }

  List<Object?> get arguments => _whereArguments;
}

/// INSERT builder from a column-name keyed row.
class NlWinqInsert {
  NlWinqInsert(this._table, this._values) {
    if (_values.isEmpty) {
      throw ArgumentError('insert requires at least one column value');
    }
  }

  final String _table;
  final Map<String, Object?> _values;

  String get sql {
    final String columns = _values.keys.join(', ');
    final String placeholders = List<String>.filled(_values.length, '?').join(', ');
    return 'INSERT INTO $_table ($columns) VALUES ($placeholders)';
  }

  List<Object?> get arguments => _values.values.toList();
}

/// UPDATE builder; bound arguments are the SET values followed by the WHERE
/// arguments.
class NlWinqUpdate {
  NlWinqUpdate(this._table, this._values) {
    if (_values.isEmpty) {
      throw ArgumentError('update requires at least one column value');
    }
  }

  final String _table;
  final Map<String, Object?> _values;
  String? _where;
  List<Object?> _whereArguments = const <Object?>[];

  NlWinqUpdate where(String condition, [List<Object?> arguments = const []]) {
    _where = condition;
    _whereArguments = arguments;
    return this;
  }

  String get sql {
    final String assignments = _values.keys
        .map((String column) => '$column = ?')
        .join(', ');
    final String where = _where == null ? '' : ' WHERE $_where';
    return 'UPDATE $_table SET $assignments$where';
  }

  List<Object?> get arguments => <Object?>[..._values.values, ..._whereArguments];
}

/// DELETE builder.
class NlWinqDelete {
  NlWinqDelete(this._table);

  final String _table;
  String? _where;
  List<Object?> _whereArguments = const <Object?>[];

  NlWinqDelete where(String condition, [List<Object?> arguments = const []]) {
    _where = condition;
    _whereArguments = arguments;
    return this;
  }

  String get sql {
    final String where = _where == null ? '' : ' WHERE $_where';
    return 'DELETE FROM $_table$where';
  }

  List<Object?> get arguments => _whereArguments;
}

/// CREATE TABLE builder.
///
/// [primaryKey] declares a table-level (possibly composite) primary key;
/// it must not be combined with column-level `primaryKey` flags.
class NlWinqCreateTable {
  NlWinqCreateTable(
    this._table,
    this._columns, {
    this.ifNotExists = false,
    this.primaryKey = const <String>[],
    this.foreignKeys = const <NlWinqForeignKey>[],
  }) {
    if (_columns.isEmpty) {
      throw ArgumentError('create table requires at least one column');
    }
    if (primaryKey.isNotEmpty &&
        _columns.any((NlWinqColumn column) => column.primaryKey)) {
      throw ArgumentError(
        'use either column-level primaryKey or table-level primaryKey, not both',
      );
    }
  }

  final String _table;
  final List<NlWinqColumn> _columns;
  final bool ifNotExists;
  final List<String> primaryKey;
  final List<NlWinqForeignKey> foreignKeys;

  String get sql {
    final String prefix = ifNotExists ? 'IF NOT EXISTS ' : '';
    final List<String> parts = _columns
        .map((NlWinqColumn column) => column.definition)
        .toList();
    if (primaryKey.isNotEmpty) {
      parts.add('PRIMARY KEY (${primaryKey.join(', ')})');
    }
    for (final NlWinqForeignKey foreignKey in foreignKeys) {
      parts.add(foreignKey.definition);
    }
    return 'CREATE TABLE $prefix$_table (${parts.join(', ')})';
  }

  List<Object?> get arguments => const <Object?>[];
}

/// DROP TABLE builder.
class NlWinqDropTable {
  NlWinqDropTable(this._table, {this.ifExists = false});

  final String _table;
  final bool ifExists;

  String get sql {
    final String prefix = ifExists ? 'IF EXISTS ' : '';
    return 'DROP TABLE $prefix$_table';
  }

  List<Object?> get arguments => const <Object?>[];
}

/// CREATE INDEX builder.
class NlWinqCreateIndex {
  NlWinqCreateIndex(
    this.name,
    this.table,
    this.columns, {
    this.unique = false,
    this.ifNotExists = false,
  }) {
    if (columns.isEmpty) {
      throw ArgumentError('create index requires at least one column');
    }
  }

  final String name;
  final String table;
  final List<String> columns;
  final bool unique;
  final bool ifNotExists;

  String get sql {
    final String uniquePrefix = unique ? 'UNIQUE ' : '';
    final String prefix = ifNotExists ? 'IF NOT EXISTS ' : '';
    return 'CREATE ${uniquePrefix}INDEX $prefix$name ON $table(${columns.join(', ')})';
  }

  List<Object?> get arguments => const <Object?>[];
}

/// DROP INDEX builder.
class NlWinqDropIndex {
  NlWinqDropIndex(this.name, {this.ifExists = false});

  final String name;
  final bool ifExists;

  String get sql {
    final String prefix = ifExists ? 'IF EXISTS ' : '';
    return 'DROP INDEX $prefix$name';
  }

  List<Object?> get arguments => const <Object?>[];
}

/// Runs WINQ builders directly on a database.
extension NlWcdbWinq on NlWcdbDatabase {
  Future<List<Map<String, Object?>>> select(NlWinqSelect select) {
    return query(select.sql, select.arguments);
  }

  Future<void> insert(NlWinqInsert insert) {
    return execute(insert.sql, insert.arguments);
  }

  Future<void> update(NlWinqUpdate update) {
    return execute(update.sql, update.arguments);
  }

  Future<void> delete(NlWinqDelete delete) {
    return execute(delete.sql, delete.arguments);
  }

  Future<void> createTable(NlWinqCreateTable create) {
    return execute(create.sql);
  }

  Future<void> dropTable(NlWinqDropTable drop) {
    return execute(drop.sql);
  }

  Future<void> createIndex(NlWinqCreateIndex index) {
    return execute(index.sql);
  }

  Future<void> dropIndex(NlWinqDropIndex index) {
    return execute(index.sql);
  }
}
