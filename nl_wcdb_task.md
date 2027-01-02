# Task: nl_wcdb_dart — Flutter plugin wrapping Tencent WCDB (iOS + Android)

## Background & Goal

- A standalone Flutter SDK wrapper around Tencent WCDB (iOS + Android) for local
  database management. WCDB is the ONLY external project association; this repo
  must not couple to any other project (user directive 2026-12-31).
- WCDB has NO Flutter package on pub.dev (verified 2026-12-30). It ships native iOS/Android SDKs only.
- Decision (user, 2026-12-31): build the wrapper as a Flutter plugin in a SEPARATE repo,
  consumed via git/path dependency; not published to pub.dev.
- iOS dependency pin: Tencent/wcdb SPM `from: "2.1.16"`, product `WCDBSwift`.
- Rename (user, 2026-12-31): package name is `nl_wcdb_dart` (matches the repo name);
  class names (NlWcdb*) and the MethodChannel name (`nl_wcdb`) stay as API brand.
- Correction (user, 2026-12-31): CocoaPods trunk no longer accepts new libraries,
  so the iOS dependency MUST go through Swift Package Manager, not CocoaPods.

## Scope (v1) — expanded by user 2026-12-31

Do ALL of: SQL-level API + encryption + transactions + ORM + repair + backup + WINQ.
(Supersedes the original "no ORM/repair/backup/WINQ" exclusion.)

Architecture decisions (user, 2026-12-31):
- ORM and WINQ are implemented Dart-side on top of the SQL channel (single
  implementation, consistent cross-platform behavior; native layers stay thin).
  WINQ generates SQL + bind args and runs through execute/query.
- WINQ covers the COMMON SUBSET: select (columns/where/order/limit/offset/join),
  insert, update, delete, create/drop table. CTE, window functions, etc. later on demand.
- repair/backup: iOS uses native WCDBSwift APIs; Android has NO Java bindings for
  them (verified: src/java/main has orm/winq/chaincall but no repair/backup), so the
  Android side answers with an "unsupported" PlatformException. Document the feature
  matrix in README.

## Verified Technical Facts (do not re-research; re-verify only on WCDB upgrades)

### iOS — WCDB via Swift Package Manager, Swift plugin (verified 2026-12-31)

Dependency: SPM package `https://github.com/Tencent/wcdb`, product `WCDBSwift`,
`from: "2.1.16"` (latest tag is v2.1.17).
NOT CocoaPods (trunk closed to new libraries; user decision 2026-12-31).

Flutter SPM plugin mechanics (verified in Flutter 3.50.1 flutter_tools sources):
- Local Flutter 3.50.1 / Dart 3.14.0; `enable-swift-package-manager` defaults to ON.
- The plugin template generates ONLY a podspec. Hand-write `ios/nl_wcdb_dart/Package.swift`;
  flutter_tools picks it up at `ios/<plugin_name>/Package.swift` (plugins.dart).
- The library product MUST be named `nl-wcdb-dart` (hyphens; flutter_tools derives the
  product name via `plugin.name.replaceAll('_', '-')`), target name `nl_wcdb_dart`.
- Keep the generated podspec WITHOUT the WCDB dependency; WCDB is SPM-only.
  Document: consuming apps need Flutter SPM support enabled (on by default).
- WCDB's Package.swift declares `.iOS(.v15)` → plugin deployment target must be
  iOS 15+ (set in Package.swift platforms, podspec, and example app).
- WCDB pulls `Tencent/sqlcipher` exact 1.4.9 transitively; no extra setup needed.

Public Swift API (verified in WCDB 2.1.x sources):
- `Database(at: path)`; `database.close()`
- Encryption: `database.setCipher(key: Data?, pageSize: Int = 4096, cipherVersion: ...)`
  MUST be called before any other operation on the database.
- `database.getHandle(writeHint: Bool) throws -> Handle`
- `handle.getRawStatement() -> CPPHandleStatement`

