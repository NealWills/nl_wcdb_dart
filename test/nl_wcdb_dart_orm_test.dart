import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nl_wcdb_dart/nl_wcdb_dart.dart';

class DemoModel {
  DemoModel(this.id, this.name);

  final int id;
  final String? name;

  Map<String, Object?> toMap() => <String, Object?>{'id': id, 'name': name};

  static DemoModel fromMap(Map<String, Object?> row) =>
      DemoModel(row['id']! as int, row['name'] as String?);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel('nl_wcdb');
  final List<MethodCall> log = <MethodCall>[];
  Object? Function(MethodCall call)? reply;

  setUp(() {
    log.clear();
    reply = (MethodCall call) => call.method == 'open' ? 1 : null;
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

  final NlWcdbTable table = NlWcdbTable('demo', <NlWcdbColumn>[
    const NlWcdbColumn('id', NlWcdbColumnType.integer, primaryKey: true),
    const NlWcdbColumn('name', NlWcdbColumnType.text),
  ]);

  Future<NlWcdbDatabase> openDatabase() => NlWcdb.open('/tmp/orm.db');

  group('NlWcdbTable', () {
    test('create sends CREATE TABLE through the channel', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.create(db, ifNotExists: true);
      expect(log.last.method, 'execute');
      expect(
        log.last.arguments['sql'],
        'CREATE TABLE IF NOT EXISTS demo (id INTEGER PRIMARY KEY, name TEXT)',
      );
    });

    test('insert sends the row as bind arguments', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.insert(db, <String, Object?>{'id': 1, 'name': 'alice'});
      expect(log.last.arguments['sql'], 'INSERT INTO demo (id, name) VALUES (?, ?)');
      expect(log.last.arguments['arguments'], <Object?>[1, 'alice']);
    });

    test('create forwards composite key, foreign key and indexes', () async {
      final NlWcdbDatabase db = await openDatabase();
      final NlWcdbTable child = NlWcdbTable(
        'sample',
        <NlWcdbColumn>[
          const NlWcdbColumn('track_id', NlWcdbColumnType.integer, notNull: true),
          const NlWcdbColumn('seq', NlWcdbColumnType.integer, notNull: true),
        ],
        primaryKey: <String>['track_id', 'seq'],
        foreignKeys: <NlWinqForeignKey>[
          const NlWinqForeignKey(
            <String>['track_id'],
            'track',
            <String>['id'],
            onDelete: NlWinqFkAction.cascade,
          ),
        ],
        indexes: <NlWinqCreateIndex>[
          NlWinqCreateIndex('idx_sample_seq', 'sample', <String>['seq']),
        ],
      );
      log.clear();
      await child.create(db, ifNotExists: true);
      expect(
        log.map((MethodCall call) => call.arguments['sql']).toList(),
        <String>[
          'CREATE TABLE IF NOT EXISTS sample ('
              'track_id INTEGER NOT NULL, seq INTEGER NOT NULL, '
              'PRIMARY KEY (track_id, seq), '
              'FOREIGN KEY (track_id) REFERENCES track(id) ON DELETE CASCADE)',
          'CREATE INDEX IF NOT EXISTS idx_sample_seq ON sample(seq)',
        ],
      );
    });

    test('insertMany sends the whole batch in one call', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.insertMany(db, <Map<String, Object?>>[
        <String, Object?>{'id': 1, 'name': 'a'},
        <String, Object?>{'id': 2, 'name': 'b'},
      ]);
      expect(log.last.method, 'insertMany');
      expect(log.last.arguments['table'], 'demo');
      expect(log.last.arguments['columns'], <String>['id', 'name']);
      expect(log.last.arguments['rows'], <Object?>[
        <Object?>[1, 'a'],
        <Object?>[2, 'b'],
      ]);
    });

    test('query forwards where, order and limit', () async {
      final NlWcdbDatabase db = await openDatabase();
      reply = (MethodCall call) {
        if (call.method == 'open') {
          return 1;
        }
        return <Object?>[
          <Object?, Object?>{'id': 1, 'name': 'alice'},
        ];
      };
      final List<Map<String, Object?>> rows = await table.query(
        db,
        where: 'id > ?',
        arguments: <Object?>[0],
        orderBy: 'id',
        descending: true,
        limit: 5,
      );
      expect(
        log.last.arguments['sql'],
        'SELECT * FROM demo WHERE id > ? ORDER BY id DESC LIMIT 5',
      );
      expect(log.last.arguments['arguments'], <Object?>[0]);
      expect(rows.single['name'], 'alice');
    });

    test('update binds values then where arguments', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.update(
        db,
        <String, Object?>{'name': 'b'},
        where: 'id = ?',
        arguments: <Object?>[1],
      );
      expect(log.last.arguments['sql'], 'UPDATE demo SET name = ? WHERE id = ?');
      expect(log.last.arguments['arguments'], <Object?>['b', 1]);
    });

    test('delete forwards the condition', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.delete(db, where: 'id = ?', arguments: <Object?>[1]);
      expect(log.last.arguments['sql'], 'DELETE FROM demo WHERE id = ?');
      expect(log.last.arguments['arguments'], <Object?>[1]);
    });

    test('drop sends DROP TABLE', () async {
      final NlWcdbDatabase db = await openDatabase();
      await table.drop(db, ifExists: true);
      expect(log.last.arguments['sql'], 'DROP TABLE IF EXISTS demo');
    });
  });

  group('NlWcdbDao', () {
    final NlWcdbDao<DemoModel> dao = NlWcdbDao<DemoModel>(
      table: table,
      toMap: (DemoModel model) => model.toMap(),
      fromMap: DemoModel.fromMap,
    );

    test('insert maps the model to a row', () async {
      final NlWcdbDatabase db = await openDatabase();
      await dao.insert(db, DemoModel(2, 'bob'));
      expect(log.last.arguments['sql'], 'INSERT INTO demo (id, name) VALUES (?, ?)');
      expect(log.last.arguments['arguments'], <Object?>[2, 'bob']);
    });

    test('insertAll maps models into one batch call', () async {
      final NlWcdbDatabase db = await openDatabase();
      await dao.insertAll(db, <DemoModel>[DemoModel(1, 'a'), DemoModel(2, 'b')]);
      expect(log.last.method, 'insertMany');
      expect(log.last.arguments['rows'], <Object?>[
        <Object?>[1, 'a'],
        <Object?>[2, 'b'],
      ]);
    });

    test('insertAll with an empty list is a no-op', () async {
      final NlWcdbDatabase db = await openDatabase();
      log.clear();
      await dao.insertAll(db, <DemoModel>[]);
      expect(log, isEmpty);
    });

    test('query maps rows back to models', () async {
      final NlWcdbDatabase db = await openDatabase();
      reply = (MethodCall call) {
        if (call.method == 'open') {
          return 1;
        }
        return <Object?>[
          <Object?, Object?>{'id': 1, 'name': 'alice'},
          <Object?, Object?>{'id': 2, 'name': null},
        ];
      };
      final List<DemoModel> models = await dao.query(db);
      expect(models.length, 2);
      expect(models[0].id, 1);
      expect(models[0].name, 'alice');
      expect(models[1].name, isNull);
    });

    test('update maps the model and forwards the condition', () async {
      final NlWcdbDatabase db = await openDatabase();
      await dao.update(db, DemoModel(3, 'c'), where: 'id = ?', arguments: <Object?>[3]);
      expect(log.last.arguments['sql'], 'UPDATE demo SET id = ?, name = ? WHERE id = ?');
      expect(log.last.arguments['arguments'], <Object?>[3, 'c', 3]);
    });
  });
}
