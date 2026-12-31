import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('SQL round trip, encryption, transactions, close/reopen', (
    WidgetTester tester,
  ) async {
    final Directory dir = Directory.systemTemp.createTempSync('nl_wcdb_it');
    final String path = '${dir.path}/it.db';
    final Uint8List blob = Uint8List.fromList(<int>[1, 2, 3]);

    NlWcdbDatabase db = await NlWcdb.open(path);
    await db.execute(
      'CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT, data BLOB)',
    );
    await db.execute('INSERT INTO t VALUES (?, ?, ?)', <Object?>[
      1,
      'alice',
      blob,
    ]);
    await db.execute('INSERT INTO t VALUES (?, ?, ?)', <Object?>[2, null, null]);

    List<Map<String, Object?>> rows = await db.query(
      'SELECT * FROM t ORDER BY id',
    );
    expect(rows.length, 2);
    expect(rows[0]['name'], 'alice');
    expect(rows[0]['data'], blob);
    expect(rows[1]['name'], isNull);
    expect(rows[1]['data'], isNull);

    await db.runInTransaction<void>(() async {
      await db.execute('INSERT INTO t VALUES (?, ?, ?)', <Object?>[
        3,
        'tx',
        null,
      ]);
    });
    expect((await db.query('SELECT * FROM t')).length, 3);

    try {
      await db.runInTransaction<void>(() async {
        await db.execute('INSERT INTO t VALUES (?, ?, ?)', <Object?>[
          4,
          'rollback',
          null,
        ]);
        throw StateError('deliberate failure');
      });
      fail('transaction should rethrow');
    } on StateError {
      // expected
    }
    expect((await db.query('SELECT * FROM t')).length, 3);

    await db.close();
    db = await NlWcdb.open(path);
    rows = await db.query('SELECT * FROM t ORDER BY id');
    expect(rows.length, 3);
    await db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('encrypted database reopen', (WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('nl_wcdb_cipher');
    final String path = '${dir.path}/cipher.db';

    NlWcdbDatabase db = await NlWcdb.open(path, cipherKey: 'correct-key');
    await db.execute('CREATE TABLE t (a INTEGER)');
    await db.execute('INSERT INTO t VALUES (?)', <Object?>[7]);
    await db.close();

    db = await NlWcdb.open(path, cipherKey: 'correct-key');
    expect((await db.query('SELECT * FROM t')).single['a'], 7);
    await db.close();

    db = await NlWcdb.open(path, cipherKey: 'wrong-key');
    await expectLater(
      db.query('SELECT * FROM t'),
      throwsA(
        isA<PlatformException>().having(
          (PlatformException e) => e.message,
          'message',
          isNotEmpty,
        ),
      ),
    );
    await db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('repair and backup', (WidgetTester tester) async {
    final Directory dir = Directory.systemTemp.createTempSync('nl_wcdb_repair');
    final String path = '${dir.path}/repair.db';

    final NlWcdbDatabase db = await NlWcdb.open(path);
    await db.execute('CREATE TABLE t (a INTEGER)');
    await db.execute('INSERT INTO t VALUES (?)', <Object?>[1]);

    await db.repair();
    expect((await db.query('SELECT * FROM t')).single['a'], 1);

    await db.backup();
    expect(File('$path-first.material').existsSync(), isTrue);

    await db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('schema evolution and record CRUD via WINQ and ORM', (
    WidgetTester tester,
  ) async {
    final Directory dir = Directory.systemTemp.createTempSync('nl_wcdb_schema');
    final String path = '${dir.path}/schema.db';

    final NlWcdbDatabase db = await NlWcdb.open(path);
    await db.createTable(
      NlWinqCreateTable('demo', <NlWinqColumn>[
        const NlWinqColumn('id', NlWinqType.integer, primaryKey: true),
        const NlWinqColumn('name', NlWinqType.text),
      ], ifNotExists: true),
    );
    expect(File(path).existsSync(), isTrue);
    expect(await db.select(NlWinqSelect('demo')), isEmpty);

    await db.insert(NlWinqInsert('demo', <String, Object?>{'id': 1, 'name': 'alice'}));
    expect((await db.select(NlWinqSelect('demo'))).length, 1);
    await db.insert(NlWinqInsert('demo', <String, Object?>{'id': 2, 'name': null}));
    List<Map<String, Object?>> rows = await db.select(
      NlWinqSelect('demo').orderBy('id'),
    );
    expect(rows.length, 2);
    expect(rows[1]['name'], isNull);

    await db.update(NlWinqUpdate('demo', <String, Object?>{'name': 'bob'}).where('id = ?', <Object?>[2]));
    rows = await db.select(NlWinqSelect('demo').where('id = ?', <Object?>[2]));
    expect(rows.single['name'], 'bob');

    await db.delete(NlWinqDelete('demo').where('id = ?', <Object?>[1]));
    rows = await db.select(NlWinqSelect('demo'));
    expect(rows.length, 1);

    await db.execute('ALTER TABLE demo ADD COLUMN score REAL');
    await db.update(NlWinqUpdate('demo', <String, Object?>{'score': 9.5}).where('id = ?', <Object?>[2]));
    rows = await db.select(NlWinqSelect('demo'));
    expect(rows.single['score'], 9.5);

    await db.execute('ALTER TABLE demo RENAME COLUMN score TO rating');
    rows = await db.select(NlWinqSelect('demo').columns(<String>['rating']));
    expect(rows.single['rating'], 9.5);

    final NlWcdbTable table = NlWcdbTable('demo', <NlWcdbColumn>[
      const NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true),
      const NlWcdbColumn('name', NlWcdbColumnType.text),
      const NlWcdbColumn('rating', NlWcdbColumnType.real),
    ]);
    await table.insert(db, <String, Object?>{'id': 3, 'name': 'carol', 'rating': 1.0});
    expect(
      (await table.query(db, where: 'id = ?', arguments: <Object?>[3])).single['name'],
      'carol',
    );
    await table.update(db, <String, Object?>{'name': 'dave'}, where: 'id = ?', arguments: <Object?>[3]);
    expect(
      (await table.query(db, where: 'id = ?', arguments: <Object?>[3])).single['name'],
      'dave',
    );
    await table.delete(db, where: 'id = ?', arguments: <Object?>[3]);
    expect(await table.query(db, where: 'id = ?', arguments: <Object?>[3]), isEmpty);

    await db.dropTable(NlWinqDropTable('demo'));
    await expectLater(db.query('SELECT * FROM demo'), throwsA(anything));
    await table.create(db);
    expect(await table.query(db), isEmpty);

    await db.close();
    dir.deleteSync(recursive: true);
  });

  testWidgets('null primary key insert is rejected with reason', (
    WidgetTester tester,
  ) async {
    final Directory dir = Directory.systemTemp.createTempSync('nl_wcdb_nullpk');
    final String path = '${dir.path}/nullpk.db';

    final NlWcdbDatabase db = await NlWcdb.open(path);
    await db.execute('CREATE TABLE t (id INTEGER PRIMARY KEY, name TEXT)');

    final Matcher nullPkFailure = throwsA(
      isA<PlatformException>()
          .having((PlatformException e) => e.code, 'code', 'null_primary_key')
          .having((PlatformException e) => e.message, 'message', contains('id')),
    );
    await expectLater(
      db.execute('INSERT INTO t VALUES (?, ?)', <Object?>[null, 'x']),
      nullPkFailure,
    );
    await expectLater(
      db.insert(NlWinqInsert('t', <String, Object?>{'id': null, 'name': 'x'})),
      nullPkFailure,
    );
    expect(await db.query('SELECT * FROM t'), isEmpty);

    await db.insert(NlWinqInsert('t', <String, Object?>{'id': 1, 'name': 'ok'}));
    expect((await db.query('SELECT * FROM t')).length, 1);

    await db.close();
    dir.deleteSync(recursive: true);
  });
}