Raw SQL is NOT exposed in the public Swift layer. Use the C bridge. Under SPM the
module is `WCDB_Private` (NOT `WCDBSwift.Private`, which is the CocoaPods modulemap).
Verified: src/bridge/module.modulemap declares `module WCDB_Private` (umbrella
WCDBBridging.h); WCDB's own Swift sources do `#if SWIFT_PACKAGE import WCDB_Private`.
Our plugin imports it the same way: `import WCDB_Private` (the `bridge` C target is
part of the WCDBSwift product's dependency graph). Verify import visibility at first
build; if SPM hides it, fall back to asking the user before changing approach.
Bridge functions (unchanged):
- Prepare: `WCDBHandleStatementPrepareSQL(stmt, sql) -> Bool`
- Bind (index starts at 1): `WCDBHandleStatementBindInteger / BindDouble / BindText /
  BindBlob / BindNull`
- Step loop: `WCDBHandleStatementStep(stmt) -> Bool` then `WCDBHandleStatementIsDone(stmt)`
  (continue while step succeeded AND not done)
- Reuse: `WCDBHandleStatementReset(stmt)`, `WCDBHandleStatementClearBindings(stmt)`
- Columns: `WCDBHandleStatementGetColumnCount / GetColumnName / GetColumnType /
  GetInteger / GetDouble / GetText / GetBlob / GetColumnSize`
- Errors: `WCDBHandleStatementGetError(stmt) -> CPPError`
  (find the description accessor in CoreBridge.h at implementation time;
  header lives at src/bridge/include/CoreBridge.h)
- Caveat: `WCDB_Private` is internal structure. Keep the SPM pin at `from: "2.1.16"`
  (2.1.x line) and re-verify these symbols + the module name when upgrading.

repair/backup (iOS native, verified in WCDBSwift sources 2026-12-31):
- Repair: `database.checkIfCorrupted() -> Bool`; if true,
  `try database.retrieve(with: nil)` then `try database.deposit()`.
- Backup: `try database.backup()` — NO parameters. Each call writes ONE full
  material file, alternating between `<db file name>-first.material` and
  `<db file name>-last.material` in the database's directory (verified on
  simulator 2026-12-31: first backup writes -first.material only), plus
  `-incremental.material`. No path/cipher options exist natively, so the Dart
  API is `Future<void> backup()` (original toPath/cipherKey proposal dropped).
- These are the ONLY native features beyond the SQL/cipher/handle core; ORM and
  WINQ are NOT wrapped natively (Dart-side, see Scope).
- Error reading (C bridge): `WCDBErrorGetCode(CPPError) -> long`,
  `WCDBErrorGetMsg(CPPError) -> const char* _Nonnull`, `WCDBErrorGetLevel`.
  Column types: `WCDBColumnValueTypeInterger = 1` (spelling per source), Float,
  String, BLOB, Null. Bind/Get integer use `signed long long`; indexes are `int`.
- Statement lifecycle (review fix 2026-12-31): execute/query reset + clearBindings
  via `defer` so error paths also clean the shared raw statement; the statement
  error is read BEFORE reset (throw expression evaluates before defer runs).
- PrivacyInfo.xcprivacy stays commented; revisit before App Store submission if
  WCDB turns out to use required-reason APIs.

### Android — Maven Central (re-verified against v2.1.15 tag sources 2026-12-31)

- Dependency: `com.tencent.wcdb:compat:2.1.15` (latest). Repository: mavenCentral().
- CORRECTION: the 2026-12-30 facts below were wrong (they described the old 1.x
  API). Actual v2.1.15 API:
  - Package `com.tencent.wcdb.compat.SQLiteDatabase` (NOT com.tencent.wcdb.database).
  - `openDatabase(path, password: ByteArray?, cipher: SQLiteCipherSpec?)` —
    opens AND/OR creates; pass null cipher for defaults. No openOrCreateDatabase.
  - `execSQL(sql, bindArgs: Array<Any?>)` — binds via `Value(Object)`:
    null/Long/Int/Short/Byte -> integer, Double/Float -> float, String, byte[] -> blob.
  - `rawQuery(sql, selectionArgs: Array<Any?>)` — ALSO binds via `Value(Object)`,
    so typed args incl. byte[] blobs WORK in query. The "blob-in-query" limitation
    does NOT exist in 2.1.15 (stale javadoc says "bound as Strings"; the code binds
    typed Values). No limitation to document.
  - Cursor is the standard `android.database.Cursor` (ValueCursor); read by
    getType/getLong/getDouble/getString/getBlob; `close()`.
