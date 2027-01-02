import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('nl_wcdb');
  final List<MethodCall> log = <MethodCall>[];
  bool hasPrimaryKey = true;

  setUp(() {
    log.clear();
    hasPrimaryKey = true;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          log.add(call);
          if (call.method == 'open') {
            return 1;
          }
          if (call.method == 'query' &&
              (call.arguments['sql'] as String).startsWith('PRAGMA table_info')) {
            return <Object?>[
              <Object?, Object?>{
                'cid': 0,
                'name': 'id',
                'type': 'INTEGER',
                'pk': hasPrimaryKey ? 1 : 0,
              },
              <Object?, Object?>{'cid': 1, 'name': 'name', 'type': 'TEXT', 'pk': 0},
            ];
          }
          return null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<NlWcdbDatabase> openDatabase() => NlWcdb.open('/tmp/guard.db');

  final Matcher nullPkFailure = throwsA(
    isA<PlatformException>()
        .having((PlatformException e) => e.code, 'code', 'null_primary_key')
        .having((PlatformException e) => e.message, 'message', contains('id')),
  );

  group('null primary key guard', () {
    test('rejects null bound pk without column list and never reaches native', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await expectLater(
        db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[null, 'x']),
        nullPkFailure,
      );
      expect(log.where((MethodCall call) => call.method == 'execute'), isEmpty);
    });

    test('rejects null bound pk with reordered column list', () async {
      final NlWcdbDatabase db = await openDatabase();
      await expectLater(
        db.execute(
          'INSERT INTO demo (name, id) VALUES (?, ?)',
          <Object?>['x', null],
        ),
        nullPkFailure,
      );
    });

    test('rejects a NULL literal in the pk position', () async {
      final NlWcdbDatabase db = await openDatabase();
      await expectLater(
        db.execute("INSERT INTO demo VALUES (NULL, 'x')"),
        nullPkFailure,
      );
    });

    test('names the offending row in multi-row inserts', () async {
      final NlWcdbDatabase db = await openDatabase();
      await expectLater(
        db.execute(
          'INSERT INTO demo VALUES (?, ?), (?, ?)',
          <Object?>[1, 'a', null, 'b'],
        ),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException e) => e.message,
            'message',
            contains('row 2'),
          ),
        ),
      );
    });

    test('allows a valid insert through to the channel', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[1, 'a']);
      expect(log.where((MethodCall call) => call.method == 'execute').length, 1);
    });

    test('ignores non-insert statements without schema lookup', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.execute('UPDATE demo SET name = ? WHERE id = ?', <Object?>[null, 1]);
      expect(log.where((MethodCall call) => call.method == 'query'), isEmpty);
      expect(log.where((MethodCall call) => call.method == 'execute').length, 1);
    });

    test('allows nulls when the table has no primary key', () async {
      final NlWcdbDatabase db = await openDatabase();
      hasPrimaryKey = false;
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[null, 'x']);
    });

    test('allows omitting the pk column in an explicit column list', () async {
      final NlWcdbDatabase db = await openDatabase();
      await db.execute('INSERT INTO demo (name) VALUES (?)', <Object?>['x']);
    });

    test('skips INSERT ... SELECT without VALUES', () async {
      final NlWcdbDatabase db = await openDatabase();
      await db.execute('INSERT INTO demo SELECT * FROM other');
    });

    test('rejects null pk through WINQ insert', () async {
      final NlWcdbDatabase db = await openDatabase();
      await expectLater(
        db.insert(NlWinqInsert('demo', <String, Object?>{'id': null, 'name': 'x'})),
        nullPkFailure,
      );
    });

    test('rejects null pk through ORM insert', () async {
      final NlWcdbDatabase db = await openDatabase();
      final NlWcdbTable table = NlWcdbTable('demo', <NlWcdbColumn>[
        const NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true),
        const NlWcdbColumn('name', NlWcdbColumnType.text),
      ]);
      await expectLater(
        table.insert(db, <String, Object?>{'id': null, 'name': 'x'}),
        nullPkFailure,
      );
    });

    test('caches schema per table across inserts', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[1, 'a']);
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[2, 'b']);
      expect(log.where((MethodCall call) => call.method == 'query').length, 1);
    });

    test('invalidates schema cache on DDL', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[1, 'a']);
      await db.execute('ALTER TABLE demo ADD COLUMN extra TEXT');
      await db.execute('INSERT INTO demo VALUES (?, ?)', <Object?>[2, 'b']);
      expect(log.where((MethodCall call) => call.method == 'query').length, 2);
    });

    test('rejects null pk bound through a numbered placeholder', () async {
      final NlWcdbDatabase db = await openDatabase();
      await expectLater(
        db.execute('INSERT INTO demo VALUES (?1, ?2)', <Object?>[null, 'x']),
        nullPkFailure,
      );
    });

    test('allows numbered placeholders with non-null pk', () async {
      final NlWcdbDatabase db = await openDatabase();
      await db.execute('INSERT INTO demo VALUES (?1, ?2)', <Object?>[1, 'x']);
    });

    test('rejects null pk in a batch row and never reaches insertMany', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await expectLater(
        db.insertMany('demo', <Map<String, Object?>>[
          <String, Object?>{'id': 1, 'name': 'a'},
          <String, Object?>{'id': null, 'name': 'b'},
        ]),
        throwsA(
          isA<PlatformException>()
              .having((PlatformException e) => e.code, 'code', 'null_primary_key')
              .having((PlatformException e) => e.message, 'message', contains('row 2')),
        ),
      );
      expect(log.where((MethodCall call) => call.method == 'insertMany'), isEmpty);
    });

    test('allows a valid batch and caches the schema', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'name': 'a'},
      ]);
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'id': 2, 'name': 'b'},
      ]);
      expect(log.where((MethodCall call) => call.method == 'query').length, 1);
      expect(log.where((MethodCall call) => call.method == 'insertMany').length, 2);
    });

    test('allows a batch omitting the pk column', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'name': 'a'},
      ]);
      expect(log.where((MethodCall call) => call.method == 'insertMany').length, 1);
    });

    test('allows nulls in a batch when the table has no primary key', () async {
      final NlWcdbDatabase db = await openDatabase();
      hasPrimaryKey = false;
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'id': null, 'name': 'a'},
      ]);
      expect(log.where((MethodCall call) => call.method == 'insertMany').length, 1);
    });

    test('rejects null pk through ORM insertMany', () async {
      final NlWcdbDatabase db = await openDatabase();
      final NlWcdbTable table = NlWcdbTable('demo', <NlWcdbColumn>[
        const NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true),
        const NlWcdbColumn('name', NlWcdbColumnType.text),
      ]);
      await expectLater(
        table.insertMany(db, <Map<String, Object?>>[
          <String, Object?>{'id': null, 'name': 'x'},
        ]),
        nullPkFailure,
      );
    });
  });
}
