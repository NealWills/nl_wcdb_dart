import 'nl_wcdb_dart_types.dart';

/// Marks a model class for schema generation by nl_wcdb_dart_generator.
///
/// The table name defaults to the snake_case class name; [name] overrides it.
/// The class must extend the generated `_$<ClassName>` base and declare a
/// `part '<file>.nlwcdb.dart';` directive.
class NlWcdbEntity {
  const NlWcdbEntity({this.name});

  final String? name;
}

/// Marks a field as part of the primary key. Multiple marked fields form a
/// composite primary key.
class NlWcdbPrimaryKey {
  const NlWcdbPrimaryKey();
}

const NlWcdbPrimaryKey primaryKey = NlWcdbPrimaryKey();

/// Marks an integer primary key field as AUTOINCREMENT. On insert the column
/// is omitted when its value is null or 0, letting SQLite assign the rowid.
class NlWcdbAutoIncrement {
  const NlWcdbAutoIncrement();
}

const NlWcdbAutoIncrement autoIncrement = NlWcdbAutoIncrement();

/// Adds a NOT NULL constraint to the column.
class NlWcdbNotNull {
  const NlWcdbNotNull();
}

const NlWcdbNotNull notNull = NlWcdbNotNull();

/// Adds a UNIQUE constraint to the column.
class NlWcdbUnique {
  const NlWcdbUnique();
}

const NlWcdbUnique unique = NlWcdbUnique();

/// Overrides the column name; defaults to the snake_case field name.
class NlWcdbColumnName {
  const NlWcdbColumnName(this.name);

  final String name;
}

/// Excludes a field from the generated schema and mapping.
class NlWcdbIgnore {
  const NlWcdbIgnore();
}

const NlWcdbIgnore ignore = NlWcdbIgnore();

/// Declares an index on the table; repeatable on the class.
class NlWcdbIndex {
  const NlWcdbIndex(this.name, this.columns, {this.unique = false});

  final String name;
  final List<String> columns;
  final bool unique;
}

/// Declares a column-level foreign key with optional referential actions.
class NlWcdbReference {
  const NlWcdbReference(this.table, this.column, {this.onDelete, this.onUpdate});

  final String table;
  final String column;
  final NlWinqFkAction? onDelete;
  final NlWinqFkAction? onUpdate;
}
