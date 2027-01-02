![NL ToolFor WCDB_Dart](NLToolForWcdbDart@1x.png)

# NL_TOOL_FOR_WCDB_DART

[![Tests](https://github.com/NealWills/nl_wcdb_dart/actions/workflows/tests.yml/badge.svg)](https://github.com/NealWills/nl_wcdb_dart/actions/workflows/tests.yml)
[![Version](https://img.shields.io/badge/version-0.7.0-blue?logo=semver&logoColor=white)](pubspec.yaml)
[![License](https://img.shields.io/badge/license-BSD--3--Clause-blue?logo=opensourceinitiative&logoColor=white)](LICENSE)
[![Platform](https://img.shields.io/badge/platform-iOS%2015%2B%20%7C%20Android-blue?logo=flutter&logoColor=white)](#platform-requirements)
[![Dart](https://img.shields.io/badge/Dart-%5E3.14-0175C2?logo=dart&logoColor=white)](pubspec.yaml)
[![WCDB](https://img.shields.io/badge/WCDB-2.1.x-2ea44f?logo=sqlite&logoColor=white)](https://github.com/Tencent/wcdb)
[![Style](https://img.shields.io/badge/style-flutter__lints-40c4ff?logo=dart&logoColor=white)](https://pub.dev/packages/flutter_lints)
[![Distribution](https://img.shields.io/badge/distribution-git%20%7C%20path-lightgrey?logo=github&logoColor=black)](#installation)

Flutter plugin wrapping [Tencent WCDB](https://github.com/Tencent/wcdb) for iOS and
Android. Consumed via git or path dependency (not published on pub.dev).

## Features

- SQL-level API: `execute` / `query` with positional bind arguments
  (null, int, double, String, Uint8List).
- Batch insert: `insertMany` carries the whole batch in ONE channel call and
  ONE native transaction, reusing a single prepared statement on both platforms.
- Encryption: optional cipher key on `open`.
- Transactions: Dart-side `runInTransaction` (BEGIN / COMMIT / ROLLBACK).
- Repair and backup: native on iOS; not available on Android (see matrix below).
- WINQ (common subset): Dart-side query builders for select / insert / update /
  delete / create table / drop table / create index / drop index, generating
  SQL + bind arguments. Table definitions support column- and table-level
  foreign keys (with referential actions), composite primary keys and indexes.
- ORM: Dart-side table schemas with Map-based CRUD and a typed DAO via
  toMap/fromMap callbacks.
- Model-binding ORM with code generation: annotate model classes, run
  `build_runner`, and get schemas, mappings and compile-time-checked typed
  column conditions generated into a part file (see below).
- Null primary key protection: INSERT/REPLACE statements binding NULL into a
  primary key column are rejected before reaching the native side with
  `PlatformException(code: "null_primary_key")` naming table, column and row.

All database reads and writes run on one dedicated serial thread per platform
(iOS serial `DispatchQueue`, Android single-thread `Executor`), so concurrent calls
from Dart are safe.

## Platform requirements

| Platform | Requirement |
| --- | --- |
| iOS | 15.0+; Flutter Swift Package Manager support enabled (on by default in current Flutter). WCDB is integrated via SPM (`Tencent/wcdb`, `from: "2.1.16"`, product `WCDBSwift`); the podspec does not carry WCDB. |
| Android | minSdk 24; `com.tencent.wcdb:compat:2.1.15` from `mavenCentral()`. |

Unsupported platforms: only iOS and Android are supported. Builds for other
platforms (web, desktop) are rejected by the Flutter tooling; calling the API
there at runtime throws `MissingPluginException`.

## Installation

```yaml
dependencies:
  nl_wcdb_dart:
    git:
      url: https://github.com/NealWills/nl_wcdb_dart.git
    # or: path: ../nl_wcdb_dart
```

## Usage

```dart
import 'dart:typed_data';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

final db = await NlWcdb.open('/path/to/app.db');
// Encrypted:
final secure = await NlWcdb.open('/path/to/secure.db', cipherKey: 'secret');

await db.execute(
  'CREATE TABLE demo (id INTEGER PRIMARY KEY, name TEXT, data BLOB)',
);
await db.execute(
  'INSERT INTO demo VALUES (?, ?, ?)',
  <Object?>[1, 'alice', Uint8List.fromList([1, 2, 3])],
);

final rows = await db.query('SELECT * FROM demo WHERE id > ?', <Object?>[0]);
// rows: List<Map<String, Object?>> keyed by column name.

final count = await db.runInTransaction<int>(() async {
  await db.execute('INSERT INTO demo VALUES (?, ?, ?)', <Object?>[2, 'bob', null]);
  return 2;
});
// On error inside the action the transaction is rolled back and the error rethrown.

await db.close();
```

### Batch insert

```dart
await db.insertMany('demo', [
  {'id': 10, 'name': 'a', 'data': null},
  {'id': 11, 'name': 'b', 'data': Uint8List.fromList([1, 2])},
]);
// One channel call, one native transaction, one prepared statement reused
// for every row. Empty batch = no-op. Every row must carry the same keys.
// On failure the whole batch is rolled back and the error rethrown.
// Inside runInTransaction the batch joins the outer transaction.
// The null primary key guard applies to every row.
```

### Repair and backup (iOS only)

```dart
await db.repair();   // checks integrity; retrieves and deposits data if corrupted
await db.backup();   // each call writes ONE full material file, alternating between
                     // "<db file name>-first.material" and "<db file name>-last.material"
                     // in the database's directory, plus "-incremental.material"
                     // for incremental backup data (WCDB native behavior)
```

On Android both throw `PlatformException` with code `unsupported`.

### WINQ (common subset)

Builders produce SQL plus positional bind arguments; run them through
`execute`/`query` or the convenience extension methods on `NlWcdbDatabase`.
Names and condition fragments are inserted as written, values are always bound.

```dart
final select = NlWinqSelect('demo')
    .columns(['id', 'name'])
    .join('other', on: 'demo.id = other.demo_id')
    .where('score > ?', [60])
    .orderBy('id', descending: true)
    .limit(10, offset: 20);
final rows = await db.select(select);

await db.insert(NlWinqInsert('demo', {'id': 3, 'name': 'carol'}));
await db.update(NlWinqUpdate('demo', {'name': 'x'}).where('id = ?', [1]));
await db.delete(NlWinqDelete('demo').where('id = ?', [2]));

await db.createTable(NlWinqCreateTable('demo', [
  const NlWinqColumn('id', NlWinqType.integer, primaryKey: true),
  const NlWinqColumn('name', NlWinqType.text, notNull: true),
], ifNotExists: true));
await db.dropTable(NlWinqDropTable('demo', ifExists: true));

// Foreign keys, composite primary keys and indexes:
await db.createTable(NlWinqCreateTable('child', [
  const NlWinqColumn('parent_id', NlWinqType.integer, notNull: true),
  const NlWinqColumn('seq', NlWinqType.integer, notNull: true),
  const NlWinqColumn('value', NlWinqType.real),
], primaryKey: ['parent_id', 'seq'], foreignKeys: [
  const NlWinqForeignKey(['parent_id'], 'demo', ['id'],
      onDelete: NlWinqFkAction.cascade),
], ifNotExists: true));
// Column-level alternative:
//   NlWinqColumn('parent_id', NlWinqType.integer,
//       references: NlWinqReference('demo', 'id', onDelete: NlWinqFkAction.cascade))
await db.createIndex(
    NlWinqCreateIndex('idx_child_seq', 'child', ['seq'], ifNotExists: true));
await db.dropIndex(NlWinqDropIndex('idx_child_seq', ifExists: true));
```

Foreign key enforcement is per-connection: execute `PRAGMA foreign_keys = ON`
after every `open` if you rely on `ON DELETE CASCADE`.

Advanced WINQ syntax (CTE, window functions, structured expression trees) is not
covered by this subset.

### ORM

```dart
final table = NlWcdbTable('demo', [
  const NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true),
  const NlWcdbColumn('name', NlWcdbColumnType.text),
]);

await table.create(db, ifNotExists: true);
await table.insert(db, {'id': 1, 'name': 'alice'});
final rows = await table.query(db, where: 'id > ?', arguments: [0]);
await table.update(db, {'name': 'b'}, where: 'id = ?', arguments: [1]);
await table.delete(db, where: 'id = ?', arguments: [1]);

// Typed models via toMap/fromMap:
final dao = NlWcdbDao<DemoModel>(
  table: table,
  toMap: (model) => model.toMap(),
  fromMap: DemoModel.fromMap,
);
await dao.insert(db, model);
final models = await dao.query(db);

// Batch paths (one channel call, one transaction):
await table.insertMany(db, [
  {'id': 1, 'name': 'a'},
  {'id': 2, 'name': 'b'},
]);
await dao.insertAll(db, models);
```

Column constraints: `primaryKey`, `autoIncrement`, `notNull`, `unique`,
`defaultValue`, `references`. `NlWcdbTable` also accepts `primaryKey`
(composite), `foreignKeys` and `indexes`; `create()` creates the indexes with
the same `ifNotExists` flag. No code generation is involved at this layer.

### Model-binding ORM (code generation)

The `generator/` companion package emits schema, mapping and typed column
references from annotated model classes — no hand-written toMap/fromMap.

```yaml
dev_dependencies:
  build_runner: ^2.17.2
  nl_wcdb_dart_generator:
    git:
      url: https://github.com/NealWills/nl_wcdb_dart.git
      path: generator
    # or: path: ../nl_wcdb_dart/generator
```

```dart
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

part 'track_model.nlwcdb.dart';

@NlWcdbEntity(name: 'track')
@NlWcdbIndex('idx_track_seq', ['seq'])
class TrackModel extends _$TrackModel {
  @primaryKey
  @autoIncrement
  int id = 0;

  @notNull
  int seq = 0;

  @notNull
  DateTime startedAt = DateTime.fromMillisecondsSinceEpoch(0);

  DateTime? endedAt;
}
```

Run `dart run build_runner build` after every model change (the generated
`*.nlwcdb.dart` part files are committed). Then register each generated
definition once at startup and use the model API:

```dart
NlWcdbModels.register(const TrackModelDefinition());

await db.createTableOf<TrackModel>();          // if-not-exists + indexes
await db.insertModel(track);                   // autoincrement id omitted when 0/null
await db.insertAll(tracks);                    // one channel call via insertMany
final tracks = await db.objects<TrackModel>(
  where: TrackModelProps.seq.greaterThan(0) & TrackModelProps.endedAt.isNull(),
  orderBy: [TrackModelProps.seq.asc()],
  limit: 100,
);
await db.updateModel(track, where: TrackModelProps.id.equals(track.id));
await db.deleteModel<TrackModel>(where: TrackModelProps.id.equals(id));
```

Annotations: `@NlWcdbEntity(name:)`, `@primaryKey`, `@autoIncrement`,
`@notNull`, `@unique`, `@NlWcdbColumnName('...')`, `@ignore`, class-level
`@NlWcdbIndex(name, columns, unique:)` (repeatable) and
`@NlWcdbReference(table, column, onDelete:, onUpdate:)`. Multiple `@primaryKey`
fields form a composite primary key.

Supported field types: `int`, `double`, `String`, `bool` (stored as 0/1),
`DateTime` (stored as epoch milliseconds), `Uint8List`, and their nullable
forms. Column names default to snake_case. Models need an unnamed constructor
without required parameters.

Typed conditions: Dart's `operator ==` must return `bool`, so equality uses
`.equals()` (like drift). Available: `equals`, `notEquals`, `isNull`,
`isNotNull`, `inList`, numeric `greaterThan` / `greaterThanOrEqual` /
`lessThan` / `lessThanOrEqual` / `between`, text `like`, DateTime
`greaterThan` / `lessThan`; combine with `&` (AND) and `|` (OR). Typed column
references live on the generated `<Model>Props` class (Dart statics are not
inherited, so they cannot hang off the model class itself).

Model API names differ from the WINQ extension (`insertModel` vs `insert`)
because Dart resolves extension conflicts by receiver type, not argument types.

## Feature matrix

| Feature | iOS | Android |
| --- | --- | --- |
| execute / query (all value types incl. blob) | yes | yes |
| insertMany (one call, one transaction, prepared statement reuse) | yes | yes |
| Encryption | yes | yes |
| Transactions | yes | yes |
| WINQ subset / ORM / model codegen (Dart-side) | yes | yes |
| repair | yes | no (`unsupported`) |
| backup | yes | no (`unsupported`) |

Notes:

- WCDB's Java layer has no repair/backup bindings, hence the Android gap.
- Bind argument indexes are 1-based on both platforms.
- Errors surface as `PlatformException(code: "wcdb_error", message: ...)`.

## Version pins

- iOS: `Tencent/wcdb` SPM `from: "2.1.16"` (2.1.x line). The plugin uses the
  internal `WCDB_Private` C bridge for raw SQL; re-verify bridge symbols and the
  module name when upgrading WCDB.
- Android: `com.tencent.wcdb:compat:2.1.15`.
- Upstream repository: https://github.com/Tencent/wcdb

## Example

The `example/` app exercises open (plain/encrypted), create/insert (incl. null and
blob), query, transaction commit/rollback, batch insert (incl. rollback and
transaction nesting), repair, backup and close. `example/lib/model_demo.dart`
demonstrates the annotated model workflow (composite primary key, foreign key
cascade, index, nullable columns); its generated part file is committed. Run it
on a simulator/device with `flutter run` from `example/`.

## License

This plugin is licensed under the BSD 3-Clause License (see [LICENSE](LICENSE)).

WCDB itself is a separate work, also BSD 3-Clause licensed by Tencent. Apps that
redistribute WCDB (e.g. bundle its binaries) must retain WCDB's copyright notice,
license conditions and disclaimer, such as in an acknowledgments or licenses screen.

## Acknowledgements

- [Tencent WCDB](https://github.com/Tencent/wcdb) — the embedded database engine
  this plugin wraps. Thanks to Tencent and the WCDB contributors for open-sourcing
  it under the BSD 3-Clause License.
- [SQLCipher](https://github.com/Tencent/sqlcipher) — the encryption layer behind
  cipher-key support, bundled via WCDB; original SQLCipher by Zetetic LLC.
- [Flutter](https://flutter.dev) — the plugin framework, tooling and test harness.
- Badge rendering by [shields.io](https://shields.io) with icons from
  [Simple Icons](https://simpleicons.org).