- Other artifacts (verified 2026-12-31, NOT used): `com.tencent.wcdb:main:2.1.15`
  ships native Java ORM/WINQ/chaincall (src/java/main/.../orm, winq, chaincall), but
  NO repair/backup Java bindings anywhere in the Java layer. We stay on `compat`
  because ORM/WINQ are Dart-side (see Scope); repair/backup reply "unsupported".

### Threading (user's verified pattern — mandatory)

ALL database reads/writes run on ONE dedicated serial thread:
- iOS: one serial DispatchQueue; call `getHandle` inside each operation on that queue
  (WCDB handles are thread-bound; per-thread handles share the underlying sqlite handle).
- Android: one single-thread Executor; post MethodChannel replies back to the main looper.
- No NSLock-style locking; same-thread confinement is the user's chosen approach.

## Dart API Design

MethodChannel name: `nl_wcdb`. Methods: open / execute / query / close / repair / backup.
open returns an int database id; native side keeps an id -> database map.
Value types across the channel: null, int, double, String, Uint8List (StandardMethodCodec).
Errors surface as PlatformException(code, message).

```dart
class NlWcdb {
  static Future<NlWcdbDatabase> open(String path, {String? cipherKey});
}

class NlWcdbDatabase {
  Future<void> execute(String sql, [List<Object?> arguments = const []]);
  Future<List<Map<String, Object?>>> query(String sql, [List<Object?> arguments = const []]);
  Future<T> runInTransaction<T>(Future<T> Function() action);
  Future<void> repair();
  Future<void> backup();
  Future<void> close();
}
```

runInTransaction is implemented Dart-side: execute("BEGIN"), run action,
execute("COMMIT"); on error execute("ROLLBACK") then rethrow. No native transaction API needed.

execute() intercepts INSERT/REPLACE binding NULL into a primary key column
(Dart-side guard in lib/src/nl_wcdb_dart_guard.dart; schema via PRAGMA table_info):
throws PlatformException code `null_primary_key` naming table/column/row before
the statement reaches native. Covers raw execute, WINQ and ORM insert paths.

repair/backup go through the channel: iOS implements natively; Android replies
PlatformException(code: "unsupported"). backup() takes no arguments (aligned with
the native WCDBSwift API; see iOS facts above).

ORM (Dart-side): table schema definition + Map-based CRUD built on execute/query;
model binding via user-supplied toMap/fromMap. WINQ (Dart-side): query builder that
produces SQL + bind args, executed through execute/query; common subset per Scope.
Concrete ORM/WINQ API shapes are to be PROPOSED in task 2 and reviewed by the user
before implementation (do not finalize unilaterally).

## Task List

1. [x] Scaffold: `flutter create --template=plugin --platforms=ios,android --org com.aoi
       --project-name nl_wcdb_dart .` in the plugin repo. If the command hangs, export
       https_proxy/http_proxy=http://127.0.0.1:7897 and retry (verified fix).
       Keep the generated example app for native verification.
       DONE 2026-12-31. Notes: Flutter 3.50.1 template defaults to Pigeon and already
       generates ios/nl_wcdb/Package.swift (product nl-wcdb, iOS 15; paths renamed to
       nl_wcdb_dart later). Pigeon scaffolding
       removed; plain MethodChannel per this doc. Use --no-pub + separate pub get if
       create stalls on network.
2. [x] Dart API layer: files with `nl_wcdb_dart_` snake_case prefix (user convention),
       implement the core API above; async everywhere. Then PROPOSE ORM + WINQ
       (common subset) API shapes for user review; implement Dart-side ORM mapping
       and WINQ builder after approval.
       DONE 2026-12-31: core in lib/nl_wcdb_dart.dart; proposal approved by user;
       WINQ in lib/src/nl_wcdb_dart_winq.dart, ORM in lib/src/nl_wcdb_dart_orm.dart (NlWcdbColumn/Type
       are typedefs of the WINQ ones), extension methods run builders on the db.
3. [x] iOS implementation: hand-write `ios/nl_wcdb_dart/Package.swift` (product `nl-wcdb-dart`,
       target `nl_wcdb_dart`, `.iOS(.v15)`, dependency Tencent/wcdb `from: "2.1.16"` product
       `WCDBSwift`); leave podspec without WCDB. Swift plugin per the verified recipe
       (serial queue, setCipher before first use, `import WCDB_Private`,
       C-bridge prepare/bind/step/columns, error mapping, close). Verify WCDBSwift
       repair/backup API from sources, then implement native repair/backup handlers.
       CODE DONE 2026-12-31 (swiftc -parse OK; full compile pending user-approved build).
