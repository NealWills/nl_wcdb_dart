import '../nl_wcdb_dart.dart';

/// Marker implemented by every generated model base class (`_$<ClassName>`).
abstract interface class NlWcdbModel {}

/// Schema and mapping of a model, emitted by nl_wcdb_dart_generator.
abstract class NlWcdbModelDefinition<T extends NlWcdbModel> {
  const NlWcdbModelDefinition();

  String get tableName;
  List<NlWcdbColumn> get columns;
  List<String> get primaryKey => const <String>[];
  List<NlWinqForeignKey> get foreignKeys => const <NlWinqForeignKey>[];
  List<NlWinqCreateIndex> get indexes => const <NlWinqCreateIndex>[];

  Map<String, Object?> toMap(T model);
  T fromMap(Map<String, Object?> row);
}

/// Type-keyed registry of model definitions. Register each generated
/// definition once at startup before using the model API on a database.
class NlWcdbModels {
  NlWcdbModels._();

  static final Map<Type, NlWcdbModelDefinition<NlWcdbModel>> _definitions =
      <Type, NlWcdbModelDefinition<NlWcdbModel>>{};

  static void register<T extends NlWcdbModel>(
    NlWcdbModelDefinition<T> definition,
  ) {
    _definitions[T] = definition;
  }

  static NlWcdbModelDefinition<T> definitionOf<T extends NlWcdbModel>() {
    final NlWcdbModelDefinition<NlWcdbModel>? definition = _definitions[T];
    if (definition == null) {
      throw StateError(
        'model $T is not registered; call NlWcdbModels.register first',
      );
    }
    return definition as NlWcdbModelDefinition<T>;
  }
}

/// A SQL condition fragment plus its positional bind arguments.
/// Combine with `&` (AND) and `|` (OR).
class NlWcdbCondition {
  const NlWcdbCondition(this.sql, [this.arguments = const <Object?>[]]);

  final String sql;
  final List<Object?> arguments;

  NlWcdbCondition operator &(NlWcdbCondition other) {
    return NlWcdbCondition(
      '($sql) AND (${other.sql})',
      <Object?>[...arguments, ...other.arguments],
    );
  }

  NlWcdbCondition operator |(NlWcdbCondition other) {
    return NlWcdbCondition(
      '($sql) OR (${other.sql})',
      <Object?>[...arguments, ...other.arguments],
    );
  }
}

/// An ORDER BY term produced by `<Model>Props.<column>.asc()` / `.desc()`.
class NlWcdbOrder {
  const NlWcdbOrder(this.sql);

  final String sql;
}

Object? _encodeValue(Object? value) {
  if (value is DateTime) {
    return value.millisecondsSinceEpoch;
  }
  if (value is bool) {
    return value ? 1 : 0;
  }
  return value;
}

/// Typed column reference. `operator ==` must return bool in Dart, so
/// equality conditions use [equals] instead of `==`.
class NlWcdbColumnRef<T> {
  const NlWcdbColumnRef(this.name);

  final String name;

  NlWcdbCondition equals(T value) {
    return NlWcdbCondition('$name = ?', <Object?>[_encodeValue(value)]);
  }

  NlWcdbCondition notEquals(T value) {
    return NlWcdbCondition('$name <> ?', <Object?>[_encodeValue(value)]);
  }

  NlWcdbCondition isNull() => NlWcdbCondition('$name IS NULL');

  NlWcdbCondition isNotNull() => NlWcdbCondition('$name IS NOT NULL');

  /// An empty [values] list matches no rows.
  NlWcdbCondition inList(List<T> values) {
    if (values.isEmpty) {
      return const NlWcdbCondition('0 = 1');
    }
    final String placeholders = List<String>.filled(values.length, '?').join(', ');
    return NlWcdbCondition(
      '$name IN ($placeholders)',
      values.map(_encodeValue).toList(),
    );
  }

  NlWcdbOrder asc() => NlWcdbOrder('$name ASC');

  NlWcdbOrder desc() => NlWcdbOrder('$name DESC');
}

/// Numeric column reference with comparison conditions.
class NlWcdbNumColumnRef<T extends num> extends NlWcdbColumnRef<T> {
  const NlWcdbNumColumnRef(super.name);

  NlWcdbCondition greaterThan(T value) {
    return NlWcdbCondition('$name > ?', <Object?>[value]);
  }

  NlWcdbCondition greaterThanOrEqual(T value) {
    return NlWcdbCondition('$name >= ?', <Object?>[value]);
  }

