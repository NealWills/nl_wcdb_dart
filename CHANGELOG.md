## 0.7.0

* Batch insert: new `insertMany` channel method runs the whole batch in ONE
  transaction reusing a single prepared statement (iOS `run(transaction:)` +
  C bridge loop; Android `compileStatement` + WCDB main-statement cache).
  Dart API: `db.insertMany(table, rows)`, `table.insertMany(db, rows)`,
  `dao.insertAll(db, models)`. Empty batch is a no-op; failure rolls back the
  whole batch; inside `runInTransaction` the batch joins the outer transaction;
  the null primary key guard applies to every row.
* WINQ DDL: column-level `references` (`NlWinqReference`), table-level
  `foreignKeys` (`NlWinqForeignKey`) with `NlWinqFkAction` referential actions,
  composite `primaryKey` on `NlWinqCreateTable`, and `NlWinqCreateIndex` /
  `NlWinqDropIndex` builders with `createIndex` / `dropIndex` extensions.
  `NlWcdbTable` accepts `primaryKey`, `foreignKeys` and `indexes`; `create()`
  creates indexes with the same `ifNotExists` flag.
* Model-binding ORM runtime: `NlWcdbModel` marker, `NlWcdbModelDefinition`,
  `NlWcdbModels` registry, typed column references and conditions
  (`NlWcdbCondition`, `&`/`|`, `.equals()` etc.), and database extensions
  `createTableOf<T>`, `insertModel`, `insertAll`, `objects<T>`, `updateModel`,
  `deleteModel`.
* New companion package `generator/` (`nl_wcdb_dart_generator`): build_runner
  generator emitting schema, toMap/fromMap and typed `<Model>Props` column
  references from annotated models (`@NlWcdbEntity`, `@primaryKey`,
  `@autoIncrement`, `@notNull`, `@unique`, `@NlWcdbColumnName`, `@ignore`,
  `@NlWcdbIndex`, `@NlWcdbReference`). Pure Dart, no plugin dependency at build
  time; annotations live in the Flutter-free `package:nl_wcdb_dart/annotations.dart`.
  Supports int/double/String/bool/DateTime/Uint8List and nullable forms,
  snake_case column naming, composite primary keys and autoincrement id
  omission when 0/null.
* Example: annotated `TrackModel`/`SampleModel` demo with committed generated
  part file; integration tests cover a 50,000-row batch, batch rollback,
  transaction nesting, composite keys, FK cascade and typed queries.
* CI: generator analyze/test job; example codegen freshness check.

## 0.6.2

* iOS: statement errors are read before reset, and reset/clearBindings run via
  `defer` on every path (guarded by a prepared check, since WCDB asserts
  isPrepared in reset/clearBindings). Fixes lost error messages and dirty
  shared-statement state after failed prepare/step.
* Dart: the null primary key guard caches schema per table (invalidated on
  CREATE/ALTER/DROP) and maps numbered `?NNN` placeholders.
* Dart: a failing ROLLBACK no longer masks the original transaction error;
  nested transactions documented as unsupported.
* iOS podspec metadata filled in (summary, description, homepage, author).
* Tests: guard cache/numbered-placeholder and rollback-masking regression
  cases; wrong-key query error asserted to carry a non-empty message.

## 0.6.1

* Behavior change: INSERT/REPLACE statements binding NULL into a primary key
  column are rejected with `PlatformException(code: "null_primary_key")`
  naming table, column and row, instead of silently auto-assigning a rowid.
  Pass an explicit id or omit the primary key column from the column list to
  keep auto-assignment.
* Each INSERT/REPLACE performs a read-only `PRAGMA table_info` lookup for the
  null primary key guard.
* CI: native iOS simulator job runs the integration tests on tags and manual
  dispatch; `workflow_dispatch` trigger added.
* Example app: accumulating insert semantics; split Create table / Insert /
  Insert null actions.
* Tests: null primary key guard unit tests; schema evolution, row count and
  null primary key integration cases.

## 0.6.0

* Initial release.
* SQL-level API: `execute` / `query` with positional bind arguments
  (null, int, double, String, Uint8List).
* Optional database encryption via a cipher key on `open`.
* Dart-side transactions: `runInTransaction` (BEGIN / COMMIT / ROLLBACK).
* WINQ common subset: select / insert / update / delete / create table /
  drop table builders generating SQL plus bind arguments.
* ORM: table schemas with Map-based CRUD and a typed DAO via toMap/fromMap.
* Repair and backup: native on iOS; Android reports `unsupported`.
* iOS integrates WCDB via Swift Package Manager (Tencent/wcdb, from 2.1.16);
  Android uses com.tencent.wcdb:compat 2.1.15.
* All database operations run on one dedicated serial thread per platform.