4. [x] Android implementation: gradle `implementation("com.tencent.wcdb:compat:2.1.15")`;
       Kotlin plugin per the verified recipe (single-thread executor, password open,
       execSQL/rawQuery, cursor -> List<Map>, error mapping, close). repair/backup
       handlers reply PlatformException(code: "unsupported").
       CODE DONE 2026-12-31 against the corrected v2.1.15 API (see Android facts).
5. [x] Dart unit tests with a mocked MethodChannel: open/execute/query/close round trips,
       argument passing, PlatformException propagation, transaction COMMIT on success and
       ROLLBACK on error; ORM mapping round trips; WINQ-generated SQL + bind args;
       repair/backup channel calls and "unsupported" error surfacing.
       DONE 2026-12-31: 53 tests (nl_wcdb_dart_test / nl_wcdb_dart_winq_test /
       nl_wcdb_dart_orm_test / nl_wcdb_dart_guard_test).
6. [x] Static verification: `flutter analyze` clean (plugin + example); `flutter test` green.
       DONE 2026-12-31 incl. ORM/WINQ; re-run after any further change.
7. [x] Native verification (ONLY with explicit user approval to build/run): example app on an
       already-booted simulator — create table, insert/query round trip incl. null + blob,
       encrypted DB reopen with correct key (and failure with wrong key), transaction rollback,
       close/reopen; iOS repair/backup round trip; Android repair/backup "unsupported".
       Keep the app running afterwards for the user.
       iOS DONE 2026-12-31 (user-approved): all 3 integration tests pass on iPhone 18 Pro
       (iOS 27.3, 07C464EB). Fixes along the way: FlutterError no longer conforms to Error
       in Flutter 3.50 (use internal error type, convert at reply boundary); backup writes
       first/last material ALTERNATELY (test assertion corrected). Android device run still
       pending an available emulator/device.
8. [x] README in English: usage, API, platform requirements (iOS 15+, Flutter SPM
       support enabled; Android minSdk per compat lib), limitations, WCDB version pins,
       and a feature matrix (repair/backup iOS-only).
       DONE 2026-12-31; update ORM/WINQ sections after they land.

## Acceptance Criteria

- analyze clean; Dart tests pass.
- With user-approved device run: all round trips in task 7 behave correctly on iOS simulator
  and (when available) Android.
- No crashes under concurrent calls (serial-thread confinement).

## Conventions (user's standing rules)

- Standalone SDK project: WCDB is the only external association; never couple this
  repo to any other project (no consumer-specific tasks, docs, or code).
- English everywhere in repo files: code, comments, UI strings, docs, commit messages. No Chinese.
- Comments: none by default; only non-obvious "why".
- Test cases (Dart unit tests and simulator integration tests, including the
  example compile they trigger) run WITHOUT approval (user convention 2026-12-31).
  Other app builds/runs still require explicit user approval.
- Prefer an already-booted simulator; keep the app running after verification.
- Git: push code only; never create/push tags during development phase.
- Do NOT publish to pub.dev / Flutter's official package repo (user, 2026-12-31).
- Commit messages in English; include all workspace changes when committing.
- Network hangs: use proxy http://127.0.0.1:7897.

## Upgrade v0.7.0 (2027-01-02) — batch insert + DDL + model codegen

User-approved design (2027-01-02): full proposal implemented; generator lives
in a companion package `generator/`. Delivery first pushed commits only;
after full verification the user requested the formal release (2027-01-02):
tag `0.7.0` pushed, consuming apps may pin the tag or a commit hash.

### Batch insert (verified native facts, WCDB 2.1.x)

- Channel method `insertMany {id, table, columns, rows}`: ONE call, ONE
  transaction, prepare once, loop bind/step. Empty batch no-op; failure
  rolls back the whole batch; inside a Dart-side transaction the batch joins
  it (no double BEGIN). Null-PK guard checks every row via the schema cache.
- iOS: `database.run(transaction:)` is public and nesting-aware
  (`handle.isInTransaction`); inside the closure use `handle.getRawStatement()`
  with the existing C-bridge prepare/bind/step/reset loop. Validation errors
  are thrown BEFORE the transaction so their messages survive WCDB's
  handle-error rethrow.