  NlWcdbCondition lessThan(T value) {
    return NlWcdbCondition('$name < ?', <Object?>[value]);
  }

  NlWcdbCondition lessThanOrEqual(T value) {
    return NlWcdbCondition('$name <= ?', <Object?>[value]);
  }

  NlWcdbCondition between(T low, T high) {
    return NlWcdbCondition('$name BETWEEN ? AND ?', <Object?>[low, high]);
  }
}

/// Text column reference with LIKE conditions.
class NlWcdbTextColumnRef extends NlWcdbColumnRef<String> {
  const NlWcdbTextColumnRef(super.name);

  NlWcdbCondition like(String pattern) {
    return NlWcdbCondition('$name LIKE ?', <Object?>[pattern]);
  }
}

/// DateTime column reference; values bind as epoch milliseconds.
class NlWcdbDateTimeColumnRef extends NlWcdbColumnRef<DateTime> {
  const NlWcdbDateTimeColumnRef(super.name);

  NlWcdbCondition greaterThan(DateTime value) {
    return NlWcdbCondition('$name > ?', <Object?>[_encodeValue(value)]);
  }

  NlWcdbCondition lessThan(DateTime value) {
    return NlWcdbCondition('$name < ?', <Object?>[_encodeValue(value)]);
  }
}

/// Model-bound CRUD on a database. Definitions must be registered via
/// [NlWcdbModels.register] first.
///
/// Method names differ from the WINQ extension (`insertModel` vs `insert`)
/// because Dart resolves extension conflicts by receiver type, not argument
/// types; sharing names would make existing WINQ call sites ambiguous.
extension NlWcdbModelApi on NlWcdbDatabase {
  /// Creates the model table (if not exists) and its indexes.
  Future<void> createTableOf<T extends NlWcdbModel>() async {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    await createTable(
      NlWinqCreateTable(
        definition.tableName,
        definition.columns,
        ifNotExists: true,
        primaryKey: definition.primaryKey,
        foreignKeys: definition.foreignKeys,
      ),
    );
    for (final NlWinqCreateIndex index in definition.indexes) {
      await createIndex(
        NlWinqCreateIndex(
          index.name,
          index.table,
          index.columns,
          unique: index.unique,
          ifNotExists: true,
        ),
      );
    }
  }

  Future<void> insertModel<T extends NlWcdbModel>(T model) {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    return insertMany(definition.tableName, <Map<String, Object?>>[
      definition.toMap(model),
    ]);
  }

  /// Inserts all models in one channel call and one transaction.
  Future<void> insertAll<T extends NlWcdbModel>(List<T> models) {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    return insertMany(definition.tableName, models.map(definition.toMap).toList());
  }

  Future<List<T>> objects<T extends NlWcdbModel>({
    NlWcdbCondition? where,
    List<NlWcdbOrder> orderBy = const <NlWcdbOrder>[],
    int? limit,
    int? offset,
  }) async {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    final StringBuffer buffer = StringBuffer('SELECT * FROM ${definition.tableName}');
    final List<Object?> arguments = <Object?>[];
    if (where != null) {
      buffer.write(' WHERE ${where.sql}');
      arguments.addAll(where.arguments);
    }
    if (orderBy.isNotEmpty) {
      buffer.write(' ORDER BY ${orderBy.map((NlWcdbOrder o) => o.sql).join(', ')}');
    }
    if (limit != null) {
      buffer.write(' LIMIT $limit');
    }
    if (offset != null) {
      buffer.write(' OFFSET $offset');
    }
    final List<Map<String, Object?>> rows = await query(buffer.toString(), arguments);
    return rows.map(definition.fromMap).toList();
  }

  Future<void> updateModel<T extends NlWcdbModel>(
    T model, {
    NlWcdbCondition? where,
  }) {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    final NlWinqUpdate update = NlWinqUpdate(definition.tableName, definition.toMap(model));
    if (where != null) {
      update.where(where.sql, where.arguments);
    }
    return execute(update.sql, update.arguments);
  }

  Future<void> deleteModel<T extends NlWcdbModel>({NlWcdbCondition? where}) {
    final NlWcdbModelDefinition<T> definition = NlWcdbModels.definitionOf<T>();
    final NlWinqDelete delete = NlWinqDelete(definition.tableName);
    if (where != null) {
      delete.where(where.sql, where.arguments);
    }
    return execute(delete.sql, delete.arguments);
  }
}
