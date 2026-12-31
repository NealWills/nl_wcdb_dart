import 'dart:io';
import 'dart:typed_data';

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
    await expectLater(db.query('SELECT * FROM t'), throwsA(anything));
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
}
