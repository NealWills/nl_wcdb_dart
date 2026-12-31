# Task: nl_wcdb — Flutter plugin wrapping Tencent WCDB (iOS + Android)

## Background & Goal

- NLDrawer (Flutter drawing board, iOS + Android) needs local database management via WCDB.
- WCDB has NO Flutter package on pub.dev (verified 2026-12-30). It ships native iOS/Android SDKs only.
- Decision (user, 2026-12-31): build the wrapper as a Flutter plugin in a SEPARATE repo;
  NLDrawer will consume it later via git/path dependency.
- The user's existing ecosystem uses WCDB.swift: MMTToolForAppTrans.podspec has
  `s.dependency 'WCDB.swift'`; its Package.swift uses Tencent/wcdb `from: "2.1.16"`,
  product `WCDBSwift`. Keep the same flavor.

## Scope (v1)

SQL-level API + encryption + transactions. NO ORM, repair, backup, or WINQ wrapping in v1.

## Verified Technical Facts (do not re-research; re-verify only on WCDB upgrades)

### iOS — WCDB.swift (CocoaPods), Swift plugin

Public Swift API (verified in WCDB.swift 2.1.x sources):
- `Database(at: path)`; `database.close()`
- Encryption: `database.setCipher(key: Data?, pageSize: Int = 4096, cipherVersion: ...)`
  MUST be called before any other operation on the database.
- `database.getHandle(writeHint: Bool) throws -> Handle`
- `handle.getRawStatement() -> CPPHandleStatement`

Raw SQL is NOT exposed in the public Swift layer. Use the C bridge, importable via
`import WCDBSwift.Private` (modulemap: explicit module Private, umbrella WCDBBridging.h):
- Prepare: `WCDBHandleStatementPrepareSQL(stmt, sql) -> Bool`
- Bind (index starts at 1): `WCDBHandleStatementBindInteger / BindDouble / BindText /
  BindBlob / BindNull`
- Step loop: `WCDBHandleStatementStep(stmt) -> Bool` then `WCDBHandleStatementIsDone(stmt)`
  (continue while step succeeded AND not done)
- Reuse: `WCDBHandleStatementReset(stmt)`, `WCDBHandleStatementClearBindings(stmt)`
- Columns: `WCDBHandleStatementGetColumnCount / GetColumnName / GetColumnType /
  GetInteger / GetDouble / GetText / GetBlob / GetColumnSize`
- Errors: `WCDBHandleStatementGetError(stmt) -> CPPError`
  (find the description accessor in CoreBridge.h at implementation time)
- Caveat: `Private` module is internal structure. Pin `WCDB.swift` to `~> 2.1` in the
  podspec and re-verify these symbols when upgrading.

### Android — Maven Central (verified 2026-12-30)

- Dependency: `com.tencent.wcdb:compat:2.1.15` (latest; provides the classic
  SQLiteDatabase-style API). Repository: mavenCentral().
- API: `com.tencent.wcdb.database.SQLiteDatabase`
  - `openOrCreateDatabase(path, password: ByteArray?, factory)` (cipher key = password)
  - `execSQL(sql, bindArgs: Array<Any?>)` — supports null/int/long/double/String/byte[]
  - `rawQuery(sql, selectionArgs: Array<String>?)` — args are STRINGS;
    blob args are NOT supported in query (document this limitation; blob works in execute)
  - Cursor column reading by type; `close()`

### Threading (user's verified pattern — mandatory)

ALL database reads/writes run on ONE dedicated serial thread:
- iOS: one serial DispatchQueue; call `getHandle` inside each operation on that queue
  (WCDB handles are thread-bound; per-thread handles share the underlying sqlite handle).
- Android: one single-thread Executor; post MethodChannel replies back to the main looper.
- No NSLock-style locking; same-thread confinement is the user's chosen approach.

## Dart API Design

MethodChannel name: `nl_wcdb`. Methods: open / execute / query / close.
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
  Future<void> close();
}
```

runInTransaction is implemented Dart-side: execute("BEGIN"), run action,
execute("COMMIT"); on error execute("ROLLBACK") then rethrow. No native transaction API needed.

## Task List

1. [ ] Scaffold: `flutter create --template=plugin --platforms=ios,android --org com.aoi
       --project-name nl_wcdb .` in the plugin repo. If the command hangs, export
       https_proxy/http_proxy=http://127.0.0.1:7897 and retry (verified fix).
       Keep the generated example app for native verification.
2. [ ] Dart API layer: files with `nl_` snake_case prefix (user convention),
       implement the API above; async everywhere; document the Android blob-in-query limitation.
3. [ ] iOS implementation: podspec `s.dependency 'WCDB.swift', '~> 2.1'`;
       Swift plugin per the verified recipe (serial queue, setCipher before first use,
       C-bridge prepare/bind/step/columns, error mapping, close).
4. [ ] Android implementation: gradle `implementation("com.tencent.wcdb:compat:2.1.15")`;
       Kotlin plugin per the verified recipe (single-thread executor, password open,
       execSQL/rawQuery, cursor -> List<Map>, error mapping, close).
5. [ ] Dart unit tests with a mocked MethodChannel: open/execute/query/close round trips,
       argument passing, PlatformException propagation, transaction COMMIT on success and
       ROLLBACK on error.
6. [ ] Static verification: `flutter analyze` clean (plugin + example); `flutter test` green.
7. [ ] Native verification (ONLY with explicit user approval to build/run): example app on an
       already-booted simulator — create table, insert/query round trip incl. null + blob,
       encrypted DB reopen with correct key (and failure with wrong key), transaction rollback,
       close/reopen. Keep the app running afterwards for the user.
8. [ ] README in English: usage, API, platform requirements, limitations, WCDB version pins.
9. [ ] NLDrawer integration (separate step, in NLDrawer repo): add nl_wcdb dependency
       (git url or local path), `flutter pub get`, analyze + existing tests stay green.
       Actual persistence features wait until the user defines the data model.

## Acceptance Criteria

- analyze clean; Dart tests pass.
- With user-approved device run: all round trips in task 7 behave correctly on iOS simulator
  and (when available) Android.
- No crashes under concurrent calls (serial-thread confinement).

## Conventions (user's standing rules)

- English everywhere in repo files: code, comments, UI strings, docs, commit messages. No Chinese.
- Comments: none by default; only non-obvious "why".
- Do NOT build or run the app unless the user explicitly asks.
- Prefer an already-booted simulator; keep the app running after verification.
- Git: push code only; never create/push tags during development phase.
- Commit messages in English; include all workspace changes when committing.
- Network hangs: use proxy http://127.0.0.1:7897.