- Android compat: `inTransaction()` reflects the real sqlite state (a raw
  Dart-side BEGIN is invisible to the compat transaction stack, so check this
  instead of the stack); `compileStatement()` + `bindAllArgs`/`executeInsert`/
  `clearBindings` loop; `SQLiteStatement extends SQLiteClosable` (`.use {}`);
  each execute reuses the cached main prepared statement
  (`Handle.preparedWithMainStatement`).
- Dart: `db.insertMany(table, rows)` (identical key sets required, values
  aligned to first-row column order), `table.insertMany`, `dao.insertAll`.

### DDL enhancements

- `NlWinqReference` (column-level REFERENCES + actions), `NlWinqForeignKey`
  (table-level, composite), `NlWinqFkAction` enum, `NlWinqCreateTable`
  `primaryKey`/`foreignKeys` (mixing column- and table-level PK is rejected),
  `NlWinqCreateIndex`/`NlWinqDropIndex` + db extensions. `NlWcdbTable` takes
  `primaryKey`/`foreignKeys`/`indexes`; `create()` applies ifNotExists to indexes.
- FK enforcement needs `PRAGMA foreign_keys = ON` after every open (app side).

### Model-binding ORM (B2 codegen) — decisions and language constraints

- Runtime: `NlWcdbModel` marker, `NlWcdbModelDefinition<T>`, `NlWcdbModels`
  registry (register once at startup), typed refs/conditions, db extensions
  `createTableOf<T>` / `insertModel` / `insertAll` / `objects<T>` /
  `updateModel` / `deleteModel`.
- CONSTRAINT (Dart): extension conflict resolution is by RECEIVER type, not
  argument types — model methods MUST NOT share names with the WINQ extension
  (`insertModel` vs `insert`), otherwise existing WINQ call sites break.
- CONSTRAINT (Dart): `operator ==` must return bool → typed equality is
  `.equals()` (drift-style); `&`/`|` combine conditions.
- CONSTRAINT (Dart): statics are NOT inherited → typed column references live
  on a generated public `<Model>Props` class, not on the model class.
- Generator: companion package `generator/` (`nl_wcdb_dart_generator`), pure
  Dart, ZERO dependency on the plugin at build time (builders run on the plain
  Dart VM and cannot load Flutter libraries). Annotations are matched via
  `TypeChecker.fromUrl` against the Flutter-free
  `package:nl_wcdb_dart/annotations.dart` library; `NlWinqFkAction` lives in
  `lib/src/nl_wcdb_dart_types.dart` to keep that chain Flutter-free.
- Annotation is `@NlWcdbEntity` (NOT `@NlWcdbTable` — collides with the ORM
  class). Models extend generated `_$<Model>` and declare a part directive;
  generated `*.nlwcdb.dart` files are committed; regenerate with
  `dart run build_runner build` (build_runner 2.17 removed
  --delete-conflicting-outputs).
- Type mapping: int/double/String/bool(0/1)/DateTime(epoch ms)/Uint8List +
  nullable forms; snake_case columns; autoincrement PK omitted from INSERT
  when 0/null; composite PK = multiple @primaryKey fields (column-level PK
  flag suppressed in that case).
- Toolchain: analyzer 14.8.0 / source_gen 4.3.1 / build 5.0.0 (new element
  model: `isOriginDeclaration` instead of `isSynthetic`, DartObject from
  `package:analyzer/dart/constant/value.dart`).

### Verification status (2027-01-02)

- Plugin analyze clean; 91 Dart unit tests green. Generator analyze clean;
  5 golden tests green. Example analyze clean; widget test green.
- iOS simulator (iPhone 18 Pro, iOS 27.3): 7/7 integration tests pass,
  incl. 2000-row batch, batch rollback, transaction nesting, 50,000-row
  model batch, composite PK + FK cascade, typed queries.
- Android emulator (Medium_Phone_API_37.0): 7/7 integration tests pass —
  FIRST Android native verification of the plugin (task 7 gap closed).
  repair/backup correctly report `unsupported`; the integration test branches
  on Platform.isIOS. Emulator launch needs ANDROID_SDK_ROOT=$HOME/Library/Android/sdk.
- CI: generator job + example codegen freshness check added.
