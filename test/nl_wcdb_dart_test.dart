import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('nl_wcdb');
  final List<MethodCall> log = <MethodCall>[];
  Object? Function(MethodCall call)? reply;

  setUp(() {
    log.clear();
    reply = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          log.add(call);
          return reply?.call(call);
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  Future<NlWcdbDatabase> openTestDatabase() {
    reply = (MethodCall call) => call.method == 'open' ? 7 : null;
    return NlWcdb.open('/tmp/nl_wcdb_test.db');
  }

  group('open', () {
    test('sends path and cipher key and adopts the returned id', () async {
      reply = (MethodCall call) => 42;
      final NlWcdbDatabase db = await NlWcdb.open(
        '/data/test.db',
        cipherKey: 'secret',
      );

      expect(log.single.method, 'open');
      expect(log.single.arguments, <String, Object?>{
        'path': '/data/test.db',
        'cipherKey': 'secret',
      });

      await db.execute('SELECT 1');
      expect(log.last.arguments['id'], 42);
    });

    test('sends a null cipher key when omitted', () async {
      reply = (MethodCall call) => 1;
      await NlWcdb.open('/data/plain.db');

      expect(log.single.arguments, <String, Object?>{
        'path': '/data/plain.db',
        'cipherKey': null,
      });
    });

    test('propagates PlatformException', () async {
      reply = (MethodCall call) =>
          throw PlatformException(code: 'wcdb_error', message: 'open failed');
      await expectLater(
        NlWcdb.open('/data/bad.db'),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException e) => e.code,
            'code',
            'wcdb_error',
          ),
        ),
      );
    });
  });

  group('execute', () {
    test('passes sql and arguments of every supported type', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      final Uint8List blob = Uint8List.fromList(<int>[1, 2, 3]);
      await db.execute('INSERT INTO t VALUES (?, ?, ?, ?, ?)', <Object?>[
        null,
        42,
        3.5,
        'text',
        blob,
      ]);

      final MethodCall call = log.last;
      expect(call.method, 'execute');
      expect(call.arguments['id'], 7);
      expect(call.arguments['sql'], 'INSERT INTO t VALUES (?, ?, ?, ?, ?)');
      expect(call.arguments['arguments'], <Object?>[null, 42, 3.5, 'text', blob]);
    });

    test('defaults to empty arguments', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      await db.execute('CREATE TABLE t (a INTEGER)');
      expect(log.last.arguments['arguments'], isEmpty);
    });

    test('propagates PlatformException', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) =>
          throw PlatformException(code: 'wcdb_error', message: 'syntax error');
      await expectLater(
        db.execute('NOT SQL'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('insertMany', () {
    test('sends table, columns and rows in one call', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'name': 'a'},
        <String, Object?>{'id': 2, 'name': 'b'},
      ]);

      final MethodCall call =
          log.where((MethodCall c) => c.method == 'insertMany').single;
      expect(call.arguments, <String, Object?>{
        'id': 7,
        'table': 'demo',
        'columns': <String>['id', 'name'],
        'rows': <Object?>[
          <Object?>[1, 'a'],
          <Object?>[2, 'b'],
        ],
      });
    });

    test('aligns row values to the first row column order', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'name': 'a'},
        <String, Object?>{'name': 'b', 'id': 2},
      ]);

      expect(
        log.where((MethodCall c) => c.method == 'insertMany').single
            .arguments['rows'],
        <Object?>[
          <Object?>[1, 'a'],
          <Object?>[2, 'b'],
        ],
      );
    });

    test('empty batch is a no-op', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();
      await db.insertMany('demo', <Map<String, Object?>>[]);
      expect(log, isEmpty);
    });

    test('rejects mismatched column sets before reaching the channel', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();
      await expectLater(
        db.insertMany('demo', <Map<String, Object?>>[
          <String, Object?>{'id': 1, 'name': 'a'},
          <String, Object?>{'id': 2},
        ]),
        throwsA(isA<ArgumentError>()),
      );
      expect(log, isEmpty);
    });

    test('propagates PlatformException', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) => call.method == 'insertMany'
          ? throw PlatformException(code: 'wcdb_error', message: 'batch failed')
          : null;
      await expectLater(
        db.insertMany('demo', <Map<String, Object?>>[
          <String, Object?>{'id': 1},
        ]),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('query', () {
    test('passes sql and arguments and decodes rows', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) => <Object?>[
        <Object?, Object?>{'id': 1, 'name': 'a', 'data': null},
        <Object?, Object?>{'id': 2, 'name': 'b', 'data': 2.5},
      ];

      final List<Map<String, Object?>> rows = await db.query(
        'SELECT * FROM t WHERE id > ?',
        <Object?>[0],
      );

      final MethodCall call = log.last;
      expect(call.method, 'query');
      expect(call.arguments['id'], 7);
      expect(call.arguments['sql'], 'SELECT * FROM t WHERE id > ?');
      expect(call.arguments['arguments'], <Object?>[0]);
      expect(rows, <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'name': 'a', 'data': null},
        <String, Object?>{'id': 2, 'name': 'b', 'data': 2.5},
      ]);
    });

    test('returns an empty list for a null reply', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = null;
      expect(await db.query('SELECT * FROM t'), isEmpty);
    });

    test('propagates PlatformException', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) =>
          throw PlatformException(code: 'wcdb_error', message: 'no such table');
      await expectLater(
        db.query('SELECT * FROM missing'),
        throwsA(isA<PlatformException>()),
      );
    });
  });

  group('runInTransaction', () {
    test('commits on success and returns the action result', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();

      final int result = await db.runInTransaction<int>(() async {
        await db.execute('INSERT INTO t VALUES (1)');
        return 99;
      });

      expect(result, 99);
      expect(
        log
            .where((MethodCall call) => call.method == 'execute')
            .map((MethodCall call) => call.arguments['sql'])
            .toList(),
        <String>['BEGIN', 'INSERT INTO t VALUES (1)', 'COMMIT'],
      );
    });

    test('rolls back and rethrows on error', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      log.clear();

      await expectLater(
        db.runInTransaction<void>(() async {
          await db.execute('INSERT INTO t VALUES (1)');
          throw StateError('action failed');
        }),
        throwsA(isA<StateError>()),
      );

      expect(
        log
            .where((MethodCall call) => call.method == 'execute')
            .map((MethodCall call) => call.arguments['sql'])
            .toList(),
        <String>['BEGIN', 'INSERT INTO t VALUES (1)', 'ROLLBACK'],
      );
    });

    test('keeps the original error when rollback fails', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) {
        if (call.method == 'open') {
          return 7;
        }
        if (call.method == 'execute' && call.arguments['sql'] == 'ROLLBACK') {
          throw PlatformException(code: 'wcdb_error', message: 'rollback failed');
        }
        return null;
      };
      await expectLater(
        db.runInTransaction<void>(() async => throw StateError('action failed')),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('repair and backup', () {
    test('repair passes the database id', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      await db.repair();
      expect(log.last.method, 'repair');
      expect(log.last.arguments, <String, Object?>{'id': 7});
    });

    test('backup passes the database id', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      await db.backup();
      expect(log.last.method, 'backup');
      expect(log.last.arguments, <String, Object?>{'id': 7});
    });

    test('surfaces the unsupported error', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      reply = (MethodCall call) => throw PlatformException(
        code: 'unsupported',
        message: 'repair is not supported on Android',
      );
      await expectLater(
        db.repair(),
        throwsA(
          isA<PlatformException>().having(
            (PlatformException e) => e.code,
            'code',
            'unsupported',
          ),
        ),
      );
    });
  });

  group('close', () {
    test('passes the database id', () async {
      final NlWcdbDatabase db = await openTestDatabase();
      await db.close();
      expect(log.last.method, 'close');
      expect(log.last.arguments, <String, Object?>{'id': 7});
    });
  });
}
